# Development and maintenance

## Setup and configuration

Start with the [README](../README.rdoc). In development and test, `src/config/secrets.yml`
supplies defaults for environment variables that [AppConfig](../src/lib/app_config.rb) reads.
Production uses [AWS Systems Manager Parameter Store](../deployment/docs/aws-setup.md).

- `bin/dev` regenerates country catalogues and sitemaps before starting Rails. Restart it after editing
  country data or translations. Run `bundle exec rails country_catalog:sitemaps` before
  starting Rails by another route.
- Use `db:prepare` to initialize or migrate your local database. Seeding uses the same
  reference import as deployment and adds a sample traveller only in an empty development database.
- If precompiled assets hide local changes, run `bundle exec rails assets:clobber` from `src`.

## Country data and translations

Follow the [country and passport guide](visa-country-data.md) to edit the source
data. After migrations, run from `src` in order.

```sh
bundle exec rails country_catalog:sitemaps
bundle exec rails db:update_countries
```

The first command builds the localized JSON in `config/country_catalog/` and
[static sitemaps](visa-country-data.md#guide-urls-and-sitemaps) in `public/`.
Git ignores both outputs. The second command imports reference records by code.
Run both after editing destinations, passports, conditions or official links so
the database revision matches the build. For translation or sitemap template
edits, run only the first command. Restart running Rails processes after rebuilding.

To check catalogue inputs and audit logic without contacting external publishers, run

```sh
bundle exec rails test test/models/country_catalog_test.rb test/models/passport_catalog_test.rb test/models/passport_guidance_links_test.rb test/lib/guidance_audit_test.rb
bundle exec rails test test/integration/guide_links_test.rb test/integration/sitemaps_test.rb test/integration/about_canonical_redirect_test.rb
```

The [monthly audit](visa-country-data.md#monthly-audit) checks live sources separately.

Add translation keys in English, run `bundle exec rails i18n:add_placeholders`, fill in all
`[TRANSLATE]` markers, and run `bundle exec rails i18n:check`. Use `i18n:normalize` for
ordering and `i18n:remove_unused` after reviewing the unused keys. Register dynamic keys in
[`config/i18n-tasks.yml`](../src/config/i18n-tasks.yml).

Trip and visa lists and Calendar visit choices use `date.formats.travel`. Calendar labels and
allowance hints use the localized long date. Native date inputs submit ISO values.

### Adding a new locale

Register a new locale end-to-end in a single PR so routes, caches, catalogues, sitemaps and tests stay aligned:

1. **Rails & i18n config:** Add the locale to `config.i18n.available_locales` in [`src/config/application.rb`](../src/config/application.rb), `locales` in [`src/config/i18n-tasks.yml`](../src/config/i18n-tasks.yml), `locale_names` in [`src/app/helpers/application_helper.rb`](../src/app/helpers/application_helper.rb), `locale_name` in [`src/lib/tasks/i18n_check.rake`](../src/lib/tasks/i18n_check.rake), and `inLanguage` in [`src/app/views/layouts/application.html.erb`](../src/app/views/layouts/application.html.erb). If the language uses non-English plural rules, add its CLDR rule under `src/config/locales/pluralization/` (loaded automatically by `I18n::Backend::Pluralization`).
2. **Translations & search aliases:** Translate all English YAML files under `src/config/locales/` (`<locale>.yml`, `about`, `blog`, `calculation_claim`, `countries`, `days`, `devise`, `passports`, `planner`, `user`, `visas`, `visits`), add any legacy country aliases in [`src/app/assets/javascripts/country_picker/search.js`](../src/app/assets/javascripts/country_picker/search.js), and run `bundle exec i18n-tasks normalize`.
3. **Catalogues & sitemaps:** Add `src/config/sitemaps/sitemap-<locale>.xml.erb` and run `bundle exec rails country_catalog:sitemaps` to generate `config/country_catalog/<locale>.json`, `public/sitemap-<locale>.xml`, and `public/sitemap.xml`.
4. **Routing, service worker & CloudFront:** Add the locale prefix to `BYPASS_PATH_RE` in [`src/app/controllers/pwa_controller.rb`](../src/app/controllers/pwa_controller.rb), add `"/<locale>": publicHtmlBehavior` in [`deployment/lib/http-api.ts`](../deployment/lib/http-api.ts), and add `<locale>\/|` to the public calculator cookie-stripping and Calendar year-normalization regexes in [`deployment/lib/createRedirectFunction.ts`](../deployment/lib/createRedirectFunction.ts).
5. **Verification:** From `src/`, run `bundle exec rails i18n:check`, `bundle exec rails lint`, and Rails integration/browser tests (including localized date formats, plural counts, 90/91-day parity against English, sitemaps, and country picker). From `deployment/`, run `npm test -- --runInBand cdk.test.ts country-search.test.ts`.

## Local checks and dependencies

Run `bundle exec rails lint` from `src` for translation validation and
[strict Sass compilation](../src/lib/tasks/styles.rake). CI validates translations and reports
Sass deprecations as warnings during asset compilation.

Pass a path to run one Rails test file. Minitest 6 uses `--include` or `-i` to select tests by
name:

```sh
bundle exec rails test test/integration/site_ui_browser_test.rb --include '/touch_calendar_shows_a_day_popover/'
```

When updating deployment dependencies, align `@types/node` with
[`deployment/.nvmrc`](../deployment/.nvmrc), keep TypeScript within `ts-jest`’s peer range,
and keep CDK CLI versions aligned between [`package.json`](../deployment/package.json) and the
[deployment workflow](../.github/workflows/deploy-app.yml). Prefer compatible upstream updates
over overrides.
