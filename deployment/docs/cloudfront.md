# CloudFront behavior and public policies

See the [deployment README](../README.md) for the release workflow.

## Origin access and the calculator read quota

- Both HTTP APIs require IAM authorization. The Lambda@Edge signer uses SigV4
  and derives the client IP from CloudFront's viewer connection. Rails and MCP
  trust that identity only when API Gateway verifies the signer role.
- Keep origin headers, cookies, and query forwarding aligned with each cache
  key. Public reads strip session cookies and unkeyed `Accept` headers.
  Calculator mutations and authentication retain the inputs they need.
  The auth viewer function sets the client IP without rewriting OAuth URLs.
- Bodies larger than the signer's 1 MiB inspection limit return HTTP 413.
  Leave published signer versions in place while CloudFront replicas exist.
- Calculator GET/HEAD cache misses share a 120-request quota per UTC minute
  and IPv4 address or IPv6 /64, including private calculator reads. An
  environment-specific DynamoDB table tracks hashed network keys and expires
  them with TTL. Exhausted quotas return 429 with `Retry-After`. Store failures
  return uncached 503. CloudFront cache hits skip the signer and quota.

## Cache and response rules

Production owns six [cache policies](../lib/cache-policies.ts). Staging shares
[their IDs](../lib/production-cache-policy-ids.ts). Preserve the production
construct IDs and scope. Changes to a shared policy affect both environments.
Detach staging before replacing or removing a production policy.

| Responses | Rule |
| --- | --- |
| Public pages and documents | Session-free and cached by path for up to 30 days. |
| Public Trips and Calendar | Strip cookies before cache lookup. Calendar varies by normalized `year`. Fresh cache can last up to 30 days with a seven-day stale fallback. The yearless Calendar expires before UTC year rollover, including the stale window. |
| Private calculator and session endpoints | Validate the session and keep responses out of shared caches. Fetch personalized fragments and CSRF tokens from uncached endpoints. |
| Legacy `guest_calculation` links | Return an uncached viewer redirect to the private confirmation URL, with no referrer. |
| Assets | Fingerprinted files are immutable for one year. Named assets are cached for seven days. |

Cached HTML stays nonce-free and excludes session data and CSRF tokens.
CloudFront provides HSTS, CSP, and `Permissions-Policy` fallbacks for responses
without origin headers. Keep the two-year HSTS policy and
`Permissions-Policy` directives aligned with Rails.

## Public policy files and cache warm-up

- Edit [`ai.txt`](../../src/public/.well-known/ai.txt) and
  [`security.txt`](../../src/public/.well-known/security.txt) under
  `src/public/.well-known/`. The root URLs serve the same files. The shared
  `security.txt` omits host-specific `Canonical` fields.
- Keep production's AI rules consistent with
  [`robots.txt`](../../src/public/robots.txt). Staging installs its
  crawler and AI restrictions together. Verify the security contact and renew
  the `Expires` field before it lapses.
- The [deployed smoke script](../scripts/deployed_smoke_test.sh) checks a
  homepage `Permissions-Policy` response and the canonical `security.txt`.
  Cache warm-up also requests the other public policy URLs.

Both [warm-up profiles](../scripts/recache_urls.cjs) request the sitemap index
and all localized sitemaps. The staging `sample` profile also includes every
accented Guide slug in the passport catalogue, and the deployed smoke script
requests encoded accented Guide paths directly. Warm-up chooses Guide URLs
independently of [sitemap eligibility](../../docs/visa-country-data.md#guide-urls-and-sitemaps).
To preview the staging sample and production list, run
`bundle exec rails country_catalog:generate` from `src/`, then from `deployment/` run

```bash
node scripts/recache_urls.cjs scripts/urls-staging.txt sample
node scripts/recache_urls.cjs scripts/urls-prod.txt full
```

To verify the production-style full list against staging, keep all affected
pages and curl's default redirect handling, then run from `deployment/scripts/`:

```bash
./recache.sh urls-staging.txt full
```

## Accented Guide URLs and cached redirects

Guide slugs use English demonyms, including UTF-8 characters such as
`Barthélemois`, `Curaçaoan`, `São_Tomean`, `Monégasque` and `Åland_Islander`.
The deployed edge must return HTTP 200 for their percent-encoded canonical
URLs; aliases and legacy forms may redirect once to the encoded canonical path.

CloudFront can retain an old 301 after the origin is fixed. Every deployment
invalidates `/*` and waits for completion before the signed-origin checks,
deployed smoke tests and cache warm-up run. When fixing an environment manually,
also create an invalidation covering the affected `/about/...` paths (or `/*`)
and wait for `invalidation-completed`; a query string does not bypass the public
path cache key. Verify fresh responses without following redirects, for example:

```bash
curl --silent --show-error --proto '=https' --max-redirs 0 \
  -o /dev/null -w '%{http_code}\n' \
  https://test.schengen-calculator.com/zh-CN/about/Barth%C3%A9lemois
```

The response must be `200` without a `Location` header. Repeat across the full
warm-up list and all locale prefixes before warming the cache.
