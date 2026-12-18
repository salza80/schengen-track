// Pure matching rules shared by suggestion filtering and exact-name validation.
(function(window) {
  'use strict';

  window.App.SelectSearch = function(items, locale, adapter) {
    this.code = adapter.code;
    var collator = new Intl.Collator(locale, { sensitivity: 'base' });

    function normalize(value) {
      return value.toLocaleLowerCase(locale).normalize('NFD')
        // Fold Latin accents and Arabic vowel/hamza marks, preserving Indic vowels.
        .replace(/[\u0300-\u036f\u0640\u064b-\u065f\u0670]/g, '')
        .replace(/[\u2018\u2019\u02bc]/g, "'")
        .replace(/[\u2010-\u2015\u2212]/g, '-')
        .replace(/\s+/g, ' ').trim();
    }

    this.normalize = normalize;

    var entries = items.map(function(item) {
      var names = [normalize(item.name)];
      var code = adapter.code(item);
      var legacyName = adapter.aliases && adapter.aliases[code];
      if (legacyName) names.push(normalize(legacyName));
      if (locale.split('-')[0] === 'de') {
        var substitutions = { 'ä': 'ae', 'ö': 'oe', 'ü': 'ue', 'ß': 'ss' };
        var expanded = item.name.toLocaleLowerCase(locale).replace(/[äöüß]/g, function(letter) {
          return substitutions[letter];
        });
        var alternative = normalize(expanded);
        if (alternative !== names[0]) names.push(alternative);
      }
      return { item: item, code: code, names: names };
    }).sort(function(left, right) { return collator.compare(left.item.name, right.item.name); });

    this.exact = function(value) {
      var query = normalize(value);
      var exact = entries.filter(function(candidate) { return candidate.names.includes(query); });
      return exact.length === 1 ? exact[0].item : undefined;
    };

    this.matches = function(value) {
      var query = normalize(value);
      var code = value.trim().toUpperCase();
      if (!adapter.rank) {
        return entries.filter(function(entry) {
          return !query || entry.code === code ||
            entry.names.some(function(name) { return name.includes(query); });
        }).map(function(entry) { return entry.item; });
      }
      return entries.map(function(entry) {
        var rank = adapter.rank(entry, query, code);
        return { item: entry.item, rank: rank };
      }).filter(function(match) { return match.rank >= 0; })
        .sort(function(left, right) { return left.rank - right.rank; })
        .map(function(match) { return match.item; });
    };
  };
})(window);
