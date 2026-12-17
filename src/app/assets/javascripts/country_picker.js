//= require country_picker/search
(function(window) {
  'use strict';

  window.App.CountryPicker = function(root) {
    var countries = JSON.parse(root.dataset.countryOptions);
    new window.App.SearchableSelect(root, root.querySelector('[data-country-value]'), countries, {
      search: new window.App.CountrySearch(countries, document.documentElement.lang),
      code: function(country) { return country.country_code; },
      commitOnInput: true,
      group: function(country) {
        return country.schengen ? root.dataset.schengenGroupLabel : root.dataset.otherGroupLabel;
      },
      decorate: function(option, country) {
        var badge = country.schengen ? root.dataset.schengenBadge : root.dataset.outsideBadge;
        option.classList.add(country.schengen ? 'is-schengen' : 'is-non-schengen');
        option.dataset.schengen = country.schengen ? 'true' : 'false';
        option.dataset.schengenBadge = badge;
        option.setAttribute('aria-label', country.name + ' (' + badge + ')');
      }
    });
  };
})(window);
