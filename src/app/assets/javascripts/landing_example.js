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

    var exitToggleEl = document.getElementById('landing-exit-toggle');
    var exitButtons = Array.from(container.querySelectorAll('.landing-exit-btn'));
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

    function applyMetricAndRail(d) {
      var isOver = d.over === 'true';
      if (metricEl) {
        metricEl.textContent = d.metric;
        metricEl.classList.toggle('is-over', isOver);
      }
      if (resultEl) resultEl.textContent = d.result;
      if (overSegmentEl) overSegmentEl.hidden = !isOver;
      if (railPastEl && d.railPast) railPastEl.style.flex = d.railPast;
      if (railAwayEl && d.railAway) railAwayEl.style.flex = d.railAway;
      if (railPlannedEl && d.railPlanned) railPlannedEl.style.flex = d.railPlanned;
    }

    function selectExitVariant(exitBtn) {
      exitButtons.forEach(function(btn) {
        var active = btn === exitBtn;
        btn.classList.toggle('is-active', active);
        btn.setAttribute('aria-pressed', active ? 'true' : 'false');
      });
      applyMetricAndRail(exitBtn.dataset);
      if (takeawayEl) {
        var selected = document.createElement('strong');
        selected.textContent = exitBtn.textContent.trim() + ' · ' + exitBtn.dataset.metric;
        takeawayEl.replaceChildren(selected, document.createTextNode(' ' + container.querySelector('[data-scenario="limit"]').dataset.takeaway));
      }
      setText('landing-col3-range', exitBtn.dataset.col3Range);
      setText('landing-col3-days', exitBtn.dataset.col3Days);
    }

    function selectScenario(button, moveFocus) {
      var d = button.dataset;

      buttons.forEach(function(btn) {
        var active = btn === button;
        btn.classList.toggle('is-active', active);
        btn.setAttribute('aria-selected', active ? 'true' : 'false');
        btn.tabIndex = active ? 0 : -1;
      });
      if (moveFocus) button.focus();

      applyMetricAndRail(d);
      if (takeawayEl) takeawayEl.textContent = d.takeaway;

      setText('landing-col1-label', d.col1Label);
      setText('landing-col1-range', d.col1Range);
      setText('landing-col1-days', d.col1Days);
      setText('landing-col2-label', d.col2Label);
      setText('landing-col2-range', d.col2Range);
      setText('landing-col2-days', d.col2Days);
      setText('landing-col3-label', d.col3Label);
      setText('landing-col3-range', d.col3Range);
      setText('landing-col3-days', d.col3Days);

      var isLimit = d.scenario === 'limit';
      if (exitToggleEl) exitToggleEl.hidden = !isLimit;
      if (isLimit && exitButtons.length) {
        var activeExit = exitButtons.find(function(btn) { return btn.classList.contains('is-active'); }) || exitButtons[0];
        selectExitVariant(activeExit);
      }
    }

    buttons.forEach(function(button, index) {
      button.addEventListener('click', function() { selectScenario(button, false); });
      button.addEventListener('keydown', function(event) {
        var isRtl = document.documentElement.dir === 'rtl';
        var nextIndex = null;
        if (event.key === 'ArrowRight') nextIndex = (index + (isRtl ? -1 : 1) + buttons.length) % buttons.length;
        else if (event.key === 'ArrowLeft') nextIndex = (index + (isRtl ? 1 : -1) + buttons.length) % buttons.length;
        else if (event.key === 'Home') nextIndex = 0;
        else if (event.key === 'End') nextIndex = buttons.length - 1;
        if (nextIndex === null) return;
        event.preventDefault();
        selectScenario(buttons[nextIndex], true);
      });
    });

    exitButtons.forEach(function(btn) {
      btn.addEventListener('click', function() { selectExitVariant(btn); });
    });

    var initial = buttons.find(function(btn) { return btn.classList.contains('is-active'); }) || buttons[0];
    selectScenario(initial, false);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initLandingExample);
  } else {
    initLandingExample();
  }
})(document);
