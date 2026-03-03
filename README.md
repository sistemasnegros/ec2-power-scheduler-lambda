# EC2 Power Lambda (Node.js)

Small Lambda function to start or stop EC2 instances using JSON input:

- `action`: `start` or `stop`
- `instanceIds`: array of EC2 instance IDs

## Quick Start

```bash
make install
cp .env.example .env
INSTANCE_IDS="i-0123456789abcdef0,i-0fedcba9876543210" make deploy
```

`build.sh` creates or updates:

- Lambda IAM role
- Lambda function
- EventBridge Scheduler IAM role
- Start/stop schedules with JSON `Input`

Configured schedule (Colombia time):

- Start: weekdays at 07:00 (`cron(0 7 ? * MON-FRI *)`)
- Stop: weekdays at 18:00 (`cron(0 18 ? * MON-FRI *)`)
- Time zone: `America/Bogota`

## Lambda Input

```json
{
  "action": "stop",
  "instanceIds": ["i-0123456789abcdef0", "i-0fedcba9876543210"]
}
```

## Main Variables

- `INSTANCE_IDS` (required): comma-separated list
- `AWS_REGION` (default: `us-east-1`)
- `AWS_PROFILE` (default: `default`)
- `LAMBDA_NAME` (default: `ec2-power-controller`)

## Security

- Never commit `.env`, credentials, private keys, or files under `private/` or `internal/`.
- The IAM policy with `Resource: "*"` is functional for setup; restrict by resources/tags in production.

## Public vs Private Structure

- `private/`: local scripts, real IDs, internal notes (ignored by git)
- `internal/`: operational internal docs (ignored by git)
- `.env`: local private variables (ignored by git)
- `.env.example`: public template without secrets

## Additional Docs

- Detailed AWS CLI commands: `docs/cli.md`
- Local helper commands: `Makefile`

## Lambda Responses

- `200`: request sent successfully
- `400`: invalid input
- `500`: internal server error
