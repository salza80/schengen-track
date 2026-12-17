# Privacy and guest storage checks

## Google Privacy & messaging

The AdSense European regulations message is the only consent prompt. AdSense loads
when there is a visible ad slot and handles its own advertising choices. The web
app does not store a separate consent cookie, parse Google cookies, or set ad
consent. Ads may still appear after refusal, depending on Google's configuration.

Enable advertising consent mode, then analytics consent mode under AdSense →
Privacy & messaging → European regulations → Settings. These [Google settings](https://support.google.com/adsense/answer/16053245?hl=en)
apply across configured sites and apps. Set up first-screen refusal in the message
itself and publish the changes. No dashboard changes are made by this repository.

Only the production deployment sets GA_ENABLED to true and supplies the
measurement ID and secret parameter to Rails and MCP. Staging uses the same
Rails runtime mode but sends no analytics, even after consent. The following
measurement rules apply to production.

The [Basic Consent Mode integration](https://developers.google.com/funding-choices/fc-api-docs)
waits for CONSENT_MODE_DATA_READY. GA4 loads only when Google reports analytics
storage as granted or not applicable. A missing, unknown or unconfigured decision
keeps it off. This includes pages without a visible ad slot where the provider
never loads. The footer exposes Google's revocation control once its API is ready.
Reopening settings pauses measurement pending a new decision. Google's [partner directory](https://support.google.com/adsense/answer/9012903)
covers potential providers. Actual partners vary by publisher configuration and region.

Same-origin jQuery writes send `X-Analytics-Allowed: 1` only for granted or
not-applicable decisions. Rails skips browser events without that signal, including
ordinary navigation, form submissions without AJAX and events with no request.
Direct API events bypass this header check and can include a hashed client ID,
trip and visa counts, day totals and overstay status. Session security,
hosting logs and font requests are independent of this integration.

## Consent checks

Chrome regression tests at 390 and 1400 pixels block Google analytics and ad scripts and
simulate Google's documented callbacks. They check the GA4 loader, the request
header and the revocation action. They do not measure live partner activity.

| Google state | Analytics behavior |
| --- | --- |
| Fresh, blocked, unknown, denied or unconfigured | No GA4 loader or affirmative signal |
| Granted or not applicable | Load once and allow the same-origin write signal |
| Reopen preferences | Pause GA4 and stop forwarding the signal |
| Reload after denial | Wait for Google again and keep GA4 off |

## Publisher review before rollout

- In AdSense Privacy & messaging, check the [European regulations message](https://support.google.com/adsense/answer/10961068?hl=en). Enable a first-screen refusal alongside consent and management. Verify how legitimate-interest objections are handled separately, including whether the vendor list or purposes need to be reduced.
- Check the configured partners against the live message. For each affected region, repeat the table on desktop and mobile, including separate analytics-only and ad-only choices. Record domains, cookie names, storage keys, consent and objection flags before and after each action and after reload. Omit IDs, raw consent strings and travel data.
- Trips, Visas and People use an ad unit below the main content on larger screens. Check sidebar and auto-ad placements for interference with actions and results. In the Ad review center, inspect and block or report misleading creatives and review sensitive categories. A displayed ad alone does not distinguish contextual from personalized delivery.
- Obtain privacy review of localized wording, third-party disclosures, transfers, lawful bases and retention. Publisher changes and that review require access outside this repository.

## Guest data

A session cookie gives access to server-side guest data. The private planner
refreshes `users.updated_at` at most once per 24 hours for views and changes.
Public pages and header hydration do not count. The [weekly job](../.github/workflows/guest-cleanup.yml)
allows one extra day beyond 30 days of inactivity to cover the sampling interval.
It also protects recent saves made before activity tracking was deployed.
