# Development and maintenance

## Local setup notes

The bundle loads the Rails frameworks used by the calculator and mail explicitly.

`bin/dev` regenerates the country catalogues before starting Rails. Restart
it after changing country data or translations. If starting Rails another way,
run `bundle exec rails country_catalog:generate` first.

`db:prepare` initializes and seeds a new local database or migrates an
existing one. Do not run `db:seed` against valuable data: this project's
seed file deletes existing users, people, countries, and continents before
loading sample data.

If stale precompiled assets hide local CSS or JavaScript changes, run:

```sh
bundle exec rails assets:clobber
```

## Configuration

Development and test settings are loaded from `src/config/secrets.yml`
through `AppConfig`. Production secrets are loaded from AWS Systems
Manager Parameter Store. See [AWS setup and runtime configuration](../deployment/docs/aws-setup.md)
for the required parameters.

## Country data

`src/db/data/countries.xml` is the source of truth for country codes,
names, Schengen membership dates, and visa requirements. After changing it, run
from `src`:

```sh
bundle exec rails db:update_countries
bundle exec rails country_catalog:generate
```

The first command updates persisted country records. The second regenerates the
localized, file-backed country catalogues used to render public pages without a
database query. Deployments update the database and build the catalogues into
the Lambda image automatically. Catalogue JSON is generated locally and ignored
by Git; do not edit it directly. CI generates it before tests and cache warm-up.

## Translations

The application supports English, German, Spanish, French, Hindi, Turkish,
Simplified Chinese, Brazilian Portuguese, and Arabic. Locale files live in
`src/config/locales`.

Trip and visa lists and calendar visit choices share
`date.formats.travel`: a localized month name and full year in the
language's date order. Keep native visit date inputs in
ISO form for submission; their visible format follows the browser locale.
Calendar information and allowance hints use the localized long date format.

From `src`:

```sh
bundle exec rails i18n:check
bundle exec rails i18n:add_placeholders
bundle exec rails i18n:remove_unused
bundle exec rails i18n:normalize
```

Add English strings first, generate placeholders, translate every
`[TRANSLATE]` value, then run `i18n:check`. Dynamic keys that cannot
be detected statically are configured in `src/config/i18n-tasks.yml`.

## Lint, tests, and dependencies

The [README](../README.rdoc) lists setup and test commands for Rails, the CDK
and header JavaScript, and the MCP Lambda's AWS Labs handler. Rails lint checks
translations and Sass in the working tree. The Sass check compiles the declared
assets with Sprockets and Dart Sass using a fresh in-memory cache. App deprecations fail
lint. The check allows the Bootstrap compatibility file's theme and Bootstrap
imports and known import, global built-in, color-function, and old `if()`
warnings inside Bootstrap's Sass directory.

CI runs translation validation and treats Sass deprecations as warnings in its
asset build. Compilation errors fail the build.

Run a focused test by passing its path to `bundle exec rails test`.
To select test names, use Minitest 6's `--include` (`-i`) option;
the old `--name`/`-n` aliases emit a deprecation warning:

```sh
bundle exec rails test test/integration/public_header_browser_test.rb --include '/touch_calendar_opens/'
```

Prefer compatible upstream dependency updates over adding overrides.
Keep `@types/node` on the same major as `deployment/.nvmrc`, and
keep TypeScript within `ts-jest`'s supported peer range. Keep the CDK CLI
versions in `package.json` and the deployment workflow aligned.
