# Frontend and calculator interface

## Assets

Sprockets fingerprints the Rails assets. Bootstrap 5.3 compiles with Dart Sass via
`dartsass-sprockets`. From `src`, use the same build order as the deployment image.

```sh
RAILS_ENV=production SECRET_KEY_BASE_DUMMY=1 bundle exec rails country_catalog:sitemaps assets:precompile
```

The [application layout](../src/app/views/layouts/application.html.erb) loads
`application.css` and `core.js`. Calendar adds `calendar.css` and `calendar_bundle.js`.
Trips and Visas share `visits_bundle.js`. Blog pages add `blog.css`. Keep the inline
[critical styles](../src/app/assets/stylesheets/critical.css) sufficient to choose
a passport on a narrow screen if the application stylesheet fails.

- Share Sass tokens in `_theme.scss`, keep Bootstrap’s legacy imports isolated in
  [`_bootstrap_compat.scss`](../src/app/assets/stylesheets/_bootstrap_compat.scss), and
  preserve the helper aliases in `application.scss` used by Bootstrap’s `@extend` rules.
- Use `data-bs-*` and Bootstrap’s `getInstance` API. jQuery and `jquery_ujs` handle existing
  interactions and remote Rails forms.
- Font Awesome is self-hosted. See its
  [vendor README](../src/vendor/assets/stylesheets/font-awesome/README.md) for version and
  update instructions.

## Visit forms and dialogs

Trips and Calendar share [`visits/_form`](../src/app/views/visits/_form.html.haml) and
[`visit_form.js`](../src/app/assets/javascripts/visit_form.js). Keep the allowance panel below
the fields so async updates leave the country control in place. The panel separates entry and
visa details from departure-day usage and warnings. The selected-day summary belongs to
passport and visit-choice steps.

The [country matcher](../src/app/assets/javascripts/country_picker/search.js) shares
normalization between search and exact validation. It handles locale collation, legacy aliases,
transliteration, and punctuation. Exact codes rank ahead of prefixes and substrings. Enter
commits the highlighted suggestion or an exact name. Clearing resets the submitted country code
and restores focus. Visit country selection is independent of passport and continent.

[`modal_interactions.js`](../src/app/assets/javascripts/modal_interactions.js) handles JSON
form transport, sanitized markup, focus, and the `modal:form-rendered` event. Page modules
cancel superseded form loads and own refresh state.
[`visit_visa_flow.js`](../src/app/assets/javascripts/visit_visa_flow.js) preserves the original
trip draft through the inline visa step, including Back, Escape, validation, and successful
saves. For stays spanning accession, use the preview's `counted_from_iso` for the visa
start date while retaining the actual arrival date in the trip draft. Calendar refreshes in place. Trips waits for pending saves and form loads to settle and
all dialogs to close.

## Calendar and responsive layout

- Keep Calendar’s seven columns within the viewport and left-to-right even in RTL locales.
  Arrow keys follow the visual order. Use one Tab stop, with Home and End for navigation and
  Enter or Space to open a date. Touch opens the dialog on the first tap. Pointer range
  selection stays available on hybrid devices.
- Measure sticky control heights and yield startup scrolling to user input. Preserve the viewed
  year, month, and day when changing language. Keep shared labels and warnings in
  [`DaysHelper`](../src/app/helpers/days_helper.rb).
- Replace only the displayed year’s content on refresh and preserve scroll position and any
  newer dialog. Ignore stale refresh responses. Retrying refreshed totals leaves the original
  save untouched. See
  [calculator routing and refresh](calculator.md#public-pages-and-private-calculations).
- Keep one Edit/Delete action cell per trip. In
  [`responsive_table.scss`](../src/app/assets/stylesheets/responsive_table.scss), scope the
  layout that puts those actions beside the country on narrow screens to `.trips-table`.

## Third-party scripts and document policy

[`third_party_scripts.js`](../src/app/assets/javascripts/third_party_scripts.js) defers AdSense startup until interaction or a short timeout. [Analytics](../src/app/assets/javascripts/analytics.js) waits for [Google’s consent callback](privacy-checks.md). [`adsense.js`](../src/app/assets/javascripts/adsense.js) owns SDK loading and
requests each slot once it is visible with positive width. Views supply configuration through
data attributes and slot placeholders.

[Document CSP](../src/app/controllers/concerns/document_content_security.rb) uses Sprockets
integrity hashes for bundled script entrypoints and blocks inline event handlers. Cached public
documents are nonce-free. Recovery and claim pages use a script-free policy. The main policy
allows eval for AdSense and inline styles for existing widgets. Google’s live Analytics and
advertising SDKs carry an accepted integrity risk because their contents change outside the
bundled asset releases.

Use `trusted_javascript_tag` for script entrypoints. Keep the CSP wrapper around
the passport check. A returning traveller without a passport can get the picker
directly from a `before_action`, skipping ordinary `after_action` callbacks.
The wrapper collects the layout’s hashes after rendering, including this early
response. Preserve any stricter policy already set by a sensitive page.

## Local asset regression checks

From `src`, build the [catalogues and sitemaps](development.md#country-data-and-translations)
and configure the test database. Run these checks with Chrome and ChromeDriver.
Set `CHROME_BIN` and `CHROMEDRIVER_PATH` if detection fails.

```sh
bundle exec rails test test/integration/document_content_security_browser_test.rb --include '/minimal_assets|inline_fallback|local_stylesheets/'
```

These tests also run in the normal CI suite. They check the expected local bundles
with external HTTPS requests blocked, exercise calculator controls, and check the
passport prompt at mobile and desktop widths. Keep the expected files in sync with
intentional changes to the layout. The application, calendar and blog stylesheets
must apply without JavaScript. Only optional web fonts use deferred activation.
A separate check disables the application stylesheet to exercise the inline CSS
fallback. It covers basic form usability, not full visual parity.
