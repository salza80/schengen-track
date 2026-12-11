// Interactive 2027 60+30 rolling-window example on the root landing page.
// Purely client-side demo isolated from visitor trips; zero inline handlers (CSP-safe).
(function(document) {
  'use strict';

  var DAY_MS = 864e5;

  function toUtcMs(isoDate) {
    return Date.parse(isoDate + 'T00:00:00Z');
  }

  function countInWindow(windowEnd, rangeStart, rangeEnd) {
    var overlapStart = Math.max(windowEnd - 179 * DAY_MS, rangeStart);
    var overlapEnd = Math.min(windowEnd, rangeEnd);
    return Math.max(0, Math.round((overlapEnd - overlapStart) / DAY_MS) + 1);
  }

  function initLandingExample() {
    var container = document.getElementById('example');
    var select = document.getElementById('landing-example-departure');
    if (!container || !select || container.dataset.exampleBound === 'true') return;
    container.dataset.exampleBound = 'true';

    var firstStart = toUtcMs('2027-01-01');
    var firstEnd = toUtcMs('2027-03-01');
    var returnStart = toUtcMs('2027-04-01');

    var metricEl = document.getElementById('landing-example-metric');
    var resultDateEl = document.getElementById('landing-example-result-date');
    var tripRangeEl = document.getElementById('landing-example-trip-range');
    var tripDaysEl = document.getElementById('landing-example-trip-days');
    var overSegmentEl = document.getElementById('landing-example-over');

    function render() {
      var exitIso = select.value;
      var exitMs = toUtcMs(exitIso);
      var used = countInWindow(exitMs, firstStart, firstEnd) + countInWindow(exitMs, returnStart, exitMs);
      var length = Math.round((exitMs - returnStart) / DAY_MS) + 1;
      var remaining = 90 - used;
      var selectedOption = select.options[select.selectedIndex];
      var exitLabel = selectedOption ? selectedOption.textContent : exitIso;

      var metricTemplate = container.dataset.metricTemplate || '%{used} of 90 days';
      metricEl.textContent = metricTemplate.replace('%{used}', String(used));
      metricEl.classList.toggle('is-over', remaining < 0);

      var statusText;
      if (remaining < 0) {
        statusText = container.dataset.statusOver || '1 day over the limit';
      } else if (remaining === 0) {
        statusText = container.dataset.statusZero || 'No days left';
      } else {
        statusText = container.dataset.statusLeft || '1 day left';
      }

      var resultTemplate = container.dataset.resultTemplate || 'Used on %{date} · %{status}';
      resultDateEl.textContent = resultTemplate
        .replace('%{date}', exitLabel)
        .replace('%{status}', statusText);

      if (tripRangeEl && selectedOption && selectedOption.dataset.range) {
        tripRangeEl.textContent = selectedOption.dataset.range;
      }

      if (tripDaysEl) {
        var daysTemplate = container.dataset.daysTemplate || '%{count} days';
        tripDaysEl.textContent = daysTemplate.replace('%{count}', String(length));
      }

      if (overSegmentEl) {
        overSegmentEl.hidden = remaining >= 0;
      }
    }

    select.addEventListener('change', render);
    render();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initLandingExample);
  } else {
    initLandingExample();
  }
})(document);
