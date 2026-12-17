# Frontend and calculator interface

## Assets

Sprockets fingerprints the Rails assets. Bootstrap 5.3 compiles with Dart Sass via
`dartsass-sprockets`. From `src`, use the same build order as the deployment image.

```sh
RAILS_ENV=production SECRET_KEY_BASE_DUMMY=1 bundle exec rails country_catalog:sitemaps assets:precompile
```

- Share Sass tokens in `_theme.scss`, keep Bootstrap’s legacy imports isolated in
  [`_bootstrap_compat.scss`](../src/app/assets/stylesheets/_bootstrap_compat.scss), and
  preserve the helper aliases in `application.scss` used by Bootstrap’s `@extend` rules.
- Use `data-bs-*` and Bootstrap’s `getInstance` API. jQuery and `jquery_ujs` handle existing
  interactions and remote Rails forms.
- Font Awesome is self-hosted. See its
  [vendor README](../src/vendor/assets/stylesheets/font-awesome/README.md) for version and
  update instructions.

## Personalising cached pages

Start in [public_page/session.js](../src/app/assets/javascripts/public_page/session.js).
It coordinates startup, history restoration and `PublicPage.refresh()` after in-place
calendar changes. Use the existing `/session_header` response for personalisation.
Keep [public HTML session-free](calculator.md#public-pages-and-private-calculations).

- `context.js` reads page and cookie hints. Only the server validates a session.
- `navigation.js` updates planner links and validates private redirects.
- `user_menu.js` sanitises menu markup and manages its per-tab cache.
- `planner_loading.js` ends the pre-paint wait and releases pending planner actions.
  Use `PublicPage.onContinuation` for actions that must wait for a possible redirect.

Run the matching [JavaScript tests](../deployment/test/public_page) from `deployment/`
with `npm test -- --runInBand public_page`. They cover cookie hints, routing, session
responses and planner actions. From `src/`, run `bundle exec rails test test/integration/public_page`
for [cache, SQL and browser regressions](../src/test/integration/public_page), including
delayed validation, expired sessions and logout.

## Visit forms and dialogs

Trips and Calendar share [`visits/_form`](../src/app/views/visits/_form.html.haml) and
[`visit_form.js`](../src/app/assets/javascripts/visit_form.js). Keep the allowance panel below
the fields so async updates leave the country control in place. The panel separates entry and
visa details from departure-day usage and warnings. The selected-day summary belongs to
passport and visit-choice steps.

[Searchable selects](../src/app/assets/javascripts/searchable_select.js) share keyboard,
touch and localized matching. The [destination adapter](../src/app/assets/javascripts/country_picker.js)
adds Schengen groups, legacy aliases and ranked matches. Only destinations accept exact
typed names. Each search adapter supplies its code accessor.

Render [passport fields](../src/app/views/shared/_passport_picker.html.haml) with a unique
`field_id`. Use `mode: :settings` for tracking metadata or `mode: :lookup` for Guide links.
Only immediate-save fields opt into `auto_submit: true`. The [passport adapter](../src/app/assets/javascripts/passport_picker.js)
enhances native selects, including replaced headers and modals.

The [homepage lookup](../src/app/assets/javascripts/passport_lookup.js) fetches one public `/about/answers/:code` fragment in the current locale.
It shares the Guide partial and cache deadline. CloudFront ignores query strings on
`/about*`, so keep the code in the path and the plain form redirect at `/passport-lookup`.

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

Register scripts with `trusted_javascript_tag`. The public planner's pre-paint cookie check
is a fixed script authorised by its exact CSP hash. Never interpolate request data into it.
Keep CSP in an `around_action`
so the layout’s hashes apply even when a passport prompt rendered by a
`before_action` skips the regular action and its after callbacks.

## Local asset regression checks

From `src`, build the [catalogues and sitemaps](development.md#country-data-and-translations)
and configure the test database. Run these checks with Chrome and ChromeDriver.
Set `CHROME_BIN` and `CHROMEDRIVER_PATH` if detection fails.

```sh
bundle exec rails test test/integration/document_content_security_browser_test.rb --include '/minimal_assets|inline_fallback|local_stylesheets/'
```

When changing the [layout](../src/app/views/layouts/application.html.erb), update
the expected bundles in these tests. Page styles must load without JavaScript.
Keep the [inline fallback](../src/app/assets/stylesheets/critical.css) sufficient
to select a passport on mobile if the application stylesheet fails.
