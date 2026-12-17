(function(page) {
  'use strict';

  function allowedRoute(value, prefix, paths) {
    try {
      var url = new URL(value, window.location.href);
      return url.origin === window.location.origin && !url.username && !url.password && !url.search && !url.hash &&
        url.pathname.indexOf(prefix + '/') === 0 && paths.test(url.pathname.slice(prefix.length));
    } catch (error) {
      return false;
    }
  }

  function updatePlannerLinks(active) {
    // Only rewrite local planner paths. Keep dates, actions and anchors intact.
    var route = /^(\/(?:[a-z]{2}(?:-[A-Z]{2})?\/)?)(visits|days)(?=[?#]|$)/;
    document.querySelectorAll('a[href^="/"]:not([data-returning-cta])').forEach(function (link) {
      if (!active) {
        if (link.dataset.publicPlannerHref) {
          link.setAttribute('href', link.dataset.publicPlannerHref);
          delete link.dataset.publicPlannerHref;
        }
        return;
      }
      var href = link.getAttribute('href');
      if (href.startsWith('/my/') || !route.test(href)) return;
      link.dataset.publicPlannerHref = href;
      link.setAttribute('href', href.replace(route, '$1my/$2'));
    });
    document.querySelectorAll('[data-returning-cta="true"]').forEach(function (link) {
      if (active) {
        if (!link.dataset.originalLabel) link.dataset.originalLabel = link.textContent;
        if (!link.dataset.originalHref) link.dataset.originalHref = link.getAttribute('href') || '';
        if (link.dataset.returningLabel) link.textContent = link.dataset.returningLabel;
        if (link.dataset.returningHref) link.setAttribute('href', link.dataset.returningHref);
      } else if (link.dataset.originalLabel || link.dataset.originalHref) {
        if (link.dataset.originalLabel) link.textContent = link.dataset.originalLabel;
        if (link.dataset.originalHref) link.setAttribute('href', link.dataset.originalHref);
      }
    });
  }

  function continueToPlanner(path, headerUrl, initialSearch) {
    if (!page.isCalculatorPage() || typeof path !== 'string') return false;
    var prefix = headerUrl.pathname.replace(/\/session_header$/, '');
    if (!allowedRoute(path, prefix, /^\/my\/(?:visits|days)$/)) return false;

    var destination = new URL(path, window.location.href);
    var presentation = new URLSearchParams(initialSearch);
    ['year', 'month', 'day', 'entry_date', 'exit_date', 'open'].forEach(function(name) {
      if (presentation.has(name)) destination.searchParams.set(name, presentation.get(name));
    });
    destination.hash = window.location.hash;
    window.location.replace(destination.toString());
    return true;
  }

  page.navigation = { allowedRoute, updatePlannerLinks, continueToPlanner };
})(window.PublicPage);
