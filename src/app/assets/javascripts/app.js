var App = App || {};
App.goToPassport = function(passport, locale) {
  const prefix = locale ? '/' + locale : '';
  window.location.assign(prefix + '/about/' + encodeURIComponent(passport));
};

// Some calculator controls stop click propagation, which prevents Bootstrap's
// document handler from closing an open person switcher. Capture outside clicks
// before page-specific handlers run so the switcher behaves consistently.
document.addEventListener('click', function(event) {
  var openMenu = document.querySelector('.person-switcher .dropdown-menu.show');
  var openSwitcher = openMenu && openMenu.closest('.person-switcher');
  if (!openSwitcher || openSwitcher.contains(event.target)) return;

  var toggle = openSwitcher.querySelector('[data-bs-toggle="dropdown"]');
  if (toggle && window.jQuery && jQuery.fn.dropdown) {
    jQuery(toggle).dropdown('toggle');
  }
}, true);


