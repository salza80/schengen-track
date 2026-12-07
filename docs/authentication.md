# Authentication and account maintenance

## Facebook OAuth

Set the Facebook App Domains to `schengen-calculator.com`,
`www.schengen-calculator.com`, and `test.schengen-calculator.com`,
then configure these callback URLs:

* https://schengen-calculator.com/users/auth/facebook/callback
* https://www.schengen-calculator.com/users/auth/facebook/callback
* https://test.schengen-calculator.com/users/auth/facebook/callback
* http://localhost:3000/users/auth/facebook/callback

CDK enables `FACEBOOK_WEB_LOGIN_WORKAROUND` in staging and production to
keep the OAuth handoff in Android Chrome. The OAuth request must remain POST- and
CSRF-protected.

Document CSP must allow form destinations at both `https://www.facebook.com`
and `https://m.facebook.com`. Chrome checks the redirect chain, and Facebook
can redirect Android browsers to its mobile host even with the handoff workaround.

Token and profile requests use `graph.facebook.com`. Keep OAuth2's default
protection against cross-origin HTTP redirects enabled so credentials cannot be
forwarded to another origin. This server-side restriction is independent of the
browser's Facebook login redirects and the document CSP allowlist.

Facebook sign-in identifies an existing account only by its provider and user
ID. Matching an email address never links an existing account automatically.
If that email is already registered, the user must sign in with the existing
password or recover the account through its password-reset flow. Review any
account links created before this safeguard if account pre-hijacking is
suspected; this change does not establish ownership of historical links.

## Production mail

Production mail links use HTTPS and the deployment's `DOMAIN`, with
`schengen-calculator.com` as the default. SMTP on port 587 requires
STARTTLS and certificate verification; missing TLS or an invalid certificate
causes delivery to fail. If prior plaintext exposure is suspected, rotate the
SMTP credential and invalidate outstanding recovery tokens as part of the
incident response.

## Password recovery

Password recovery uses its own layout without analytics, advertising, social
SDKs, or JavaScript. Recovery responses, including validation errors and
redirects, send `Referrer-Policy: no-referrer` and private/no-store
caching. Their content policy permits only local styles, fonts, images, and
form submissions. Keep third-party resources out of this layout so recovery
tokens cannot reach them through referrers or page scripts.

Recovery requests normalize recipient emails and apply a ten-minute recipient
cooldown, five deliveries per recipient per UTC day, ten requests per client
per 15 minutes, and a shared budget of 100 deliveries per hour. IPv6 privacy
addresses share a /64 network bucket. Recipient and network identifiers are
HMAC-blinded in the limiter store, and email parameters are filtered from logs.
Existing and unknown accounts, including suppressed recipient requests, get the
same confirmation. Client throttling returns HTTP 429; unavailable limiter
storage returns HTTP 503 before token replacement or mail. Recovery remains a
native, CSRF-protected Devise flow with paranoid responses enabled globally.
Auth routes receive an identity-only edge
function that overwrites viewer IP headers without changing OAuth URLs.

## Guest calculation links

Guest calculation links use the same protected layout. Opening a link never
adopts its guest identity. An explicit, CSRF-protected confirmation consumes
the link once and imports an independent copy. Existing travelers are kept;
registered accounts receive additional travelers, while anonymous browsers
receive a private guest calculator. Later edits are never written back to the
shared source, even if another browser previously accessed it. Legacy
`guest_calculation` query links lead to the same confirmation flow.
CloudFront redirects both Trips and Calendar query links before serving any
HTML. Ordinary pages use `strict-origin-when-cross-origin`, preserving
local calendar return navigation while keeping paths and queries out of
cross-origin referrers. Token confirmation and recovery pages keep their
stricter `no-referrer` policy.
An import copies at most 20 travelers and 500 visits/visas in total, including
any existing guest data that must be preserved. Oversized imports fail without
changing the current calculator or consuming the link.

## Account deletion

Account deletion requires a signed-in registered user. Guest and anonymous
requests to the account-deletion endpoint receive HTTP 403, including requests
with a valid CSRF token. Registered users retain CSRF-protected deletion of
their own account and its travel records.
