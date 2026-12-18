(function(window, document) {
  'use strict';

  window.App.PassportPickerHelp = function(root, input, list, adapter) {
    var help = root.querySelector('[data-passport-help]');
    if (!help) return;

    var status = root.querySelector('[data-picker-status]');
    var normalize = adapter.search.normalize;
    var places = JSON.parse(help.dataset.places).map(function(place) {
      return { place: place, names: place.names.map(normalize) };
    });
    // Keyboard users should reach the help buttons before leaving the picker.
    list.before(help);

    function clear() {
      help.replaceChildren();
      help.hidden = true;
      status.classList.remove('visually-hidden');
    }

    adapter.clearHelp = clear;
    adapter.hasHelp = function() { return !help.hidden; };
    root.addEventListener('focusout', function(event) {
      if (!root.contains(event.relatedTarget)) clear();
    });

    adapter.showHelp = function(value, passports) {
      var query = normalize(value);
      clear();
      if (!query || adapter.search.exact(value) ||
          passports.some(function(passport) { return passport.code === value.trim().toUpperCase(); })) return;

      var code = value.trim().toUpperCase();
      var exact = places.filter(function(entry) {
        return entry.place.code === code || entry.names.includes(query);
      });
      // A complete place word (Aland, Virgin) beats an incidental mid-word
      // substring (New Zealand), but never hides a real passport whose word
      // starts with that query (island -> Marshall Islands).
      var words = function(name) { return name.split(/[^\p{L}\p{M}]+/u); };
      var wholeWord = function(name) { return words(name).includes(query); };
      var wordPrefix = function(name) {
        return words(name).some(function(word) { return word.startsWith(query); });
      };
      var placeWords = query.length >= 4 && !passports.some(function(passport) {
        return wordPrefix(normalize(passport.name));
      }) ? places.filter(function(entry) { return entry.names.some(wholeWord); }) : [];
      var preferred = exact.length ? exact : placeWords;
      var matches = preferred.length || passports.length || query.length < 3 ? preferred.slice(0, 3) : places.filter(function(entry) {
        return entry.names.some(function(name) {
          return name.includes(query);
        });
      }).slice(0, 3);

      if (preferred.length) passports.length = 0;
      if (!matches.length) {
        if (passports.length) return;
        return root.dataset.noMatches + ' ' + help.dataset.fallback;
      }

      help.hidden = false;
      // Announce the help rows without adding duplicate visible text.
      status.classList.add('visually-hidden');
      matches.forEach(function(entry) {
        var place = entry.place;
        var button = document.createElement('button');
        var details = document.createElement('div');
        var label = document.createElement('span');
        var message = document.createElement('p');
        details.id = input.id + '-help-' + place.code;
        details.className = 'picker-place-details';
        details.hidden = true;
        button.type = 'button';
        button.className = 'picker-place-button';
        button.textContent = place.name + ' ';
        button.setAttribute('aria-controls', details.id);
        button.setAttribute('aria-expanded', 'false');
        label.className = 'picker-place-label';
        label.textContent = help.dataset.label;
        button.appendChild(label);
        message.textContent = help.dataset.messageTemplate.replace('__PLACE__', place.name);
        details.appendChild(message);
        if (place.url) {
          var link = document.createElement('a');
          link.href = place.url;
          link.target = '_blank';
          link.rel = 'noopener noreferrer';
          link.textContent = help.dataset.guide;
          link.addEventListener('pointerdown', function() { link.focus({ preventScroll: true }); });
          details.appendChild(link);
        }
        button.addEventListener('pointerdown', function() { button.focus({ preventScroll: true }); });
        button.addEventListener('click', function(event) {
          event.stopPropagation();
          var open = details.hidden;
          Array.from(help.querySelectorAll('button')).forEach(function(other) {
            other.setAttribute('aria-expanded', 'false');
            other.nextElementSibling.hidden = true;
          });
          details.hidden = !open;
          button.setAttribute('aria-expanded', String(open));
        });
        help.append(button, details);
      });

      return help.dataset.label + ': ' + matches.map(function(entry) { return entry.place.name; }).join(', ');
    };
  };
})(window, document);
