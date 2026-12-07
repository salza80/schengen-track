# Authentication and account maintenance

## Facebook OAuth

Configure the Facebook app domains `schengen-calculator.com`, `www.schengen-calculator.com`,
and `test.schengen-calculator.com`. Register these callback URLs:

- `https://schengen-calculator.com/users/auth/facebook/callback`
- `https://www.schengen-calculator.com/users/auth/facebook/callback`
- `https://test.schengen-calculator.com/users/auth/facebook/callback`
- `http://localhost:3000/users/auth/facebook/callback`

[Devise](../src/config/initializers/devise.rb) uses the configured production callback and the
localhost callback in development. Staging and production enable
`FACEBOOK_WEB_LOGIN_WORKAROUND` for Android Chrome. Start OAuth with a CSRF-protected POST and
allow both Facebook web and mobile hosts in document CSP. Keep the token and profile client on
`graph.facebook.com` with cross-origin redirect protection.

## Account identity and deletion

Identify an existing account by provider and user ID. An email collision requires password
sign-in or account recovery. Account deletion requires a registered session and CSRF
protection. Guest and anonymous deletion requests receive HTTP 403.

## Production mail and password recovery

Production mail links use HTTPS and `DOMAIN`, which defaults to `schengen-calculator.com`.
SMTP uses port 587 with required STARTTLS and peer certificate verification. See
[AWS configuration](../deployment/docs/aws-setup.md) for mail credentials.

Recovery and guest-link confirmation share a
[script-free layout and response policy](../src/app/controllers/concerns/sensitive_token_response.rb)
with `Referrer-Policy: no-referrer`, private/no-store caching, and local-only resources and
forms. Keep third-party resources out of these pages. State changes require a session-bound
CSRF token.

[Recovery requests](../src/app/services/password_recovery/request.rb) share these limits:

| Scope | Limit |
| --- | --- |
| Client network (IPv6 /64) | 10 requests per 15 minutes |
| Normalized recipient | 10-minute cooldown and 5 reservations per UTC day |
| Mail delivery | 100 reservations per hour across all recipients |

Known and unknown recipients use the same confirmation and recipient quota. The limiter hashes
recipient and network identifiers, and Rails filters email parameters from logs. A client over
quota receives HTTP 429. An unavailable limiter returns HTTP 503 before resetting a token or
sending mail.

## Guest calculation links

Opening a link displays a confirmation. A successful CSRF-protected POST consumes the link once
and copies travelers, trips, and visas into the registered account or a new private guest
calculator. Existing travelers are kept. Copies can be edited independently of the source.

CloudFront redirects legacy `guest_calculation` URLs to the same confirmation flow before
serving HTML. Ordinary pages use `strict-origin-when-cross-origin`. Recovery and confirmation
use `no-referrer`.

[Claim imports](../src/app/services/agent_calculations/claim.rb) cap the copied data at 20
travelers and 500 combined visits and visas. The cap includes existing guest records that must
be copied. An oversized import preserves the current calculator and leaves the link usable.
