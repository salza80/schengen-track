# Calculator architecture

## Public and private routes

Cacheable public pages render without SQL so anonymous traffic does not wake the
database. They use the generated `CountryCatalog` and a lightweight draft
person for presentation, resolving country codes to Active Record objects only
when submitted data is saved. A cold-render integration test enforces this
boundary across every supported locale.

Cached public pages fetch personalized header state only when
`has_calculator_session=1` or `has_flash_message=1` is present.
Anonymous visitors make no `/session_header` request. Older sessions
without a hint cookie keep the generic header until a dynamic calculator route
restores the hint.

Public `/visits` and `/days` pages always ignore session cookies.
CloudFront removes cookies before their cache lookup, and the public controller
subclasses never resolve a user or nationality session. Personal calculations
use explicitly uncached `/my/visits` and `/my/days` routes, including
localized URLs. These validate signed user, guest or nationality state before
running a calculator; visitors without that state return to the public page.
Forms keep their original mutation endpoints and redirect back to private
state when appropriate. Public CSV URLs redirect to the private export.

## Personalized header

On public calculator pages, the header endpoint can return a private
continuation only after validating the session. JavaScript accepts only the
expected local route and preserves calendar presentation parameters. Flash
messages are kept for that destination.

The header endpoint returns flash messages as plain text, which JavaScript
renders with `textContent`. Menu fragments pass through the locally
vendored DOMPurify sanitizer before insertion, with only the menu's required
markup and localized link/form routes allowed. Keep logout as a native submit
button and keep event handlers out of menu HTML. The version and manual update
instructions are in the [DOMPurify vendor README](../src/vendor/assets/javascripts/dompurify/README.md).

## Calendar rendering and refresh

Visit forms use native entry and exit date inputs, show inclusive stay length,
and search localized countries directly. Calendar keyboard navigation uses one
Tab stop with arrow keys, Home/End, and Enter/Space to open the selected day.
Save feedback distinguishes a pending save from saved visits awaiting refreshed
totals; retrying the totals never repeats the write. Cancelling a dialog also
invalidates pending form loads and nationality continuations.
Visit save completion follows the request even if a newer dialog replaces its
form; refresh the calendar without changing that newer dialog. Startup scrolling
yields to pointer, touch, wheel and keyboard interaction.

Calendar dates open their visit dialog with one tap. The visit form shows
allowance and visa details in one information panel below its editable fields;
missing visas offer an Add Visa action within the same dialog. Desktop hover
tooltips remain available.
Calendar nationality steps and visit forms use JSON, including on cached public
documents without a script nonce. After nationality selection or a visit save,
the private Calendar JSON response renders the displayed year's content using
the same partial as the HTML page. Replace only that content, retain the dialog,
and preserve the visible day's screen position. Do not rerun startup scrolling
or navigate to the saved visit's year. Public calendar GETs remain session-free;
only validated, uncached private routes may return personalized fragments.
Documents personalized in place revalidate their private route when restored
from the browser's back/forward cache, including after a session is cleared.

## Stored travel history

Trips and Calendar reads preserve stored visits. Their displayed calculations,
calendar helpers, and new-trip defaults use the supported ±20-year date window
without deleting records outside it. Date validation still applies to new and
updated visits. Retained history still counts toward a visa's lifetime entry
limit. Scheduled guest-account cleanup runs separately from page views.

## Calculation API and guest limits

Calculation creation requires the shared database rate limiter. Missing tables,
connection failures and other limiter database errors return HTTP 503 with a
60-second `Retry-After` and save no calculation records. The usual
30-request/10-minute quota still returns HTTP 429 when exhausted. A store outage
never grants a fresh quota or bypasses the limiter.

Guest web allocations share a 30-request/10-minute limit per verified client IP
and per existing guest account across trips, visas, travelers and claim imports.
Throttled requests return HTTP 429 before allocating a guest or travel records;
limiter outages return HTTP 503. Changing sessions or viewer-supplied identity
headers does not reset the IP quota. Registered accounts keep their normal saves.

Guests retain at most 20 travelers and 500 combined trips/visas across all their
travelers. Every model insert checks capacity while holding the guest user's
database row lock, so concurrent writers cannot pass separate count checks.
Imports use the same bounds and lock their source/existing guest in ID order
before copying. Existing records remain readable, editable and removable;
deletion frees space. Keep guest creation checks before password hashing and
keep cached public GETs free of limiter writes.

Guest calculation reads share a 60-request/minute quota per verified client IP
and guest account across Trips, Calendar and calendar lookups. Anonymous cached
pages do not consume this quota or query its store. Read quotas also fail closed.
Guests whose active traveler already exceeds the record cap get a private,
non-calculating management page with at most 100 trips and 100 visas per page.
Cursor navigation and CSRF-protected deletion remain available until the data
fits the calculation limit; reads never prune legacy records.

## Calculation internals

Each calculation owns one visa-history snapshot. It preloads applicable visas
and retained visits/countries once, computes entry counts once per visit and
reuses them in row rendering and CSV. Calendar counts use indexed entry timelines
and direct date lookups, preserving retained visa history without repeated
database queries or day-array copies. Visa boundary precedence matches the
latest applicable visa in the model, with record ID breaking exact date ties.
Same-day border groups preserve each visit's entry count in a linear pass.
Do not cache derived visa state on persistent
model instances. Day generation is bounded in days to the supported 40-year
window plus the 190-day forecast; oversized direct-service spans raise an error.
