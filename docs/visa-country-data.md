# Maintaining country and passport data

A destination determines which travel days count. A passport determines the
traveller’s guidance. Use codes for lookups. For example, Guam (`GU`) is a
destination only, while `GB-BOTC` is a passport only. Never infer a passport
from a destination, residence or display name.

The catalogue build validates each source XML file against its adjacent XSD.
Keep both in sync. The country flag `additional_visa_waiver` is reporting
metadata only. Bilateral guidance comes from verified links and never adds days.

## Add or change a destination

1. Edit [countries.xml](../src/db/data/countries.xml). Follow an existing record,
   including the boolean field `EU_member_state`. Use a unique uppercase
   ISO alpha-2 code (`XK` for Kosovo) and an existing [continent](../src/db/data/continent.xml).
2. Set `schengen_start_date` to the first day that counts toward the allowance
   (`YYYY-MM-DD`), or leave it empty. Verify the date independently of EU membership
   and border checks. Test the day before, the first counted day and a trip spanning
   both. For example, see the [Bulgarian](https://www.mfa.bg/en/services-travel/consular-services/travel-bulgaria/visa-bulgaria) and
   [Romanian](https://eviza.mae.ro/QASchengen) sources and the [boundary test](../src/test/models/country_catalog_test.rb).
   See the [calculation rules](calculator.md#allowance-and-stored-history).
3. Add the name and both singular and plural demonyms in every [countries.*.yml](../src/config/locales/).
   For Australia the keys are `AU_name`, `AU_nationality` and `AU_nationality_plural`.
   Keep the XML demonym for English reporting in `countries.nationality` and Guide aliases.
   Check [Guide URLs](#guide-urls-and-sitemaps) before changing an English demonym.

## Add or change a passport

- Edit [passports.csv](../src/db/data/passports.csv) only for a distinct travel
  document. Use the issuer’s destination code or `issuer-variant` for a distinct
  status. For a new variant, check the [label builder](../src/app/services/passport_catalog/builder.rb).
  The English label must match the CSV name used by MCP. Keep labels unique in each language.
- Pair `freedom_of_movement=true` with `not_applicable`. Otherwise use `visa_free`,
  `visa_required` or `conditional`. Record the official source ID and `reviewed_on`.
  [Visa tracking](calculator.md#visa-records-and-tracking) is a separate preference.
- For conditional passports, list condition IDs in display order, separated by spaces.
  Leave the list blank if no specific note is verified. Define sources and notes in
  [passport_conditions.yml](../src/db/data/passport_conditions.yml) and translate
  `passports.notes.<id>` in every locale. A note disappears on its `review_by`
  date. The underlying classification stays in effect.
- Update the
  [mapping tests](../src/test/models/passport_catalog_test.rb) for new exclusions
  or variants. Leave the [frozen backfill](../src/db/migrate/20261215130000_backfill_traveller_passports.rb)
  unchanged. Never reuse codes or delete referenced database rows.
  Travellers without a saved passport choose one when they return.

When reviewing an exemption, check [Regulation (EU) 2018/1806, Annexes I and II](https://eur-lex.europa.eu/eli/reg/2018/1806/2025-12-30/eng)
and later amendments for effective dates and document scope. For example, check
the [2024 amendment](https://www.consilium.europa.eu/en/press/press-releases/2024/07/22/council-decides-to-remove-visa-requirement-for-holders-of-serbian-passports-issued-by-serbian-coordination-directorate/) before excluding Serbian Coordination Directorate
documents. The Seychelles row is conditional without a note because the
biometric requirement needs confirmation against Annex II.

## Official guidance links

Keep the shared EU policy (`sources.eu_visa_policy`) and condition citations in
the conditions file. Add optional reading to [passport_guidance_links.xml](../src/db/data/passport_guidance_links.xml).
Verify the publisher, final HTTPS page and passport scope. Use official government
or EU guidance only. Copy an existing entry and give it a unique ID and review date.

| Category | When to use it |
| --- | --- |
| `general` | Advice for this passport across destinations. Omit the destination code. |
| `bilateral` | A source explicitly describing a separate arrangement. Require `destination_country_code`. These links never change day counts. |
| `additional` | Other specific advice, such as a restriction on applications. Include the destination code when relevant. |

Choose the publisher `group` separately. Use `passport_authority` for the issuer
or its embassy, `eu_guidance` for europa.eu and its subdomains, or
`destination_guidance` for a destination government. The last requires a destination
code and passport-specific advice. The [validator](../src/app/services/passport_catalog/guidance_links.rb)
rejects duplicate condition URLs. Link labels and publishers appear verbatim in every locale.

## Guide URLs and sitemaps

The English demonym with spaces replaced by underscores supplies the slug in
all languages. Missing or shared demonyms and passport variants use codes.
Preserve historically ambiguous aliases in [`SHARED_GUIDE_NAMES`](../src/app/models/country_catalog.rb)
so old links still prompt for a choice.

Update `AboutController::GUIDE_MODIFIED` when Guide content changes. Edit static
page entries in the [locale templates](../src/config/sitemaps/). The build adds
passport URLs, excluding free-movement passports, and derives each index date
from the newest page date. Excluded Guides remain accessible.

## Build and verify

Follow the [build, import and test steps](development.md#country-data-and-translations).
The JSON supplies guidance without SQL. The database stores passport codes,
movement flags, requirements and the revision shared by all four data sources.
For code or name changes, run the [MCP tests](../README.rdoc) too. Check
`list_supported_passports` for `user.passport` and `list_supported_countries` for
`trips[].country_code`. Deploy Rails and MCP from the same commit.

## Monthly audit

The [workflow](../.github/workflows/guidance-audit.yml) runs on the first of each
month at 06:17 UTC. To run locally from `src`, use
`RAILS_ENV=test bundle exec rails country_catalog:audit`. Inspect
`tmp/guidance-audit.json` or download the `guidance-audit` artifact.

- Two 404/410 responses, overdue annual reviews and reached deadlines fail the job.
  Check redirects, access blocks and network errors manually even on a green run.
- Review deadlines up to 35 days ahead and destination start dates within 35 days
  either side of the run. Verify the current official text before changing data
  or renewing a date. The audit cannot detect unrecorded rule changes and never
  updates the sources.

### Gibraltar and the rolling allowance

Keep `GI` outside the Schengen membership catalogue. From **15 July 2026**,
Gibraltar shares the rolling 90/180 allowance for ordinary non-resident
short stays subject to that limit. The `Country` model keeps the non-member
counting date separate from `schengen_start_date`; this applies regardless of
which passport the ordinary short-stay visitor uses. For a trip spanning the
start date, count only the dates from 15 July inclusive. Shared travel days
are counted once. No trip dates or visa checks are changed.

The app does not collect Gibraltar residence, Gibraltar identity cards or
other special entitlements. In those cases, do not treat the displayed
allowance alone as authoritative. See [Gibraltar's treaty guidance](https://www.gibraltar.gov.gi/treaty/residents-and-travellers),
the [UK government's confirmation for non-resident visitors](https://hansard.parliament.uk/Lords/2026-10-20/debates/f519256b-9c41-4636-a7f8-bac1bb589a0c/GrandCommittee),
and the [provisional application decision](https://eur-lex.europa.eu/eli/dec/2026/1732/oj/eng).
