# Privacy and guest storage checks

## Site controls

The browser reads the first-party `planner_services` preference on page load. Public
HTML stays cacheable and contains no visitor-specific choice. The preference lasts
180 days. Missing, invalid and rejected choices leave AdSense and Analytics off.
Footer and policy controls reopen the settings. Changing an active service reloads
the page. Browser extensions, other open tabs and previously stored provider data
are outside this control. Reload other tabs after changing preferences.

AdSense opt-in enables the Google script on pages with a visible ad slot.
Google's message can still ask for regional partner choices. The site's reject
button prevents optional services loading here. It cannot revoke a previously
recorded vendor consent or lodge an objection for a visitor. When Google's
[Privacy & Messaging API](https://developers.google.com/funding-choices/fc-api-docs)
is ready, the advertising partners button invokes its revocation flow.
Google's [partner directory](https://support.google.com/adsense/answer/9012903)
covers potential providers. The actual list depends on publisher settings and region.

Web measurement events require an analytics opt-in cookie on the request. Routes
where CloudFront strips cookies and events with no request skip those events.
Direct API traffic keeps its existing separate measurement behavior. The preference
does not control session security, hosting logs or font requests.

## Evidence and limits

A fresh desktop Chrome visit to production Trips before this patch showed Consent
and Manage options. The page exposed googlefc and the TCF API. Before any click,
the browser reported _ga, _ga_E9CCZDHLJF and FCCDCF cookies and calls to Tag Manager,
Analytics, DoubleClick, AdSense and Funding Choices. No cookie values or identifiers
are recorded here. This observation does not establish personalization or the content
of an ad after rejection.

The Chrome regression tests use 390 and 1400 pixel widths and block vendor downloads.
They inspect script elements and the preference cookie, and simulate provider readiness.
They test site behavior only. They do not measure live partner activity.

| State | Site preference | Expected optional scripts |
| --- | --- | --- |
| Fresh | absent | Neither |
| Reject and reload | none | Neither |
| Select both | both | Analytics and AdSense when a slot is visible |
| Withdraw and reload | none | Neither |

## Publisher review before rollout

- In AdSense Privacy & messaging, check the [European regulations message](https://support.google.com/adsense/answer/10961068?hl=en). Enable a first-screen refusal alongside consent and management. Verify how legitimate-interest objections are handled separately, including whether the vendor list or purposes need to be reduced.
- Check the configured partners against the live message. For each affected region, repeat the table on desktop and mobile, including separate analytics-only and ad-only choices. Record domains, cookie names, storage keys, consent and objection flags before and after each action and after reload. Omit IDs, raw consent strings and travel data.
- Trips, Visas and People use an ad unit below the main content on larger screens. Check sidebar and auto-ad placements for interference with actions and results. In the Ad review center, inspect and block or report misleading creatives and review sensitive categories. A displayed ad alone does not distinguish contextual from personalized delivery.
- Obtain privacy review of localized wording, third-party disclosures, transfers, lawful bases and retention. Publisher changes and that review require access outside this repository.

## Guest data

The session identifies a server-side guest account. A missing session can leave
saved data inaccessible before cleanup. Reading a guest profile does not touch the
user timestamp. Saving a visit or visa updates the child record without automatically
touching its parent user. The weekly cleanup selects guest users whose updated_at is
at least 30 days old and processes bounded batches. The
[13 December 2026 production run](https://github.com/salza80/schengen-track/actions/runs/49138156061)
reported 22 guest deletions in one batch and zero eligible accounts remaining.
This is one run, not a deletion deadline.
