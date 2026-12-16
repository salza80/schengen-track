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

The [Basic Consent Mode integration](https://developers.google.com/funding-choices/fc-api-docs)
waits for CONSENT_MODE_DATA_READY. GA4 loads only when Google reports analytics
storage as granted or not applicable. A missing, unknown or unconfigured decision
keeps it off. This includes pages without a visible ad slot where the provider
never loads. The footer exposes Google's revocation control once its API is ready.
The ad-free policy page links to the homepage footer. Reopening the settings
disables measurement pending a new decision. Google's [partner directory](https://support.google.com/adsense/answer/9012903)
covers potential providers. Actual partners vary by publisher configuration and region.

Same-origin jQuery writes forward an affirmative Google analytics decision for
that request only. Rails skips browser events without that signal, including
ordinary navigation, form submissions without AJAX and events with no request.
Direct API traffic keeps its separate measurement behavior. Session security,
hosting logs and font requests are independent of this integration.

## Evidence and limits

A fresh desktop Chrome visit to production Trips before this patch showed Consent
and Manage options. The page exposed googlefc and the TCF API. Before any click,
the browser reported _ga, _ga_E9CCZDHLJF and FCCDCF cookies and calls to Tag Manager,
Analytics, DoubleClick, AdSense and Funding Choices. No cookie values or identifiers
are recorded here. This observation does not establish personalization or the content
of an ad after rejection.

Chrome regression tests at 390 and 1400 pixels block vendor downloads and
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

## Footer and maintainer links

On medium and wider screens, the [footer](../src/app/views/layouts/_footer.haml)
links to the project Facebook page and Buy Me a Coffee. The
[privacy page](../src/app/views/about/privacy.html.haml) lists the maintainer’s
LinkedIn, X and GitHub profiles with a support button underneath. Its button
image loads from `cdn.buymeacoffee.com`. Include this request in network checks
even before anyone clicks the link. At smaller widths check that the privacy
link and the consent control remain reachable when Google makes it available.

## Guest data

The session identifies a server-side guest account. A missing session can leave
saved data inaccessible before cleanup. Reading a guest profile does not touch the
user timestamp. Saving a visit or visa updates the child record without automatically
touching its parent user. The weekly cleanup selects guest users whose updated_at is
at least 30 days old and processes bounded batches. The
[13 December 2026 production run](https://github.com/salza80/schengen-track/actions/runs/49138156061)
reported 22 guest deletions in one batch and zero eligible accounts remaining.
This is one run, not a deletion deadline.
