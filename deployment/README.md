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

- [Deploy-Staging](../.github/workflows/deploy-stage.yml) runs the shared test
  suite once for each ready PR update and matching push to `master`. Its
  `tests / tests` job supplies the required PR check. Draft PRs skip the jobs;
  marking a PR ready triggers them. Tests from different PRs run independently.
  Staging deployments are serialized, with pending deployments queued.
  Deployment depends on passing tests in the same run and is skipped when tests
  fail or are cancelled. Fork and Dependabot PRs run tests without deploying.
- [Deploy-Prod](../.github/workflows/deploy-prod.yml) is dispatched manually on
  `master` or a tag whose commit belongs to `master`. It pins the release
  commit and reuses tests only from a successful qualifying staging push run
  for that exact commit. With verified staging results, production skips its
  test job and deploys that revision. Otherwise it runs one test suite before
  deploying; failed or cancelled tests prevent deployment.

The [shared workflow](../.github/workflows/deploy-app.yml) deploys the stack,
verifies direct-origin protection, runs migrations and data updates, and checks
the application rate-limit store. It then invalidates CloudFront, waits for
signed origin requests to succeed, runs smoke checks, and warms the public
cache. [Guest cleanup](../.github/workflows/guest-cleanup.yml) runs separately.

The [Rails image build](../src/Dockerfile) runs `country_catalog:sitemaps`
before asset precompilation. The image serves the generated catalogues and
sitemaps without a separate upload. The Ops task updates the database
reference rows separately. After a catalogue change, check the deployed
`/sitemap.xml`, a localized sitemap and a passport Guide after invalidation.

## Maintenance guides

- [AWS setup and runtime configuration](docs/aws-setup.md) covers regional
  bootstrap, deployer permissions, and Parameter Store.
- [CloudFront behavior and public policies](docs/cloudfront.md) covers origin
  signing, cache rules, public policy files, and cache warm-up.
- [Official guidance review](../docs/visa-country-data.md#monthly-audit) explains
  the separate monthly workflow, report and manual follow-up.

## Workflow maintenance

Pin external GitHub Actions to full commit SHAs and retain version comments.
Disable checkout credential persistence in jobs that do not push commits.
Dependabot checks for Actions updates weekly using `.github/dependabot.yml`.
