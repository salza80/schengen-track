# Development and maintenance

## Setup and configuration

Start with the [README](../README.rdoc). In development and test, `src/config/secrets.yml`
supplies defaults for environment variables that [AppConfig](../src/lib/app_config.rb) reads.
Production uses [AWS Systems Manager Parameter Store](../deployment/docs/aws-setup.md).

- `bin/dev` regenerates country catalogues and sitemaps before starting Rails. Restart it after editing
  country data or translations. Run `bundle exec rails country_catalog:sitemaps` before
  starting Rails by another route.
- Use `db:prepare` to initialize or migrate your local database. Reserve `db:seed` for
  disposable data because it deletes existing people, users, countries, and continents before
  loading seed data.
- If precompiled assets hide local changes, run `bundle exec rails assets:clobber` from `src`.

## Country data and translations

[Country XML](../src/db/data/countries.xml) defines destinations and Schengen membership dates.
The [passport catalog](../src/db/data/passports.csv) defines traveller choices. Follow the
[visa data guide](visa-country-data.md) for sources, exclusions and the automatic passport backfill.
After applying migrations and editing inputs, run from `src` in this order.

```sh
bundle exec rails country_catalog:sitemaps
bundle exec rails db:update_countries
```

The first command validates and builds the localized catalogs and sitemaps. The second imports the
reference records by code. For translation-only changes, regenerate the catalogs.
Deployments build catalogues into the Lambda image and update database reference data
separately. Edit the sources because the generated JSON is ignored by Git.

Add translation keys in English, run `bundle exec rails i18n:add_placeholders`, fill in all
`[TRANSLATE]` markers, and run `bundle exec rails i18n:check`. Use `i18n:normalize` for
ordering and `i18n:remove_unused` after reviewing the unused keys. Register dynamic keys in
[`config/i18n-tasks.yml`](../src/config/i18n-tasks.yml).

Trip and visa lists and Calendar visit choices use `date.formats.travel`. Calendar labels and
allowance hints use the localized long date. Native date inputs submit ISO values.

## Local checks and dependencies

Run `bundle exec rails lint` from `src` for translation validation and
[strict Sass compilation](../src/lib/tasks/styles.rake). CI validates translations and reports
Sass deprecations as warnings during asset compilation.

Pass a path to run one Rails test file. Minitest 6 uses `--include` or `-i` to select tests by
name:

```sh
bundle exec rails test test/integration/public_header_browser_test.rb --include '/touch_calendar_opens/'
```

When updating deployment dependencies, align `@types/node` with
[`deployment/.nvmrc`](../deployment/.nvmrc), keep TypeScript within `ts-jest`’s peer range,
and keep CDK CLI versions aligned between [`package.json`](../deployment/package.json) and the
[deployment workflow](../.github/workflows/deploy-app.yml). Prefer compatible upstream updates
over overrides.
