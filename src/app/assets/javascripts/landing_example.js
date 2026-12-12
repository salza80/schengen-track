// Interactive rolling-window scenario switcher on the root landing page.
// Purely client-side demo isolated from visitor trips; zero inline handlers (CSP-safe).
(function(document) {
  'use strict';

  function initLandingExample() {
    var container = document.getElementById('example');
    if (!container || container.dataset.exampleBound === 'true') return;
    var buttons = Array.from(container.querySelectorAll('.landing-scenario-btn'));
    if (!buttons.length) return;
    container.dataset.exampleBound = 'true';

    var metricEl = document.getElementById('landing-example-metric');
    var resultEl = document.getElementById('landing-example-result-date');
    var takeawayEl = document.getElementById('landing-example-takeaway');
    var overSegmentEl = document.getElementById('landing-example-over');
    var railPastEl = document.getElementById('landing-rail-past');
    var railAwayEl = document.getElementById('landing-rail-away');
    var railPlannedEl = document.getElementById('landing-rail-planned');

    function setText(id, value) {
      var el = document.getElementById(id);
      if (el && value !== undefined) el.textContent = value;
    }

    function selectScenario(button) {
      var d = button.dataset;
      var isOver = d.over === 'true';

      buttons.forEach(function(btn) {
        var active = btn === button;
        btn.classList.toggle('is-active', active);
        btn.setAttribute('aria-selected', active ? 'true' : 'false');
      });

      if (metricEl) {
        metricEl.textContent = d.metric;
        metricEl.classList.toggle('is-over', isOver);
      }
      if (resultEl) resultEl.textContent = d.result;
      if (takeawayEl) takeawayEl.textContent = d.takeaway;
      if (overSegmentEl) overSegmentEl.hidden = !isOver;
      if (railPastEl && d.railPast) railPastEl.style.flex = d.railPast;
      if (railAwayEl && d.railAway) railAwayEl.style.flex = d.railAway;
      if (railPlannedEl && d.railPlanned) railPlannedEl.style.flex = d.railPlanned;

      setText('landing-col1-label', d.col1Label);
      setText('landing-col1-range', d.col1Range);
      setText('landing-col1-days', d.col1Days);
      setText('landing-col2-label', d.col2Label);
      setText('landing-col2-range', d.col2Range);
      setText('landing-col2-days', d.col2Days);
      setText('landing-col3-label', d.col3Label);
      setText('landing-col3-range', d.col3Range);
      setText('landing-col3-days', d.col3Days);
    }

    buttons.forEach(function(button) {
      button.addEventListener('click', function() { selectScenario(button); });
    });

    var initial = buttons.find(function(btn) { return btn.classList.contains('is-active'); }) || buttons[0];
    selectScenario(initial);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initLandingExample);
  } else {
    initLandingExample();
  }
})(document);
