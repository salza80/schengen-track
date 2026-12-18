(function(document) {
  'use strict';

  // Quick changes save immediately. Leaving the field without choosing should
  // show the last committed passport, never a search string that looks saved.
  function bindQuickChoice(select, picker, root) {
    var committed = select.value;
    if (select.closest('.dropdown-menu')) {
      // A mouse selection may end outside the menu. Keep the release on the input
      // so it is not interpreted as a separate outside click.
      root.querySelector('[data-picker-search]').addEventListener('pointerdown', function(event) {
        if (event.pointerType === 'mouse' && event.button === 0) {
          this.setPointerCapture(event.pointerId);
        }
      });
      // Bootstrap closes the traveller menu on button clicks, including Clear.
      root.querySelector('[data-picker-clear]').addEventListener('click', function(event) {
        event.stopPropagation();
      });
    }
    select.addEventListener('change', function() {
      if (!select.value) return;
      committed = select.value;
      var form = select.form;
      if (form.requestSubmit) form.requestSubmit();
      else form.submit();
    });
    function cancel() {
      if (select.value) return;
      select.value = committed;
      picker.restore();
    }
    picker.onDismiss(cancel);
  }

  function enhance(select) {
    if (select.hidden || !select.id) return;
    var root = document.getElementById('passport-picker').content.firstElementChild.cloneNode(true);
    var input = root.querySelector('input');
    var results = root.querySelector('[role=listbox]');
    var status = root.querySelector('[role=status]');
    input.id = select.id + '_search';
    results.id = select.id + '_results';
    status.id = select.id + '_status';
    input.setAttribute('aria-controls', results.id);
    input.setAttribute('aria-describedby', status.id);
    input.required = select.required;
    if (select.classList.contains('header-passport-select')) root.classList.add('header-picker');
    var labels = Array.from(select.labels);
    if (!labels.length) input.setAttribute('aria-label', results.getAttribute('aria-label'));
    var items = Array.from(select.options).filter(function(option) {
      return option.value && !option.disabled;
    }).map(function(option) { return { code: option.value, name: option.text }; });
    var adapter = {
      // Bootstrap restores focus after opening. Reopening the list moves Continue mid-click.
      keepDismissed: !!select.closest('.modal'),
      search: new App.SelectSearch(items, document.documentElement.lang, {
        code: function(item) { return item.code; }
      })
    };
    App.PassportPickerHelp(root, input, results, adapter);
    var picker = new App.SearchableSelect(root, select, items, adapter);
    select.required = false;
    select.hidden = true;
    labels.forEach(function(label) { label.htmlFor = input.id; });
    select.after(root);
    var container = select.closest('[data-passport-lookup]');
    if (container) adapter.onReselect = App.PassportLookup(container, select, picker);
    if (select.dataset.autoSubmit === 'true') bindQuickChoice(select, picker, root);
  }

  // Session headers and modal forms can be replaced without a page load.
  function initialize(node) {
    var selector = 'select[data-passport-picker]';
    if (node.matches(selector)) enhance(node);
    node.querySelectorAll(selector).forEach(enhance);
  }

  function start() {
    if (!document.getElementById('passport-picker')) return;
    initialize(document.body);
    new MutationObserver(function(records) {
      records.forEach(function(record) {
        if (record.target.closest('[role=listbox]')) return;
        record.addedNodes.forEach(function(node) {
          if (node.nodeType === 1 && node.isConnected) initialize(node);
        });
      });
    }).observe(document.body, { childList: true, subtree: true });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
  else start();
})(document);
