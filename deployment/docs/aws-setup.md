# AWS setup and runtime configuration

See the [deployment README](../README.md) for environments and release steps.

## Bootstrap and deployer permissions

- Bootstrap CDK in `eu-central-1` for the application stacks and `us-east-1`
  for the Lambda@Edge signer stacks. CDK deploys each edge dependency first.
- GitHub Actions assumes its deployer role through OIDC. Set the
  `AWS_DEFAULT_REGION` repository variable to `eu-central-1`. The edge stack uses
  `CliCredentialsStackSynthesizer` and the deployer's own permissions.
- In the current AWS account, attach [the scoped edge deployer policy](../iam/origin-edge-deploy.json)
  as `SchengenOriginEdgeDeploy` on `sst3-template-deploy`, alongside its existing
  workload and asset bucket permissions. The shared workflow uses CDK's
  `--method direct` with that policy.

## Parameter Store

Use the prefix for the target environment, `/scheng/staging/` or
`/scheng/prod/`. Names below are relative to that prefix. Store all
`secrets/` entries as `SecureString`.

| Parameters | Used for |
| --- | --- |
| `facebook_id`, `facebook_callback_url` | OAuth |
| `brevo_login` | Transactional SMTP username |
| `secrets/db_pooler_url` | Pooled Neon connection for Rails HTTP requests |
| `secrets/db_direct_url` | Direct Neon connection for Ops Lambda tasks |
| `secrets/rails_master_key`, `secrets/secret_key_base`, `secrets/facebook_secret`, `secrets/brevo_password` | Rails boot |
| `secrets/ga_api_secret`, `secrets/schengen_agent_auth_header` | Loaded on demand for Analytics (production only) and agent requests |

CDK passes secret parameter names to Lambda. The function loads the values at
runtime using grants scoped to the required parameters.

## MCP upstream

`SCHENGEN_API_BASE_URL` must select the exact staging or production HTTPS
origin listed in the [deployment README](../README.md). The MCP server rejects
other values before loading the agent credential and does not follow redirects.
