# Schengen Calculator deployment

The CDK stacks run Rails and MCP on AWS Lambda behind API Gateway and
CloudFront. A private Ops Lambda runs database maintenance.

| Environment | CDK stack | Site |
| --- | --- | --- |
| Staging | `RailsLambdaStack` | [test.schengen-calculator.com](https://test.schengen-calculator.com) |
| Production | `SchengTrackProd` | [schengen-calculator.com](https://schengen-calculator.com) |

## Local CDK work

From `deployment/`, use the Node version in [`.nvmrc`](.nvmrc). Docker is
required to build the Lambda images.

```bash
nvm use
npm ci
npm run build
npm test -- --runInBand
npx cdk synth RailsLambdaStack
npx cdk diff RailsLambdaStack
```

## Releases

- [Deploy-Staging](../.github/workflows/deploy-stage.yml) runs for ready,
  same-repository PRs and pushes to `master` that match its path filters.
  Staging runs are serialized.
- [Deploy-Prod](../.github/workflows/deploy-prod.yml) is dispatched manually on
  `master` or a tag whose commit belongs to `master`. It pins the release
  commit and reuses tests only from a successful qualifying staging push run
  for that exact commit.

The [shared workflow](../.github/workflows/deploy-app.yml) deploys the stack,
verifies direct-origin protection, runs migrations and data updates, and checks
the application rate-limit store. It then invalidates CloudFront, waits for
signed origin requests to succeed, runs smoke checks, and warms the public
cache. [Guest cleanup](../.github/workflows/guest-cleanup.yml) runs separately.

## Maintenance guides

- [AWS setup and runtime configuration](docs/aws-setup.md) covers regional
  bootstrap, deployer permissions, and Parameter Store.
- [CloudFront behavior and public policies](docs/cloudfront.md) covers origin
  signing, cache rules, public policy files, and cache warm-up.

## Workflow maintenance

Pin external GitHub Actions to full commit SHAs and retain version comments.
Disable checkout credential persistence in jobs that do not push commits.
Dependabot checks for Actions updates weekly using `.github/dependabot.yml`.
