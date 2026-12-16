# Short-stay country data

Reviewed 15 December 2026 for ordinary short-stay travel. Names and demonyms are labels.
Use the code returned by the appropriate lookup. Never infer a passport from a trip,
place of residence or another traveller.

## Updating the lists

- [Destination XML](../src/db/data/countries.xml) defines 249 ISO 3166-1 alpha-2 entries
  and [XK for Kosovo](https://op.europa.eu/en/web/eu-vocabularies/countries-and-territories).
  Keep legacy visa and biometric columns for the transition. Do not use them for new guidance.
- [Passport CSV](../src/db/data/passports.csv) is the reviewed crosswalk. Each row specifies
  a stable code, independent movement flag, guidance state, ordered space-separated condition IDs,
  optional legacy match, official source, review date and English display name.
  Use `not_applicable` for free movement. Otherwise choose `visa_free`, `visa_required` or
  `conditional`. A conditional row can have no notes. Missing selections have no verdict.
- [Conditions](../src/db/data/passport_conditions.yml) own the general EU policy URL (`sources.eu_visa_policy`), shared source URLs and
  dates. Translate `passports.notes.<id>` in every locale. A review deadline calls for a
  manual check and never changes the rule automatically. Keep optional reading links separate.
- Run the [build and import](development.md#country-data-and-translations) in order.
  The [builder](../src/app/services/passport_catalog/builder.rb) hashes the parsed
  destinations, passport rows, conditions, sources and optional guidance links together.
  Translation files and sitemap templates are outside this revision.
  The MCP image reads codes and English names from the same CSV. The build compares these
  names with English Rails labels. Run the catalog tests and MCP tests after edits.
  Retire codes by removing them from the source. Never reuse a code or delete referenced rows.

## Reviewed crosswalk

The 199 populated `legacy_code` entries are the only automatic matches. Seven additional
codes use the app convention `issuer-variant`. These codes belong exclusively to the
passport catalog. They are not ISO destination codes. Keep ordinary British citizen as
`GB`, separate from `GB-BOTC`, `GB-BNO`, `GB-BOC`, `GB-BPP` and `GB-BS` (British subject).
`BS` alone means Bahamas. See Annex II part 3 and the
[UK nationality categories](https://www.gov.uk/types-of-british-nationality).
Keep `HK` and `MO` for SAR documents and `TW` subject to its identity number condition.

All 51 codes below remain valid destinations. A place-only legacy value is insufficient to
choose a document. The Guide keeps their URLs and asks for the actual passport.

| Legacy codes left unresolved | Reason |
| --- | --- |
| BL GF GP MF MQ NC PF PM RE TF WF YT | French overseas places |
| GU MP PR UM VI | US territories and outlying islands |
| AW BQ CW SX | Dutch Caribbean |
| CC CX HM NF | Australian external territories |
| CK NU TK | [New Zealand citizenship rules](https://www.immigration.govt.nz/about-us/news-centre/who-are-new-zealand-citizens/) |
| GG IM JE | Crown Dependencies |
| AQ AX BV SJ | Other territories and dependencies |
| AI BM FK GI GS IO KY MS PN SH TC VG | Ask which British or other status is on the document. No automatic BOTC match. |
| AS EH | American Samoa and Western Sahara require the actual document and status. See [US nationality guidance](https://travel.state.gov/content/travel/en/legal/travel-legal-considerations/Relinquishing-US-Nationality/Dual-Nationality.html) and the [Commission recognition list](https://home-affairs.ec.europa.eu/document/travel-documents-issued-third-countries-and-territorial-entities-part-i_en). Recognition alone does not grant exemption. |
| FO GL | Ask for the [Danish document](https://um.dk/nederlandene/nl/reis-en-verblijf/faq/). Keep `DK-FO` conditional given the [Faroe Islands protocol](https://eur-lex.europa.eu/legal-content/EN/TXT/PDF/?uri=OJ%3AL%3A1972%3A073%3AFULL#page=166). Keep `DK-GL` distinct under [Greenland’s EU arrangements](https://international-partnerships.ec.europa.eu/countries-obsolete/greenland_en). |

## Passport migration history

Current clients send `user.passport`. See the [API and MCP contract](#breaking-passport-contract-355).
The rollout steps and rollback commits below describe specific releases. For a new
release, choose a compatible rollback image that supports the current schema and API.

### Automatic passport backfill (#368)

The normal deployment runs migration `20261215130000` once per database, before
the reference import. It fills blank `people.passport_category_id` values for all
registered accounts and guests with `users.updated_at` at or after the 14-day
cutoff. The timestamp belongs to the account, not the traveller. Opening a page
does not necessarily refresh it. The update leaves both timestamps unchanged.

The migration uses the 199 unambiguous legacy matches frozen from the reviewed
passport CSV at revision `8fb1fa44554c15fa6e580b595c00e6f0b5107241bc5a40f42880534390af7b60`.
The historical snapshot supports upgrades from before the passport schema even
after #360 removes the runtime crosswalk. Keep it unchanged when the live catalog
evolves. On a populated database, missing reference rows are inserted by code.
The regular import then refreshes the complete catalog. A clean install with no
people skips the data update and relies on that import.

#### Verification and rollback

1. On a database with the current catalog already imported, the optional
   `bundle exec rails passports:backfill` dry run reports eligible travellers by
   legacy code. The temporary task uses the live crosswalk and the same cutoff
   and SQL. No manual apply step is required.
2. In the **Run database migrations** step, check the **Passport backfill**
   totals. They cover eligible profiles only. Older guest accounts are excluded.
   `matched` counts newly populated references, `selected` counts preserved choices,
   `conflict` counts primary/account disagreements, and `unmatched` includes missing
   and unmapped nationalities. Review any `changed` rows skipped after a concurrent
   edit. Later deployments that have already run this migration omit these totals.
3. On staging, verify a second dry run finds no remaining eligible matches,
   allowing for intervening writes. Compare aggregate counts and private snapshots
   of trip and visa IDs, dates and associations before and after deployment.
   Check a new BOTC traveller, a US traveller edited to BOTC, an unchanged US
   control, and unresolved Guam. Preserve existing choices and legacy fields.
   Older guests retain the current legacy fallback. Once it is removed, an
   unresolved traveller must choose a passport before seeing results.
4. For rollback, restore the previous passport-aware app and MCP images
   (`013d0ec2` for #368) against the same database. Recheck the profiles and trips
   before restoring the new images. Never clear passport selections on rollback.
   The migration cannot distinguish a copied value from a later user choice.
   Record the staging evidence before #355. Production rollout requires separate
   authorization and automatically includes the migration.

### Release notes for #356

The Guide, planner and agent results use the same passport requirements. Conditional
passports default to day counting alone. Travellers can now enable
[visa checks](calculator.md#visa-records-and-tracking) separately. From the start of a
note’s review date, omit that note, retain the general guidance and verify the source
before publishing a new deadline. The Guide limits its edge cache lifetime accordingly.
An exit balance reflects days used on that date. A later arrival can allow a longer stay.
For free movement, the standard balance is inapplicable (CSV `N/A`, API `null`).

1. Complete the staging rehearsal above and record the results before enabling the
   release. Local rehearsal used rollback commit `05f523fedd058089c06e76604677fd34c7bdd4e5`
   and import revision `8fb1fa44554c15fa6e580b595c00e6f0b5107241bc5a40f42880534390af7b60`.
   With 250 destinations and 206 passports, two US records matched and Guam and a
   blank remained unresolved. After editing one US record and creating a traveller,
   both BOTC selections and the US control survived rollback and restore. The trip and
   visa snapshots were unchanged. Repeat on staging before relying on this candidate.
2. Build Rails and MCP from one commit. Confirm the imported revision matches
   `PassportCatalog.revision`. Keep `user.nationality` for passport codes through #356.
   Check the deployed tools and resources, a BOTC trip to France, a conditional source
   link, free movement and separate guest and account claims. Check both one-use links
   reject a second claim.
3. Confirm the deployment invalidated CloudFront and finished cache warm-up. Check
   the English and localized Guide, including a conditional note, its official source,
   a retired territory and BOTC. Check anonymous cache hits have no private details.
4. If checks fail, restore both application and MCP images from the verified #354
   commit, retain the database and reference records, and repeat invalidation,
   warm-up and profile checks. Never revert to pre-passport binaries.

## Breaking passport contract (#355)

Deploy Rails, its public files and MCP from the same commit. The endpoint stays
`POST /api/v1/calculations`. OpenAPI 2.0.0 (document version) and MCP 0.2.0 require
`user.passport` and return `person.passport`. Update clients together. The former
`user.nationality` cannot supply a passport. A missing or blank choice returns
`missing_passport` on `user.passport`. Use `list_supported_passports` for the
traveller and `list_supported_countries` for each `trips[].country_code`.

1. Invalidate and warm the public cache. Check the published schema, tool list and
   both lookup resources. Create two GB-BOTC calculations for 60 days in France.
   Expect 60 used and 30 left. Claim one as a guest and one while signed in.
   Check the passport, trip and balance and reject a second claim on each link.
2. Check UA condition sources, DE free movement, GU rejected as a passport and
   GB-BOTC rejected as a destination. Test a bookmarked Guide URL and a profile edit.
3. If rollback is needed, redeploy Rails, assets, public schemas and MCP together
   from `026ed65017e4b615ca9cb635d9808c2d63ed46b3` (#369). Retain the database
   and catalog. Repeat cache invalidation and warm-up. Verify newly created and
   edited GB-BOTC profiles and a US control. Use the previous contract with fresh
   claims. Anonymous visitors may need to select a passport again.

Keep legacy profile fields through #360. Remove the temporary anonymous session
key migration, browser form normalization and old picker route then. Only
browser form submissions from open tabs use the previous field name. The
calculation API and MCP require the new field immediately. Retain public Guide slugs, `#nationality` anchors and country demonyms used
for localized headings. Direct Rails requests can still resolve old Guide queries.
Use path links publicly because CloudFront strips queries on cached Guide pages.

## Guide URLs and sitemaps

The [catalogue generator](../src/app/services/country_catalog/generator.rb) uses
the English demonym with spaces replaced by underscores across all locales.
A missing or shared demonym uses the code. Passport variants without a destination
row also use their code. Keep historically ambiguous names in
[`SHARED_GUIDE_NAMES`](../src/app/models/country_catalog.rb) even after changing
the labels. For example, “Virgin Islander” must still prompt for the actual passport.
Check [canonical redirects](../src/test/integration/about_canonical_redirect_test.rb)
when changing names.

CI and the deployment image build run `country_catalog:sitemaps`, which builds the
country catalogues first. Edit static page entries in each
[locale template](../src/config/sitemaps/). The index uses the newest
`lastmod` in each language. Keep dates tied to content changes, independent
of build time.
The passport URLs and index are generated automatically. Leave the generated
XML in `src/public/` out of Git. To rebuild locally, run
`bundle exec rails country_catalog:sitemaps` from `src`.
Set `AboutController::GUIDE_MODIFIED` to the date of the Guide content change.
This is separate from editorial review dates.
Run `bundle exec rails test test/integration/sitemaps_test.rb` to check the index,
dates, duplicates and eligible passport URLs for each language. The generator excludes
passports flagged `freedom_of_movement` from sitemaps only. They remain selectable
and their Guide URLs still work. Evaluate each passport code independently.

## Sources and exceptions

- Review [Regulation (EU) 2018/1806, Annexes I and II](https://eur-lex.europa.eu/eli/reg/2018/1806/2025-12-30/eng) including commencement conditions, subsequent amendments and suspensions. Check [EU document conditions](https://travel-europe.europa.eu/etias/how-to-apply/what-you-need-to-apply). ETIAS eligibility alone is insufficient to classify a visa exemption.
- Nauru remains visa-required. The waiver depends on an agreement and the [German Federal Foreign Office](https://www.auswaertiges-amt.de/en/visa-service/231148-231148) lists a visa as required. Keep Vanuatu separate from the exempt Pacific states.
- Seychelles stays conditional without a specific note pending clarification of the German biometric guidance against Annex II.
- Include Serbian Coordination Directorate documents in the biometric group following the [2024 amendment](https://www.consilium.europa.eu/en/press/press-releases/2024/07/22/council-decides-to-remove-visa-requirement-for-holders-of-serbian-passports-issued-by-serbian-coordination-directorate/).
- The biometric condition covers AL, BA, GE, MD, ME, MK, RS, UA and XK. [Georgia's suspension](https://eur-lex.europa.eu/eli/reg_impl/2026/496/oj/eng) concerns diplomatic, service and official passports. The planner assumes an eligible ordinary passport. Other special conditions, including Hong Kong and Macao SAR documents and Taiwan identity numbers, are not validated by the calculator.
- Bulgaria and Romania count toward the short-stay limit from 31 March 2024. The later
  removal of land border checks did not change that date. See the
  [Bulgarian](https://www.mfa.bg/en/services-travel/consular-services/travel-bulgaria/visa-bulgaria)
  and [Romanian](https://eviza.mae.ro/QASchengen) foreign ministries.

## Official guidance and monthly review

Add optional reading to [passport_guidance_links.xml](../src/db/data/passport_guidance_links.xml).
Use a unique stable ID, a passport code, a publisher, a short label, the HTTPS
URL and the date you checked the content. Use only primary sources published
by public authorities. Exclude news sites, government news articles, blogs,
commercial visa services and unofficial mirrors. Check both the publisher and
the final page after redirects. A government domain alone does not establish
that an article is guidance. For an unfamiliar host, confirm the authority
through its government directory, for example [Palau’s embassy directory](https://www.palaugov.pw/executive-branch/ministries/state/embasies-consulates/).
If automated access is blocked, verify the page manually before adding it.

Choose a display `category` independently of the publisher `group`. The
[shared partial](../src/app/views/shared/_passport_guidance.html.haml) shows
populated sections in this order on the Guide and, for conditional passports
only, in traveller settings.

- `general` covers the passport across destinations. Prefer the issuing authority's
  Schengen guidance or the local EU delegation. Omit the destination code.
- `bilateral` requires a destination code and an official source explicitly describing
  that country's separate short-stay arrangement for this passport. The calculator
  always uses the standard day count. Missing links do not establish eligibility.
- `additional` covers other specific topics such as entry systems, document types
  and visa application restrictions. Include the destination code when relevant.
  EU-wide waiver texts belong here because they do not grant separate national stays.

Use `passport_authority` for the traveller’s government or embassy, `eu_guidance`
for passport-specific EU publications on europa.eu or its subdomains, and
`destination_guidance` with a destination country code for the destination’s
government. Prefer the traveller’s own government or embassy. Classify by publisher even
when that embassy covers a specific destination. Only include a destination
government page if it adds information specific to that passport, such as a
bilateral procedure or a distinction between document types. A country name
in a general visa table alone is insufficient. Leave unverified groups empty.

For example, New Zealand’s SafeTravel advice is general. A German authority
explaining its arrangement with New Zealand belongs under bilateral with
`destination_country_code="DE"`. The [Guide tests](../src/test/integration/guide_links_test.rb)
cover these examples. Without a bilateral link, the Guide still explains the
limits of the calculator.

The [XML validator](../src/app/services/passport_catalog/guidance_links.rb)
requires unique IDs and ISO dates. It rejects URLs already present in the
conditions file. Keep mandatory citations there. Labels and publishers come
directly from XML in every language. Headings and destination names are localized.
The [database import](../src/app/models/passport_category.rb) stores the code,
movement flag, requirement and revision. The generated JSON supplies links
and notes without a database read.

### Monthly audit

Run the [Guidance audit workflow](../.github/workflows/guidance-audit.yml)
from GitHub Actions or run
`RAILS_ENV=test bundle exec rails country_catalog:audit` from `src`. The task rebuilds the
catalogues, checks the EU policy, passport sources, conditions and optional
links, and writes `tmp/guidance-audit.json`. It leaves source files and the
database unchanged. The same check runs at 06:17 UTC on the first of each month.

The job summary shows unique URLs, HTTP attempts, affected source IDs,
passport codes, manual review dates and approaching or recent destination
start dates. The `guidance-audit` JSON artifact also records the catalogue
revision and failure status (format version 1, retained for 90 days).
Compare reports from successive runs. Check even a green run for blocks,
redirects and upcoming deadlines.

- Check annual reviews and explicit deadlines 35 days ahead. Destination
  start dates within 35 days either side of the run are informational. Overdue reviews
  and reached deadlines fail the job. Inspect the current regulation, amendments
  and official guidance before changing a review date. A successful response
  alone never renews it. Review country dates against official announcements.
  Unrecorded rule changes and new countries require a separate manual review.
- A 404 or 410 gets one retry. Two missing responses fail the job. Check in
  a browser and compare previous runs before proposing a correction. Inspect
  redirects for generic landing pages. Access blocks, rate limits, ambiguous
  responses and network outages are inconclusive.
- For an agent reviewing the latest scheduled run, compare the JSON with the
  previous run, verify the publisher and passport scope of any replacement,
  and propose a small PR with evidence. Replace or hide a confirmed dead
  optional link. Preserve condition citations and generic verification advice.
  Run the catalog build and focused tests before review. No automatic edits,
  publication or changes to eligibility or day counts.
