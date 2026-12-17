(function(page) {
  'use strict';

  // The Rails layout starts the timer before paint, even if core.js never loads.
  var settled = false;

  function finishPlannerWait() {
    if (!window.plannerFallback) return;
    window.clearTimeout(window.plannerFallback);
    window.plannerFallback = null;
    document.documentElement.classList.remove('planner-pending');
  }

  function settle() {
    finishPlannerWait();
    settled = true;
    document.dispatchEvent(new window.CustomEvent('public-page:settled'));
  }

  page.onContinuation = function(callback) {
    if (page.isCalculatorPage() && page.hasSessionHint() && !settled) {
      document.addEventListener('public-page:settled', callback, { once: true });
    } else {
      callback();
    }
  };

  page.plannerLoading = {
    settle,
    finishPlannerWait,
    timedOut: function() { return window.plannerTimedOut && page.isCalculatorPage(); }
  };
})(window.PublicPage);
