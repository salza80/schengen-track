# Calculator architecture

## Public pages and private calculations

Public `/visits` and `/days` HTML stays session-free. CloudFront strips cookies on the public
behaviors. Rails uses the generated `CountryCatalog` and a draft traveler to render without
SQL. [Cold-render tests](../src/test/integration/public_page/cold_render_test.rb) enforce that
boundary across all locales.

Private `/my/visits` and `/my/days` routes validate registered, guest, or passport session
state before calculating. Responses bypass shared caches. Requests without calculator state
redirect to the public page. Public CSV requests redirect to the private export.

- Public header hydration calls `/session_header` only with a session or flash hint. A
  validated session can continue to the matching private URL while keeping Calendar parameters
  and flash messages. After the menu response validates a traveller, public pages link
  directly to private Trips and Calendar. Keep the cached links public.
- On direct planner visits a session hint shows a temporary loading state. Reveal the
  public form on failure or timeout and ignore late redirects once editing is possible.
- Render flash messages as text. Use
  [DOMPurify](../src/vendor/assets/javascripts/dompurify/README.md) and the localized route
  allowlist for menu markup. Keep logout a native form submission.
- Calendar writes and passport changes use JSON. The private refresh renders the displayed
  year with the HTML page partial. Cancelled forms invalidate their pending loads and
  continuations. A completed save still refreshes totals if a newer form has opened. A page
  personalized in place revalidates the private route when restored from the browser’s
  back/forward cache.

See [CloudFront cache and forwarding rules](../deployment/docs/cloudfront.md) and the
[frontend guide](frontend.md) for rendering and interaction details.

## Allowance and stored history

- [`maximum_stay_from`](../src/app/services/schengen/days/calculator.rb) counts a hypothetical
  stay inclusively from arrival. Only recorded days before that arrival consume or release its
  allowance. On an occupied day, `max_remaining_days` counts additional days starting the next
  day. Freedom-of-movement travelers have no 90/180 deadline.
- For a visit across a country's Schengen start date, the first counted day is the later
  of arrival and accession. A visit ending before accession contributes no days. The calendar
  checks membership on the selected day. Visa coverage, preview and maximum stay start
  on the first counted day. The full itinerary duration still includes earlier days.
- The [allowance preview](../src/app/controllers/visits_controller.rb) substitutes an unsaved
  draft for an edited visit in both day and visa entry counts. It omits departure details
  for overlapping drafts, reports the conflicting trip for the active traveler and
  validates the dates again on save. New trips default to the day after the last exit.
  The next-trip constraint includes a shared departure/entry date
  and cannot grant days after the Schengen allowance is exhausted. A trip total that
  excludes a same-day arrival in Schengen carries a note.
- The web calculator displays and validates visits within ±20 years. It preserves older and
  out-of-window records, and retained history counts toward visa entry limits. Day generation
  has a hard bound covering the 40-year window plus 190 days.
- Each calculation owns a [visa-history snapshot](../src/app/services/schengen/visa_history.rb). It reuses indexed entry counts for Calendar, rows, and CSV. Overlapping visas follow the
  model’s start-date, end-date, then record-ID ordering. Visits use the count at arrival and Calendar includes all entries through that day.
  Order stops by arrival, departure and record ID. A new draft follows exact ties and an edit keeps its position. Keep derived state off persistent model instances.

## Visa records and tracking

- Visa-required and conditional passports allow visa storage regardless of tracking.
  Other passports retain edit and delete access to existing records only.
- An unset preference defaults on for visa-required passports and off for conditional
  passports. Preserve explicit choices across passport changes. Visa-free, free movement
  and missing selections always disable checks.
- Saving a visa leaves tracking unchanged. Only active tracking enables visa warnings and
  visa columns in CSV. Visa checks never change the rolling allowance.

The planner applies the current [passport classification](visa-country-data.md) to all visits.
With tracking enabled, CSV reports the visa recorded on the first counted date,
entries used and allowed for that record, and days outside all recorded visa
periods (blank without records). Unlimited entries are labelled “Unlimited”.
Determine crossings from the entire itinerary before assigning them to visa records.
A change in visa dates during an uninterrupted stay does not consume an entry.
Zero means unlimited. Legacy negative limits remain editable and skip the entry check.
Tracking does not verify the permitted duration printed on the visa.

## Reading the planner

Trips, Calendar, Visas and Manage Travelers use the active traveler's status as of today.
When the first available next entry is in the past, the sidebar uses today's allowance
and recomputes the last day. A trip is in progress on both arrival and departure.

The window excess is the amount above 90 in one 180-day window. The trip total counts
distinct days present above the limit, including days that have since rolled out.
The first affected date and the subset after today come from the same daily history.
For a continuous 214-day stay with no earlier travel, those figures are 90 excess
days at departure and 124 days over during the trip. Visa warnings are separate.
CSV exports the active traveller’s displayed trips in chronological order.
Days Over Limit and 90/180 Status at Departure describe the rolling window. Trip
Overstay Days and First Overstay Date describe the trip, including planned days.
Outside trips have blank allowance figures. Free movement omits those columns.

See [privacy checks](privacy-checks.md) for guest storage and optional services.

## API and guest limits

The API and MCP report `overstay_days` across all trips, counting each occupied
date over the limit once. `peak_window_excess_days` is the largest excess in one
180-day window. A 214-day stay gives 124 and 90 respectively. `days_used` and
`days_remaining` describe the final departure. All four are null for free movement.

API and MCP calculations default `user.visa_tracking_enabled` to false. The claim
preserves the preference. `person.visa_tracking_enabled` reports whether tracking
is active for that passport. Always relay `passport_guidance` regardless of tracking.

Visa records are optional. Each submitted visa requires an integer `no_entries`.
Use zero only for unlimited entries. Omit the visa if its limit is unknown.

| Operation | Limit |
| --- | --- |
| [API calculation creation](../src/app/controllers/api/v1/calculations_controller.rb) | 30 requests per 10 minutes per limiter identity |
| [Guest allocations](../src/app/controllers/concerns/guest_calculator_abuse_control.rb) | 30 per 10 minutes per client IP and per existing guest account, shared by trip, visa, traveler, and import creation |
| Guest reads | 60 per minute per client IP and guest account |
| [Guest storage](../src/app/services/guest_calculations/capacity.rb) | 20 travelers and 500 combined visits and visas per guest |

Exhausted quotas return HTTP 429. An unavailable limiter fails closed with HTTP 503 and
`Retry-After: 60`. Anonymous public pages bypass the application’s guest limiter. CloudFront
cache misses have a
[separate quota](../deployment/docs/cloudfront.md#origin-access-and-the-calculator-read-quota).

Guest creates check account-wide capacity under the guest’s database lock. Imports use the same
bounds and lock relevant users in ID order. Existing records stay editable and removable. If
the active traveler exceeds the record cap, the private HTML page shows a cursor-paginated
management view of up to 100 trips and 100 visas at a time.
