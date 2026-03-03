# Detailed AWS CLI Steps

This guide shows manual AWS CLI commands to create the same resources without `build.sh`.

## Variables

```bash
export AWS_REGION="us-east-1"
export AWS_PROFILE="default"
export LAMBDA_NAME="ec2-power-controller"
export LAMBDA_ROLE_NAME="ec2-power-lambda-role"
export SCHEDULER_ROLE_NAME="ec2-power-scheduler-role"
export START_SCHEDULE_NAME="ec2-start-weekdays-0700-cot"
export STOP_SCHEDULE_NAME="ec2-stop-weekdays-1800-cot"
export SCHEDULE_GROUP="default"
export INSTANCE_IDS='["i-0123456789abcdef0","i-0fedcba9876543210"]'
```

## 1) Package the Lambda

```bash
mkdir -p dist
zip -r dist/lambda.zip index.js package.json package-lock.json node_modules
```

## 2) Create Lambda IAM Role

```bash
aws iam create-role \
  --role-name "$LAMBDA_ROLE_NAME" \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}' \
  --profile "$AWS_PROFILE" --region "$AWS_REGION"

aws iam put-role-policy \
  --role-name "$LAMBDA_ROLE_NAME" \
  --policy-name ec2-power-lambda-inline \
  --policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["logs:CreateLogGroup","logs:CreateLogStream","logs:PutLogEvents"],"Resource":"*"},{"Effect":"Allow","Action":["ec2:StartInstances","ec2:StopInstances"],"Resource":"*"}]}' \
  --profile "$AWS_PROFILE" --region "$AWS_REGION"
```

## 3) Create Lambda Function

```bash
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text --profile "$AWS_PROFILE" --region "$AWS_REGION")
LAMBDA_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${LAMBDA_ROLE_NAME}"

aws lambda create-function \
  --function-name "$LAMBDA_NAME" \
  --runtime nodejs20.x \
  --handler index.handler \
  --role "$LAMBDA_ROLE_ARN" \
  --zip-file fileb://dist/lambda.zip \
  --environment "Variables={AWS_REGION=${AWS_REGION}}" \
  --profile "$AWS_PROFILE" --region "$AWS_REGION"

LAMBDA_ARN=$(aws lambda get-function --function-name "$LAMBDA_NAME" --query 'Configuration.FunctionArn' --output text --profile "$AWS_PROFILE" --region "$AWS_REGION")
```

## 4) Create Scheduler IAM Role

```bash
SCHEDULER_ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${SCHEDULER_ROLE_NAME}"

aws iam create-role \
  --role-name "$SCHEDULER_ROLE_NAME" \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"scheduler.amazonaws.com"},"Action":"sts:AssumeRole"}]}' \
  --profile "$AWS_PROFILE" --region "$AWS_REGION"

aws iam put-role-policy \
  --role-name "$SCHEDULER_ROLE_NAME" \
  --policy-name ec2-power-scheduler-inline \
  --policy-document "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":[\"lambda:InvokeFunction\"],\"Resource\":[\"${LAMBDA_ARN}\",\"${LAMBDA_ARN}:*\"]}]}" \
  --profile "$AWS_PROFILE" --region "$AWS_REGION"
```

## 5) Create Schedules (EventBridge Scheduler API)

```bash
aws scheduler create-schedule \
  --name "$START_SCHEDULE_NAME" \
  --group-name "$SCHEDULE_GROUP" \
  --schedule-expression "cron(0 7 ? * MON-FRI *)" \
  --schedule-expression-timezone "America/Bogota" \
  --flexible-time-window '{"Mode":"OFF"}' \
  --target "{\"Arn\":\"${LAMBDA_ARN}\",\"RoleArn\":\"${SCHEDULER_ROLE_ARN}\",\"Input\":\"{\\\"action\\\":\\\"start\\\",\\\"instanceIds\\\":${INSTANCE_IDS}}\"}" \
  --profile "$AWS_PROFILE" --region "$AWS_REGION"

aws scheduler create-schedule \
  --name "$STOP_SCHEDULE_NAME" \
  --group-name "$SCHEDULE_GROUP" \
  --schedule-expression "cron(0 18 ? * MON-FRI *)" \
  --schedule-expression-timezone "America/Bogota" \
  --flexible-time-window '{"Mode":"OFF"}' \
  --target "{\"Arn\":\"${LAMBDA_ARN}\",\"RoleArn\":\"${SCHEDULER_ROLE_ARN}\",\"Input\":\"{\\\"action\\\":\\\"stop\\\",\\\"instanceIds\\\":${INSTANCE_IDS}}\"}" \
  --profile "$AWS_PROFILE" --region "$AWS_REGION"
```

If resources already exist, use `update-function-code`, `update-function-configuration`, and `scheduler update-schedule`.
