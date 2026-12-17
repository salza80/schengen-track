// Measure the shared header after menu hydration, wrapping or mobile expansion.
// The calendar can also replace its year controls when refreshing a trip.
document.addEventListener('DOMContentLoaded', function() {
  const planner = document.querySelector('.calendar-sidebar-col')?.closest('main');
  if (!planner) return;

  const header = document.querySelector('nav.navbar');
  const calendar = planner.querySelector('.calendar-view-container');
  function updateOffsets() {
    if (header) planner.style.setProperty('--planner-header-height', header.getBoundingClientRect().height + 'px');
    if (calendar) {
      const yearNav = calendar.querySelector('.calendar-year-nav.sticky-top');
      calendar.style.setProperty('--calendar-year-nav-height', (yearNav ? yearNav.getBoundingClientRect().height : 0) + 'px');
    }
  }

  updateOffsets();
  if (typeof ResizeObserver !== 'undefined') {
    const observer = new ResizeObserver(updateOffsets);
    if (header) observer.observe(header);
    if (calendar) observer.observe(calendar);
  }
});
