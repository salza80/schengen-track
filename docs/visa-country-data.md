# Short-stay country data

Reviewed 14 December 2026 for ordinary short-stay travel. Use the country code as the record identifier. Country names and demonyms are translated labels. The 249 ISO 3166-1 alpha-2 entries are supplemented by the [EU user-assigned XK code for Kosovo](https://op.europa.eu/en/web/eu-vocabularies/countries-and-territories). A territory code does not establish a passport holder's nationality.

## Updating the list

Edit `src/db/data/countries.xml`. Deployment runs `db:update_countries` for persisted records and `country_catalog:generate` for public pages. Verify both after a change. The localized Guide selects A records and builds its biometric note from the optional biometric_required field. The seed and update tasks store `biometric_required` in PostgreSQL for saved travelers. The catalog supplies the same flag for anonymous travelers. Missing XML flags default to false. This flag controls guidance only. The calculator does not validate travel documents. Update the independent code expectations in `test/models/country_catalog_test.rb` only after verifying a rule change.

| visa_required | Meaning |
|---|---|
| F | Freedom of movement. Destination membership is separately determined by schengen_start_date. |
| A | Short-stay exemption for eligible passports, subject to document conditions. |
| V | Visa-required path. Remaining territory entries need individual review before inferring any passport status. |
| P | Passport status needed. VI and VG use day counting only and show a notice. No passport nationality is inferred. |

## Sources and exceptions

- Review [Regulation (EU) 2018/1806, Annexes I and II](https://eur-lex.europa.eu/eli/reg/2018/1806/2025-12-30/eng) including commencement conditions, subsequent amendments and suspensions. Check [EU document conditions](https://travel-europe.europa.eu/etias/how-to-apply/what-you-need-to-apply). ETIAS eligibility alone is insufficient to classify a visa exemption.
- Nauru remains V. The waiver depends on an agreement and the [German Federal Foreign Office](https://www.auswaertiges-amt.de/en/visa-service/231148-231148) lists a visa as required. Keep Vanuatu separate from the exempt Pacific states.
- The biometric condition covers AL, BA, GE, MD, ME, MK, RS, UA and XK. [Georgia's suspension](https://eur-lex.europa.eu/eli/reg_impl/2026/496/oj/eng) concerns diplomatic, service and official passports. The planner assumes an eligible ordinary passport. Other special conditions, including Hong Kong and Macao SAR documents and Taiwan identity numbers, are not validated by the calculator.
- Bulgaria and Romania count toward the short-stay limit from 31 March 2024. The later
  removal of land border checks did not change that date. See the
  [Bulgarian](https://www.mfa.bg/en/services-travel/consular-services/travel-bulgaria/visa-bulgaria)
  and [Romanian](https://eviza.mae.ro/QASchengen) foreign ministries.
- Unique existing public slugs remain URL aliases for a single code. Shared demonyms open a choice page. Missing or shared demonyms use the code as their canonical slug.
