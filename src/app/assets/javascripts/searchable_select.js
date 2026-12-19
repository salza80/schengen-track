(function(window) {
  'use strict';

  window.App.SearchableSelect = function(root, code, items, adapter) {
    var input = root.querySelector('[data-picker-search]');
    var list = root.querySelector('[data-picker-results]');
    var status = root.querySelector('[data-picker-status]');
    var clear = root.querySelector('[data-picker-clear]');
    var locale = document.documentElement.lang;
    var matcher = adapter.search;
    var numbers = new Intl.NumberFormat(locale);
    var dismissed = false;
    var showingInvalid = false;
    var active = -1;
    var matches = [];
    var lastPointerType = '';
    var restoringFocus = false;

    function updateClearButton() {
      clear.hidden = !input.value;
    }

    function close() {
      list.hidden = true;
      input.setAttribute('aria-expanded', 'false');
      input.removeAttribute('aria-activedescendant');
      if (!showingInvalid) status.textContent = '';
      active = -1;
    }

    function setCode(item) {
      var next = item ? matcher.code(item) : '';
      var changed = code.value !== next;
      var valid = !!(next || (!input.required && !input.value));
      code.value = next;
      input.setCustomValidity(valid ? '' : root.dataset.requiredMessage);
      if (valid) {
        showingInvalid = false;
        input.classList.remove('is-invalid');
        status.classList.remove('text-danger');
      }
      if (changed) code.dispatchEvent(new Event('change', { bubbles: true }));
    }

    function choose(item, options) {
      if (adapter.clearHelp) adapter.clearHelp();
      input.value = item.name;
      updateClearButton();
      if (code.value === matcher.code(item) && adapter.onReselect) adapter.onReselect();
      else setCode(item);
      close();
      dismissed = true;
      // On touch devices, release focus so the on-screen keyboard closes after picking an item.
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
      header.className = isSeparator ? 'picker-group-header picker-group-separator' : 'picker-group-header';
      header.setAttribute('role', 'presentation');
      header.textContent = text;
      nodes.appendChild(header);
    }

    function search() {
      dismissed = false;
      matches = matcher.matches(input.value);
      var helpStatus = adapter.showHelp && adapter.showHelp(input.value, matches);
      var nodes = document.createDocumentFragment();
      var group;
      matches.forEach(function(item) {
        if (adapter.group && !input.value.trim()) {
          var next = adapter.group(item);
          if (next !== group) appendGroupHeader(nodes, next, !!group);
          group = next;
        }
        var option = document.createElement('div');
        option.id = list.id + '-option-' + matcher.code(item);
        option.className = 'list-group-item list-group-item-action picker-option';
        option.setAttribute('role', 'option');
        option.setAttribute('aria-selected', 'false');
        if (adapter.decorate) adapter.decorate(option, item);
        option.textContent = item.name;
        // Keep focus on the combobox through touch, pen and mouse selection.
        option.addEventListener('pointerdown', function(event) {
          lastPointerType = event.pointerType || '';
          event.preventDefault();
        });
        option.addEventListener('mousedown', function(event) { event.preventDefault(); });
        option.addEventListener('click', function() {
          var touchLike = lastPointerType === 'touch' || lastPointerType === 'pen';
          lastPointerType = '';
          choose(item, { releaseFocus: touchLike });
        });
        nodes.appendChild(option);
      });
      list.replaceChildren(nodes);
      list.scrollTop = 0;
      list.hidden = false;
      input.setAttribute('aria-expanded', 'true');
      status.textContent = helpStatus || (matches.length ? root.dataset.resultsLabel.replace('__COUNT__', numbers.format(matches.length)) : root.dataset.noMatches);
      active = -1;
      input.removeAttribute('aria-activedescendant');
    }

    this.onDismiss = function(cancel) {
      root.addEventListener('focusout', function(event) {
        if (!root.contains(event.relatedTarget)) cancel();
      });
      root.addEventListener('keydown', function(event) {
        if (event.isComposing || event.keyCode === 229) return;
        if (event.key === 'Escape') cancel();
      });
      input.addEventListener('keydown', function(event) {
        if (event.isComposing || event.keyCode === 229) return;
        if (event.key === 'Enter') event.preventDefault();
      });
    };

    this.restore = function() {
      var selected = items.find(function(item) { return matcher.code(item) === code.value; });
      input.value = selected ? selected.name : '';
      setCode(selected);
      updateClearButton();
      if (adapter.clearHelp) adapter.clearHelp();
      close();
    };
    this.restore();
    // Returning focus to a trip after editing a visa must not reopen its options.
    input.addEventListener('focus', function() {
      if (restoringFocus || showingInvalid) return;
      if (!dismissed || !adapter.keepDismissed) search();
    });
    input.addEventListener('click', function() {
      showingInvalid = false;
      if (list.hidden) search();
    });
    input.addEventListener('input', function(event) {
      showingInvalid = false;
      status.classList.remove('text-danger');
      updateClearButton();
      setCode(adapter.commitOnInput && !event.isComposing ? matcher.exact(input.value) : null);
      search();
    });
    if (adapter.commitOnInput) {
      input.addEventListener('compositionend', function() {
        setCode(matcher.exact(input.value));
      });
    }
    input.addEventListener('blur', function(event) {
      var target = event.relatedTarget;
      if (target && target.form && target.form === input.form && (target.type === 'submit' || target.tagName === 'BUTTON')) {
        window.addEventListener('pointerup', function() {
          if (document.activeElement !== input) close();
        }, { once: true });
        return;
      }
      close();
    });
    input.addEventListener('invalid', function() {
      showingInvalid = true;
      close();
      input.classList.add('is-invalid');
      status.classList.remove('visually-hidden');
      status.classList.add('text-danger');
      status.textContent = input.validationMessage || root.dataset.requiredMessage;
    });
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
        else {
          var exact = matcher.exact(input.value);
          if (exact) choose(exact);
        }
      }
    });
    root.addEventListener('keydown', function(event) {
      if (event.isComposing || event.keyCode === 229) return;
      if (event.key === 'Escape' && (!list.hidden || (adapter.hasHelp && adapter.hasHelp()))) {
        event.preventDefault();
        event.stopPropagation();
        if (adapter.clearHelp) adapter.clearHelp();
        close();
        dismissed = true;
        if (document.activeElement !== input) {
          restoringFocus = true;
          input.focus({ preventScroll: true });
          restoringFocus = false;
        }
      }
    });
  };
})(window);
