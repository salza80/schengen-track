// Keep the calendar document, modal and viewport while Rails recalculates a year.
(function(window, document, $) {
  'use strict';

  var feedbackTimer;
  var refreshVersion = 0;

  function feedback(message, retry, keepVisible) {
    window.clearTimeout(feedbackTimer);
    var container = document.getElementById('calendar-feedback');
    container.replaceChildren();
    var notice = document.createElement('div');
    notice.className = 'alert mb-0 ' + (retry ? 'alert-warning' : 'alert-success');
    notice.textContent = message;
    if (retry) {
      var button = document.createElement('button');
      button.type = 'button';
      button.className = 'btn btn-outline-primary btn-sm ms-2';
      button.textContent = document.getElementById('calendar-content').dataset.retry;
      button.addEventListener('click', retry, { once: true });
      notice.appendChild(button);
    }
    container.appendChild(notice);
    if (!retry && !keepVisible) feedbackTimer = window.setTimeout(function() { container.replaceChildren(); }, 4000);
  }

  function refresh(afterRefresh, options) {
    var version = ++refreshVersion;
    options = options || {};
    var content = document.getElementById('calendar-content');
    content.setAttribute('aria-busy', 'true');
    if (options.saved) feedback(content.dataset.updating, null, true);
    var root = document.querySelector('.calendar-view-container');
    var url = '/' + document.documentElement.lang + '/my/days';
    return $.ajax({
      url: url + '.json',
      data: { year: root.dataset.selectedYear },
      dataType: 'json',
      cache: false
    }).then(function(data) {
      if (version !== refreshVersion) return;
      if (!data || typeof data.html !== 'string') throw new Error('Missing calendar');
      var content = document.getElementById('calendar-content');
      // Read at response time so a user who scrolls while waiting keeps that position.
      var header = document.querySelector('nav.navbar');
      var headerBottom = header ? header.getBoundingClientRect().bottom : 0;
      var returnElement = $('#visitModal').data('focus-return');
      var returnDate = returnElement && returnElement.getAttribute('data-date');
      var savedCell = cellForDate(options.anchorDate);
      var preferredCell = savedCell || returnElement;
      var returnRect = preferredCell && content.contains(preferredCell) ? preferredCell.getBoundingClientRect() : null;
      var anchor = (returnRect && returnRect.top >= headerBottom && returnRect.top < window.innerHeight)
        ? preferredCell
        : Array.from(content.querySelectorAll('.day-cell')).find(function(cell) {
            var rect = cell.getBoundingClientRect();
            return rect.top >= headerBottom && rect.top < window.innerHeight;
          });
      var date = anchor && anchor.dataset.date;
      var top = anchor && anchor.getBoundingClientRect().top;
      var scrollY = window.scrollY;
      var focusedDate = document.activeElement && document.activeElement.getAttribute('data-date');
      var html = window.App.htmlFragment(data.html);

      if (window.CalendarInteractions && window.CalendarInteractions.hideTouchDayPopover) {
        window.CalendarInteractions.hideTouchDayPopover();
      }
      content.querySelectorAll('[data-bs-toggle="tooltip"]').forEach(function(element) {
        var tooltip = bootstrap.Tooltip.getInstance(element);
        if (tooltip) tooltip.dispose();
      });
      var sidebarSelector = '.calendar-sidebar-col > .calendar-sidebar';
      var sidebarTop = content.querySelector(sidebarSelector)?.scrollTop;
      content.replaceChildren(html);
      var sidebar = content.querySelector(sidebarSelector);
      if (sidebar && sidebarTop) sidebar.scrollTop = sidebarTop;
      window.CalendarPresentation.initializeDayNavigation();
      var replacement = date && content.querySelector('[data-date="' + date + '"]');
      if (returnDate) $('#visitModal').data('focus-return', content.querySelector('[data-date="' + returnDate + '"]'));
      if (focusedDate) {
        var focusedCell = content.querySelector('[data-date="' + focusedDate + '"]');
        if (focusedCell) focusedCell.focus({ preventScroll: true });
      }

      document.body.removeAttribute('data-public-calculator-page');
      document.body.dataset.privateCalendar = 'true';
      var destination = new URL(url, window.location.origin);
      var viewer = new URLSearchParams(window.location.search);
      ['year', 'month', 'day'].forEach(function(name) {
        if (viewer.has(name)) destination.searchParams.set(name, viewer.get(name));
      });
      window.history.replaceState({}, '', destination.pathname + destination.search);
      window.CsrfBootstrap.installToken({ token: data.csrf_token });
      window.CalendarPresentation.initializeTooltips();
      window.CalendarInteractions.showDayInfo(window.CalendarInteractions.selectedDate, false);
      window.PublicPage.refresh();
      content.removeAttribute('aria-busy');
      if (options.saved) feedback(content.dataset.saved);
      else document.getElementById('calendar-feedback').replaceChildren();
      // Apply the offset after updating banners, settings and other content above the grid.
      window.scrollTo({
        top: replacement ? window.scrollY + replacement.getBoundingClientRect().top - top : scrollY,
        behavior: 'instant'
      });
      if (afterRefresh) afterRefresh();
    }).fail(function() {
      if (version !== refreshVersion) return;
      content.removeAttribute('aria-busy');
      feedback(options.saved ? content.dataset.savedRefreshError : content.dataset.refreshError, function() { refresh(afterRefresh, options); });
    });
  }

  function showForm(data) {
    window.ModalInteractions.renderForm('#visitModal', '#calendar-visit-form', '#saveVisitButton', data);
  }

  function cellForDate(date) {
    return date && document.querySelector('#calendar-content .day-cell[data-date="' + date + '"]');
  }

  $(document).on('show.bs.modal.calendarViewport', '#visitModal', function() {
    // Capture the underlying day before the modal locks the page or focuses a field.
    var trigger = $(this).data('focus-return');
    var cell = trigger && trigger.matches('#calendar-content .day-cell[data-date]') ? trigger : null;
    var top = cell && cell.getBoundingClientRect().top;
    $(this).data('calendar-viewport-anchor', cell && top >= 0 && top < window.innerHeight
      ? { date: cell.dataset.date, top: top }
      : null);
  });

  $(document).on('ajax:beforeSend', '#calendar-visit-form form[data-calendar-visit-form="true"]', function(event, xhr) {
    var form = this;
    var version = window.CalendarInteractions.dialogVersion;
    beforeSave.call(form);
    // Follow the request: replacing a dialog cleans up the old form's events.
    xhr.done(function(data) { saved.call(form, data, version); })
      .fail(function(response) { saveFailed.call(form, response, version); })
      .always(function() { completeSave.call(form); });
  });

  $(document).on('visit:visa-saved', '#visitModal', function(event, refreshInfo) {
    refresh(refreshInfo, { saved: true });
  });

  function beforeSave() {
    this.setAttribute('aria-busy', 'true');
    $(this).find('.calendar-save-error').remove();
    var label = document.getElementById('calendar-content').dataset.saving;
    $('#saveVisitButton').text(label).attr('aria-label', label).prop('disabled', true);
  }

  function completeSave() {
    this.removeAttribute('aria-busy');
    if (!document.documentElement.contains(this)) return;
    var $button = $('#saveVisitButton');
    $button.text($button.data('save-label')).attr('aria-label', $button.data('save-label')).prop('disabled', false);
  }

  function saved(data, version) {
    if (!data.saved) return;
    // Close the keyboard and modal before measuring the background's viewport.
    var $modal = $('#visitModal');
    var modal = bootstrap.Modal.getInstance($modal.get(0));
    // The modal clears its focus target on close; keep that date for the viewport.
    var trigger = $modal.data('focus-return');
    var anchorDate = trigger && trigger.getAttribute('data-date');
    var afterHide = function() {
      refresh(null, { saved: true, anchorDate: anchorDate });
    };
    if (!window.CalendarInteractions.isDialogCurrent(version)) {
      afterHide();
      return;
    }
    var viewportAnchor = $modal.data('calendar-viewport-anchor');
    $modal.one('hidden.bs.modal.calendarRefresh', function() {
      var cell = viewportAnchor && cellForDate(viewportAnchor.date);
      if (cell) {
        // Closing the modal can change the background scroll position. Restore the
        // pre-open offset before the refresh starts tracking viewport changes again.
        window.scrollBy({ top: cell.getBoundingClientRect().top - viewportAnchor.top, behavior: 'instant' });
      }
      afterHide();
    });
    window.ModalInteractions.hideModal($modal);
  }

  function saveFailed(xhr, version) {
    if (!window.CalendarInteractions.isDialogCurrent(version)) return;
    if (xhr.status === 422 && xhr.responseJSON && xhr.responseJSON.html) {
      showForm(xhr.responseJSON);
      return;
    }
    var error = document.createElement('div');
    error.className = 'calendar-save-error alert alert-danger';
    error.setAttribute('role', 'alert');
    var detail = xhr.responseJSON && xhr.responseJSON.error;
    error.textContent = detail && typeof detail.message === 'string' ? detail.message : document.getElementById('calendar-content').dataset.saveError;
    this.prepend(error);
    error.scrollIntoView({ block: 'nearest' });
  }

  $(document).on('ajax:beforeSend', '#calendar-visit-form .passport-step-form', function() {
    $(this).data('continuation', {
      version: window.CalendarInteractions.dialogVersion,
      entryDate: $(this).find('[name="entry_date"]').val(),
      exitDate: $(this).find('[name="exit_date"]').val()
    });
  });

  $(document).on('ajax:success', '#calendar-visit-form .passport-step-form', function(event, data) {
    if (!data.selected) return;
    var continuation = $(this).data('continuation');
    $('#visitModal').removeAttr('data-passport-required');
    if (window.CalendarInteractions.isDialogCurrent(continuation.version)) window.CalendarInteractions.showLoading();
    refresh(function() {
      if (window.CalendarInteractions.isDialogCurrent(continuation.version)) {
        window.CalendarInteractions.openAddModal(continuation.entryDate, continuation.exitDate);
      }
    });
  });

  $(document).on('ajax:error', '#calendar-visit-form .passport-step-form', function(event, xhr) {
    var continuation = $(this).data('continuation');
    if (!continuation || !window.CalendarInteractions.isDialogCurrent(continuation.version)) return;
    if (xhr.responseJSON && typeof xhr.responseJSON.error === 'string') {
      var error = document.createElement('div');
      error.className = 'alert alert-danger';
      error.setAttribute('role', 'alert');
      error.textContent = xhr.responseJSON.error;
      this.prepend(error);
    }
  });

  window.CalendarRefresh = { refresh: refresh, showForm: showForm };
})(window, document, window.jQuery);
