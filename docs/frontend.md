# Frontend and calculator interface

## Assets and dependencies

Bootstrap 5.3 styles are compiled with Dart Sass through
`dartsass-sprockets`. Sprockets fingerprints and serves the CSS,
JavaScript, images, and Font Awesome fonts; no separate Node package build is
required. Run `bundle exec rails assets:precompile` to verify the build.

App styles use Sass `@use` modules and share tokens in
`_theme.scss`. Bootstrap 5.3 still requires legacy imports; keep them in
`_bootstrap_compat.scss` until upstream supports modules. Do not modify
Bootstrap's gem sources.
Keep the helper aliases in `application.scss`: module scoping otherwise
prevents Bootstrap's `@extend` rules from reaching app component styles.

Keep Bootstrap data attributes namespaced as `data-bs-*`. jQuery and
`jquery_ujs` remain in use for remote Rails forms and existing calculator
interactions. Bootstrap's jQuery bridge is available, but component instances
must be read with Bootstrap's `getInstance` API rather than jQuery data.
Font Awesome Free 7 is self-hosted under `src/vendor/assets`. Its Sass
modules use the same Dart Sass compiler, and Sprockets fingerprints its WOFF2
fonts. Version, license, and update instructions are in the
[Font Awesome vendor README](../src/vendor/assets/stylesheets/font-awesome/README.md).

## Visit forms and country search

Calendar and Trips share `visits/_form` and `visit_form.js`.
The country control's markup and configuration live in
`visits/_country_picker`, its scoped styles in `country_picker.scss`,
and its behavior in `country_picker.js`. The pure matcher in
`country_picker/search.js` owns search and exact-name normalization together,
including Arabic marks, German transliterations and typographic punctuation.
It sorts suggestions with the active locale's collation and preserves displayed
names and country codes. It submits the stable country
code from the SQL-free catalogue. Exact country-code matches and name prefixes
precede substring matches. Enter accepts a highlighted suggestion or an exact
name already typed; it never commits an unhighlighted partial match. Clearing
the control clears its submitted country code and restores input focus.
Keep asynchronous allowance feedback below the country control so recalculation
does not move its input or clear button. Hint dates and counts use the active
locale; the date-input shortcut continues to use its separate ISO value.
There is no continent prerequisite. Nationality controls remain independent.
Persisted countries still belong to continents for country-data imports and
localization; that domain association does not drive the visit form.

## Calendar and dialogs

Shared modal helpers handle transport, sanitized form rendering and focus;
page modules own refresh and continuation state, while each flow cancels its
superseded form loads.
Only the newest calendar refresh may replace results or feedback.

Mouse range selection uses pointer events independently of touch capability.
Calendar grids retain left-to-right date columns in every locale; horizontal
day-navigation keys follow that visual order even on an RTL page.
Keep all seven grid tracks within the viewport; localized weekday labels wrap
when fonts or text sizes need more room.
Sticky year controls and date scrolling use the measured header and year-control
heights, including when the mobile menu expands. Calendar language links retain
the viewed year, month and day. Country-change labels belong to
`DaysHelper#day_country_name` and the existing locale files, so cells,
tooltips and dialog summaries share the same translation.

Dialog controls use outlined white fields from `calculator_forms.scss`.
A separate information panel below the fields follows the draft dates and
country. It separates entry and visa information from the departure day's
usage, remaining days and overstay warning. The allowance endpoint replaces an
edited record with an unsaved draft for that preview and never writes records.
Overlapping drafts use the model's overlap rule and omit the departure preview
until their dates can be calculated as a valid itinerary.
Keep the selected-day summary for the nationality/visit-choice steps only; the visit
form's date fields provide that context once editing begins.
Calendar tooltips and that information panel share warning messages through
`DaysHelper#day_warnings`. A next-trip constraint never grants a positive
Schengen allowance when the calculated allowance is exhausted.
Next-trip limits include the shared departure/entry date, matching visit overlap
validation. Freedom-of-movement calendar days show no 90/180-day deadline.
Visit totals that exclude an arrival in Schengen on the shared departure date
carry an explanatory note; the calendar includes that arrival in its daily total.
`Schengen::Days::Calculator#maximum_stay_from` owns the inclusive
arrival-to-departure allowance. Its forecast uses only actual historical days
leaving the rolling 180-day window; recorded future trips never replenish it.
For days already spent in Schengen, `max_remaining_days` describes the
additional days after that date. Popups use the inclusive stay length, while
calendar tooltips account for the day already counted.

`visit_visa_flow.js` owns the Add Visa substep shared by Calendar and Trips.
It retains the original visit form DOM while loading a JSON visa form; Back,
Escape, validation and successful saves preserve the visit draft. The owning
page handles the `visit:visa-saved` event: Calendar refreshes in place.
Trips defers its refresh until pending saves and form loads finish and all
dialogs close.
Modal HTML rendering stays in the shared sanitizer-backed helper, including on
nonce-free documents. Inline substeps use the shared form-focus helper to focus
the first field or validation error when their content changes.
The renderer emits `modal:form-rendered` for form initialization and the
calendar's day-summary visibility, including after delayed visa-form loads and
when restoring a retained visit draft.

## Trips tables

Trips keeps one set of Edit/Delete links per record. Below the desktop table
breakpoint, `responsive_table.scss` places that action cell beside the
country title, with the date range below. Keep these rules scoped to
`.trips-table` so the visa and traveler tables keep their own layouts.

## Third-party scripts and document policy

Shared deferred startup lives in `third_party_scripts.js`, while
`adsense.js` owns SDK loading and slot requests in the core bundle. Views
provide public configuration through data attributes and render
`adsense-slot` placeholders; the initializer adds Google's class
and requests each slot once the SDK is loaded and the slot is visible with a
positive width. Pending slots are observed for responsive layout changes. Keep
ad requests out of individual views.

HTML responses enforce a content policy that authorizes fingerprinted script
entrypoints by their Sprockets integrity hashes and blocks inline event handlers.
Keep executable view code in bundled assets. Calculator dialogs receive JSON
and render form markup through the shared sanitizer. Never put a nonce in
shared cached HTML. Recovery and claim pages keep their stronger, script-free
policy.

Advertising and browser Analytics remain enabled. The policy permits eval for
AdSense compatibility and inline CSS for the existing styles and widgets.
Google's live Analytics and advertising SDKs cannot be pinned to immutable SRI
hashes; their third-party script integrity risk remains accepted. Moving the
Analytics loader into the trusted bundle does not remove that risk. Review these
exceptions when changing vendors or their supported CSP requirements.
