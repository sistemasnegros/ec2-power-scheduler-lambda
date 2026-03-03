#!/usr/bin/env bash
set -euo pipefail

# Required
: "${INSTANCE_IDS:?Set INSTANCE_IDS with comma-separated EC2 IDs, e.g. i-01,i-02}"

# Optional
AWS_REGION="${AWS_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
LAMBDA_NAME="${LAMBDA_NAME:-ec2-power-controller}"
LAMBDA_ROLE_NAME="${LAMBDA_ROLE_NAME:-ec2-power-lambda-role}"
SCHEDULER_ROLE_NAME="${SCHEDULER_ROLE_NAME:-ec2-power-scheduler-role}"
START_SCHEDULE_NAME="${START_SCHEDULE_NAME:-ec2-start-weekdays-0700-cot}"
STOP_SCHEDULE_NAME="${STOP_SCHEDULE_NAME:-ec2-stop-weekdays-1800-cot}"
SCHEDULE_GROUP="${SCHEDULE_GROUP:-default}"
RUNTIME="${RUNTIME:-nodejs20.x}"
HANDLER="${HANDLER:-index.handler}"
TIMEOUT="${TIMEOUT:-30}"
MEMORY_SIZE="${MEMORY_SIZE:-128}"

AWS=(aws --region "$AWS_REGION" --profile "$AWS_PROFILE")

command -v zip >/dev/null
command -v python3 >/dev/null
command -v aws >/dev/null

ACCOUNT_ID="$(${AWS[@]} sts get-caller-identity --query Account --output text)"
LAMBDA_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${LAMBDA_ROLE_NAME}"
SCHEDULER_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${SCHEDULER_ROLE_NAME}"

mkdir -p dist
zip -r dist/lambda.zip index.js package.json package-lock.json node_modules >/dev/null

echo "[1/6] Creating or updating Lambda execution role..."
LAMBDA_TRUST_DOC='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
if ! ${AWS[@]} iam get-role --role-name "$LAMBDA_ROLE_NAME" >/dev/null 2>&1; then
  ${AWS[@]} iam create-role --role-name "$LAMBDA_ROLE_NAME" --assume-role-policy-document "$LAMBDA_TRUST_DOC" >/dev/null
fi

LAMBDA_ROLE_POLICY='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["logs:CreateLogGroup","logs:CreateLogStream","logs:PutLogEvents"],"Resource":"*"},{"Effect":"Allow","Action":["ec2:StartInstances","ec2:StopInstances"],"Resource":"*"}]}'
${AWS[@]} iam put-role-policy \
  --role-name "$LAMBDA_ROLE_NAME" \
  --policy-name "ec2-power-lambda-inline" \
  --policy-document "$LAMBDA_ROLE_POLICY" >/dev/null

echo "[2/6] Creating or updating Lambda function..."
if ${AWS[@]} lambda get-function --function-name "$LAMBDA_NAME" >/dev/null 2>&1; then
  ${AWS[@]} lambda update-function-code \
    --function-name "$LAMBDA_NAME" \
    --zip-file fileb://dist/lambda.zip >/dev/null

  ${AWS[@]} lambda update-function-configuration \
    --function-name "$LAMBDA_NAME" \
    --runtime "$RUNTIME" \
    --handler "$HANDLER" \
    --role "$LAMBDA_ROLE_ARN" \
    --timeout "$TIMEOUT" \
    --memory-size "$MEMORY_SIZE" \
    --environment "Variables={AWS_REGION=${AWS_REGION}}" >/dev/null
else
  ${AWS[@]} lambda create-function \
    --function-name "$LAMBDA_NAME" \
    --runtime "$RUNTIME" \
    --handler "$HANDLER" \
    --role "$LAMBDA_ROLE_ARN" \
    --timeout "$TIMEOUT" \
    --memory-size "$MEMORY_SIZE" \
    --environment "Variables={AWS_REGION=${AWS_REGION}}" \
    --zip-file fileb://dist/lambda.zip >/dev/null
fi

echo "[3/6] Resolving Lambda ARN..."
LAMBDA_ARN="$(${AWS[@]} lambda get-function --function-name "$LAMBDA_NAME" --query 'Configuration.FunctionArn' --output text)"

echo "[4/6] Creating or updating EventBridge Scheduler role..."
SCHEDULER_TRUST_DOC='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"scheduler.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
if ! ${AWS[@]} iam get-role --role-name "$SCHEDULER_ROLE_NAME" >/dev/null 2>&1; then
  ${AWS[@]} iam create-role --role-name "$SCHEDULER_ROLE_NAME" --assume-role-policy-document "$SCHEDULER_TRUST_DOC" >/dev/null
fi

SCHEDULER_ROLE_POLICY="{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":[\"lambda:InvokeFunction\"],\"Resource\":[\"${LAMBDA_ARN}\",\"${LAMBDA_ARN}:*\"]}]}"
${AWS[@]} iam put-role-policy \
  --role-name "$SCHEDULER_ROLE_NAME" \
  --policy-name "ec2-power-scheduler-inline" \
  --policy-document "$SCHEDULER_ROLE_POLICY" >/dev/null

echo "[5/6] Building JSON payloads..."
INSTANCE_IDS_JSON="$(INSTANCE_IDS="$INSTANCE_IDS" python3 - <<'PY'
import json
import os

instance_ids = [x.strip() for x in os.environ["INSTANCE_IDS"].split(",") if x.strip()]
if not instance_ids:
    raise SystemExit("INSTANCE_IDS cannot be empty")
print(json.dumps(instance_ids, separators=(",", ":")))
PY
)"

START_INPUT="$(INSTANCE_IDS_JSON="$INSTANCE_IDS_JSON" python3 - <<'PY'
import json
import os
print(json.dumps({"action": "start", "instanceIds": json.loads(os.environ["INSTANCE_IDS_JSON"])}, separators=(",", ":")))
PY
)"

STOP_INPUT="$(INSTANCE_IDS_JSON="$INSTANCE_IDS_JSON" python3 - <<'PY'
import json
import os
print(json.dumps({"action": "stop", "instanceIds": json.loads(os.environ["INSTANCE_IDS_JSON"])}, separators=(",", ":")))
PY
)"

START_TARGET="$(LAMBDA_ARN="$LAMBDA_ARN" SCHEDULER_ROLE_ARN="$SCHEDULER_ROLE_ARN" START_INPUT="$START_INPUT" python3 - <<'PY'
import json
import os
print(json.dumps({
    "Arn": os.environ["LAMBDA_ARN"],
    "RoleArn": os.environ["SCHEDULER_ROLE_ARN"],
    "Input": os.environ["START_INPUT"],
}, separators=(",", ":")))
PY
)"

STOP_TARGET="$(LAMBDA_ARN="$LAMBDA_ARN" SCHEDULER_ROLE_ARN="$SCHEDULER_ROLE_ARN" STOP_INPUT="$STOP_INPUT" python3 - <<'PY'
import json
import os
print(json.dumps({
    "Arn": os.environ["LAMBDA_ARN"],
    "RoleArn": os.environ["SCHEDULER_ROLE_ARN"],
    "Input": os.environ["STOP_INPUT"],
}, separators=(",", ":")))
PY
)"

echo "[6/6] Creating or updating schedules (America/Bogota)..."
if ${AWS[@]} scheduler get-schedule --group-name "$SCHEDULE_GROUP" --name "$START_SCHEDULE_NAME" >/dev/null 2>&1; then
  ${AWS[@]} scheduler update-schedule \
    --group-name "$SCHEDULE_GROUP" \
    --name "$START_SCHEDULE_NAME" \
    --schedule-expression "cron(0 7 ? * MON-FRI *)" \
    --schedule-expression-timezone "America/Bogota" \
    --flexible-time-window '{"Mode":"OFF"}' \
    --target "$START_TARGET" >/dev/null
else
  ${AWS[@]} scheduler create-schedule \
    --group-name "$SCHEDULE_GROUP" \
    --name "$START_SCHEDULE_NAME" \
    --schedule-expression "cron(0 7 ? * MON-FRI *)" \
    --schedule-expression-timezone "America/Bogota" \
    --flexible-time-window '{"Mode":"OFF"}' \
    --target "$START_TARGET" >/dev/null
fi

if ${AWS[@]} scheduler get-schedule --group-name "$SCHEDULE_GROUP" --name "$STOP_SCHEDULE_NAME" >/dev/null 2>&1; then
  ${AWS[@]} scheduler update-schedule \
    --group-name "$SCHEDULE_GROUP" \
    --name "$STOP_SCHEDULE_NAME" \
    --schedule-expression "cron(0 18 ? * MON-FRI *)" \
    --schedule-expression-timezone "America/Bogota" \
    --flexible-time-window '{"Mode":"OFF"}' \
    --target "$STOP_TARGET" >/dev/null
else
  ${AWS[@]} scheduler create-schedule \
    --group-name "$SCHEDULE_GROUP" \
    --name "$STOP_SCHEDULE_NAME" \
    --schedule-expression "cron(0 18 ? * MON-FRI *)" \
    --schedule-expression-timezone "America/Bogota" \
    --flexible-time-window '{"Mode":"OFF"}' \
    --target "$STOP_TARGET" >/dev/null
fi

echo "Done."
echo "Lambda ARN: $LAMBDA_ARN"
echo "Start schedule: $START_SCHEDULE_NAME (Mon-Fri 07:00 America/Bogota)"
echo "Stop schedule:  $STOP_SCHEDULE_NAME (Mon-Fri 18:00 America/Bogota)"
