(function(window) {
  'use strict';

  window.App.CountrySearch = function(countries, locale) {
    var legacyNames = {
      en: { MK: 'Macedonia', SZ: 'Swaziland' },
      hi: { MK: 'मैसेडोनिया', SZ: 'स्वाज़ीलैंड' },
      'pt-BR': { MK: 'Macedônia' },
      ru: { MK: 'Македония', SZ: 'Свазиленд' },
      tr: { MK: 'Makedonya', SZ: 'Svaziland' },
      uk: { MK: 'Македонія', SZ: 'Свазіленд' },
      'zh-CN': { MK: '马其顿' }
    }[locale] || {};

    return new window.App.SelectSearch(countries, locale, {
      aliases: legacyNames,
      code: function(country) { return country.country_code; },
      rank: function(entry, query, code) {
        if (!query) return entry.item.schengen ? 0 : 1;
        var rank = -1;
        if (entry.code === code) rank = 0;
        else if (entry.names.some(function(name) { return name.startsWith(query); })) rank = 1;
        else if (entry.names.some(function(name) { return name.includes(query); })) rank = 2;
        return rank;
      }
    });
  };
})(window);
