// Hydrate date-dependent controls omitted from cached public calculator HTML.
document.addEventListener('DOMContentLoaded', function() {
  if (!window.PublicPage.isCalculatorPage()) return;

  function hydratePublicCalculatorDateControls() {
    var today = new Date();

    document.querySelectorAll('.calendar-jump-today').forEach(function(link) {
      var jumpUrl = new URL(link.href, window.location.origin);
      jumpUrl.searchParams.set('year', String(today.getFullYear()));
      jumpUrl.searchParams.set('month', String(today.getMonth() + 1));
      jumpUrl.searchParams.set('day', String(today.getDate()));
      link.href = jumpUrl.pathname + jumpUrl.search;
    });
  }

  hydratePublicCalculatorDateControls();
});
