//= require country_picker/search
// Searchable country control; only a catalogue country code is submitted.
(function(window) {
  'use strict';

  window.App.CountryPicker = function(root) {
    var countries = JSON.parse(root.dataset.countryOptions);
    var input = root.querySelector('[data-country-search]');
    var code = root.querySelector('[data-country-value]');
    var list = root.querySelector('[data-country-results]');
    var status = root.querySelector('[data-country-status]');
    var clear = root.querySelector('[data-country-clear]');
    var locale = document.documentElement.lang;
    var countrySearch = new window.App.CountrySearch(countries, locale);
    var numbers = new Intl.NumberFormat(locale);
    var active = -1;
    var matches = [];
    var dismissed = false;
    var lastPointerType = '';

    function updateClearButton() {
      clear.hidden = !input.value;
    }

    function close() {
      list.hidden = true;
      input.setAttribute('aria-expanded', 'false');
      input.removeAttribute('aria-activedescendant');
      status.textContent = '';
      active = -1;
    }

    function setCode(country) {
      var next = country ? country.country_code : '';
      var changed = code.value !== next;
      code.value = next;
      input.setCustomValidity(next ? '' : root.dataset.requiredMessage);
      if (changed) code.dispatchEvent(new Event('change', { bubbles: true }));
    }

    function choose(country, options) {
      input.value = country.name;
      updateClearButton();
      setCode(country);
      close();
      dismissed = true;
      // On touch devices, release focus so the on-screen keyboard closes after picking a country.
      if (options && options.releaseFocus) input.blur();
    }

    function highlight(index) {
      active = Math.max(0, Math.min(matches.length - 1, index));
      var options = Array.from(list.querySelectorAll('[role="option"]'));
      options.forEach(function(option, position) {
        option.classList.toggle('active', position === active);
        option.setAttribute('aria-selected', position === active ? 'true' : 'false');
      });
      var option = options[active];
      if (!option) return;
      input.setAttribute('aria-activedescendant', option.id);
      if (option.offsetTop < list.scrollTop) list.scrollTop = option.offsetTop;
      if (option.offsetTop + option.offsetHeight > list.scrollTop + list.clientHeight) {
        list.scrollTop = option.offsetTop + option.offsetHeight - list.clientHeight;
      }
    }

    function appendGroupHeader(nodes, text, isSeparator) {
      if (!text) return;
      var header = document.createElement('div');
      header.className = isSeparator ? 'country-group-header country-group-separator' : 'country-group-header';
      header.setAttribute('role', 'presentation');
      header.textContent = text;
      nodes.appendChild(header);
    }

    function search() {
      dismissed = false;
      var hasQuery = input.value.trim().length > 0;
      matches = countrySearch.matches(input.value);
      var nodes = document.createDocumentFragment();
      var showGroups = !hasQuery &&
        matches.some(function(country) { return country.schengen; }) &&
        matches.some(function(country) { return !country.schengen; });
      var addedOtherHeader = false;
      if (showGroups) {
        appendGroupHeader(nodes, root.dataset.schengenGroupLabel, false);
      }
      matches.forEach(function(country) {
        if (showGroups && !country.schengen && !addedOtherHeader) {
          appendGroupHeader(nodes, root.dataset.otherGroupLabel, true);
          addedOtherHeader = true;
        }
        var option = document.createElement('div');
        var badge = country.schengen ? root.dataset.schengenBadge : root.dataset.outsideBadge;
        option.id = list.id + '-option-' + country.country_code;
        option.className = 'list-group-item list-group-item-action country-option ' +
          (country.schengen ? 'is-schengen' : 'is-non-schengen');
        option.setAttribute('role', 'option');
        option.setAttribute('aria-selected', 'false');
        option.dataset.schengen = country.schengen ? 'true' : 'false';
        if (badge) {
          option.dataset.schengenBadge = badge;
          option.setAttribute('aria-label', country.name + ' (' + badge + ')');
        }
        option.textContent = country.name;
        // Keep focus on the combobox through touch, pen and mouse selection.
        option.addEventListener('pointerdown', function(event) {
          lastPointerType = event.pointerType || '';
          event.preventDefault();
        });
        option.addEventListener('mousedown', function(event) { event.preventDefault(); });
        option.addEventListener('click', function() {
          var touchLike = lastPointerType === 'touch' || lastPointerType === 'pen';
          lastPointerType = '';
          choose(country, { releaseFocus: touchLike });
        });
        nodes.appendChild(option);
      });
      list.replaceChildren(nodes);
      list.scrollTop = 0;
      list.hidden = false;
      input.setAttribute('aria-expanded', 'true');
      status.textContent = matches.length ? root.dataset.resultsLabel.replace('__COUNT__', numbers.format(matches.length)) : root.dataset.noMatches;
      active = -1;
      input.removeAttribute('aria-activedescendant');
    }

    var selected = countries.find(function(country) { return country.country_code === code.value; });
    if (selected) input.value = selected.name;
    setCode(selected);
    updateClearButton();
    input.addEventListener('focus', function() { if (!dismissed) search(); });
    input.addEventListener('click', function() { if (list.hidden) search(); });
    input.addEventListener('input', function() {
      updateClearButton();
      setCode(countrySearch.exact(input.value));
      search();
    });
    input.addEventListener('blur', close);
    clear.addEventListener('click', function() {
      input.value = '';
      updateClearButton();
      setCode(null);
      input.focus({ preventScroll: true });
      search();
    });
    input.addEventListener('keydown', function(event) {
      if (event.isComposing || event.keyCode === 229) return;
      if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
        event.preventDefault();
        event.stopPropagation();
        if (list.hidden) search();
        if (matches.length) highlight(active < 0 ? (event.key === 'ArrowDown' ? 0 : matches.length - 1) : active + (event.key === 'ArrowDown' ? 1 : -1));
      } else if (event.key === 'Enter' && !list.hidden) {
        event.preventDefault();
        if (active >= 0) choose(matches[active]);
        else if (code.value) {
          choose(countries.find(function(country) { return country.country_code === code.value; }));
        }
      } else if (event.key === 'Escape' && !list.hidden) {
        event.preventDefault();
        event.stopPropagation();
        close();
        dismissed = true;
      }
    });
  };
})(window);
