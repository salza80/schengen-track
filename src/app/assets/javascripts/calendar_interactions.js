// Calendar Interaction Handler
// Handles click-to-add/edit visits on calendar

(function() {
  'use strict';
  
  var CalendarInteractions = {
    // State management
    state: {
      isSelecting: false,
      startDate: null,
      endDate: null,
      selectedCells: []
    },
    
    // Store current visit ID for edit mode
    currentVisitId: null,
    dialogVersion: 0,
    lastTouchTime: 0,
    lastPointerType: null,
    activeTouchPopoverCell: null,
    activeTouchPopover: null,
    
    // Initialize on page load
    init: function() {
      var self = this;
      
      // Only bind once; refreshed calendar cells use delegated handlers.
      if (self.initialized || !$('.calendar-view-container').length) {
        return;
      }

      self.initialized = true;
      ModalInteractions.bindFocusGuard('#visitModal');
      $('#visitModal').on('modal:form-rendered', function() {
        document.getElementById('calendar-day-info').hidden = true;
      });
      
      // Track touch vs mouse input so touch behavior follows input capability, not viewport width.
      document.addEventListener('touchstart', function() {
        self.lastPointerType = 'touch';
        self.lastTouchTime = Date.now();
      }, { passive: true });
      document.addEventListener('pointerdown', function(e) {
        self.lastPointerType = e.pointerType || null;
        if (e.pointerType === 'touch' || e.pointerType === 'pen') {
          self.lastTouchTime = Date.now();
        } else if (e.pointerType === 'mouse') {
          self.lastTouchTime = 0;
        }
      }, { passive: true });

      // Dismiss touch day popover on outside tap, Escape, or modal open.
      $(document).on('click', function(e) {
        if (!self.activeTouchPopoverCell) return;
        if ($(e.target).closest('.calendar-touch-popover, .day-cell').length) return;
        self.hideTouchDayPopover();
      });
      $(document).on('keydown', function(e) {
        if (e.key === 'Escape' && self.activeTouchPopoverCell) {
          self.hideTouchDayPopover();
        }
      });
      $('#visitModal').on('show.bs.modal', function() {
        self.hideTouchDayPopover();
      });

      // Bind click handlers to day cells
      self.bindDayCellClicks();

      // Bind planner header Add Travel button (delegated so AJAX calendar refreshes keep working)
      $(document).on('click', '[data-action="add-visit"]', function(e) {
        e.preventDefault();
        $('#visitModal').data('focus-return', e.currentTarget);
        self.openAddModal(null, null);
      });
      
      self.bindDragToSelect();
      
      $('#visitModal').on('hide.bs.modal', function() {
        self.dialogVersion += 1;
        self.cancelFormRequest();
      });

      // Close modal cleanup
      $('#visitModal').on('hidden.bs.modal', function() {
        self.resetSelection();
      });
      
      // Bind modal Save button
      $('#saveVisitButton').on('click', function(e) {
        e.preventDefault();
        ModalInteractions.submitForm('#visitModal form', '#saveVisitButton');
      });

      ModalInteractions.bindSubmissionReset('#visitModal form', '#saveVisitButton');
      
      // Bind modal Delete button
      $('#deleteVisitButton').on('click', function(e) {
        e.preventDefault();
        var locale = $('html').attr('lang') || 'en';
        var deleteUrl = '/' + locale + '/visits/' + self.currentVisitId;
        var focusReturn = $('#visitModal').data('focus-return');
        $('#visitModal').removeData('focus-return');
        $('#visitModal').modal('hide');
        ModalInteractions.openDeleteModal(deleteUrl, { trigger: focusReturn });
      });

      var runContinuation = function() {
        var continuation = new URLSearchParams(window.location.search);
        if (continuation.get('open') === 'trip') {
          var entryDate = continuation.get('entry_date');
          var exitDate = continuation.get('exit_date');
          continuation.delete('open');
          continuation.delete('entry_date');
          continuation.delete('exit_date');
          window.history.replaceState({}, '', window.location.pathname + (continuation.toString() ? '?' + continuation.toString() : ''));
          self.openAddModal(entryDate, exitDate);
        }
      };

      if (window.PublicPageHydration && window.PublicPageHydration.onContinuation) {
        window.PublicPageHydration.onContinuation(runContinuation);
      } else {
        runContinuation();
      }
    },
    
    isTouchInteraction: function(e) {
      if (e && e.type === 'keydown') return false;
      if (this.lastPointerType === 'mouse') return false;
      if (Date.now() - this.lastTouchTime < 1000) return true;
      var hasTouchCapability = (navigator.maxTouchPoints || 0) > 0;
      if (hasTouchCapability && window.matchMedia && window.matchMedia('(hover: none), (pointer: coarse)').matches && e && e.type === 'click') {
        return true;
      }
      return false;
    },

    hideTouchDayPopover: function() {
      if (this.activeTouchPopover) {
        this.activeTouchPopover.dispose();
        this.activeTouchPopover = null;
      }
      if (this.activeTouchPopoverCell) {
        $(this.activeTouchPopoverCell).removeClass('touch-popover-active');
        this.activeTouchPopoverCell = null;
      }
    },

    showTouchDayPopover: function(cell) {
      var self = this;
      if (typeof bootstrap === 'undefined' || !bootstrap.Popover) {
        self.openDayModal(cell);
        return;
      }
      if (self.activeTouchPopoverCell === cell) {
        self.hideTouchDayPopover();
        return;
      }
      self.hideTouchDayPopover();

      var hoverTooltip = bootstrap.Tooltip.getInstance(cell);
      if (hoverTooltip) hoverTooltip.hide();

      var date = cell.getAttribute('data-date');
      var contentEl = document.getElementById('calendar-content');
      var dataset = contentEl ? contentEl.dataset : {};

      var wrapper = document.createElement('div');
      wrapper.className = 'calendar-touch-popover-body';

      if (date && /^\d{4}-\d{2}-\d{2}$/.test(date)) {
        var parts = date.split('-').map(Number);
        var dateHeading = document.createElement('div');
        dateHeading.className = 'calendar-touch-popover-date';
        dateHeading.textContent = new Intl.DateTimeFormat(
          document.documentElement.lang, { dateStyle: 'long' }
        ).format(new Date(parts[0], parts[1] - 1, parts[2]));
        wrapper.appendChild(dateHeading);
      }

      var details = document.createElement('div');
      details.className = 'calendar-touch-popover-details';
      details.replaceChildren(window.DOMPurify.sanitize(
        cell.getAttribute('data-bs-title') || '', {
          ALLOWED_TAGS: ['strong', 'span', 'br'], ALLOWED_ATTR: ['class'], RETURN_DOM_FRAGMENT: true
        }
      ));
      wrapper.appendChild(details);

      var actions = document.createElement('div');
      actions.className = 'calendar-touch-popover-actions';

      var editButton = document.createElement('button');
      editButton.type = 'button';
      editButton.className = 'btn btn-sm btn-primary calendar-touch-edit-btn';
      var editIcon = document.createElement('i');
      editIcon.className = 'fa fa-pen me-1';
      editIcon.setAttribute('aria-hidden', 'true');
      editButton.appendChild(editIcon);
      editButton.appendChild(document.createTextNode(dataset.editLabel || 'Edit'));
      editButton.addEventListener('click', function(ev) {
        ev.preventDefault();
        ev.stopPropagation();
        self.hideTouchDayPopover();
        self.openDayModal(cell);
      });
      actions.appendChild(editButton);

      if (cell.hasAttribute('data-visa-missing') && dataset.addVisaUrl) {
        var visaLink = document.createElement('a');
        visaLink.className = 'btn btn-sm btn-outline-primary';
        visaLink.href = dataset.addVisaUrl;
        visaLink.textContent = dataset.addVisaLabel || 'Add Visa';
        actions.appendChild(visaLink);
      }

      wrapper.appendChild(actions);

      var popover = new bootstrap.Popover(cell, {
        title: '',
        html: true,
        sanitize: false,
        trigger: 'manual',
        placement: 'auto',
        boundary: document.body,
        customClass: 'calendar-touch-popover',
        content: wrapper
      });
      popover.show();
      $(cell).addClass('touch-popover-active');
      self.activeTouchPopover = popover;
      self.activeTouchPopoverCell = cell;
    },

    openDayModal: function(cell) {
      var self = this;
      var $cell = $(cell);
      var version = ++self.dialogVersion;
      window.CalendarPresentation.setActiveDay(cell);
      $('#visitModal').data('focus-return', cell);
      if (!$('#visitModal').is('[data-nationality-required]')) self.showLoading();
      self.showDayInfo($cell.data('date'));
      $('.day-cell').each(function() {
        var tooltip = bootstrap.Tooltip.getInstance(this);
        if (tooltip) tooltip.hide();
      });
      $('#visitModal').modal('show');

      var date = $cell.data('date');
      if (!date) return;

      if ($('#visitModal').is('[data-nationality-required]')) {
        self.openAddModal(date, date);
        return;
      }
      // Check if this day has visits
      self.checkVisitsForDate(date, function(visits, error) {
        var modal = bootstrap.Modal.getInstance(document.getElementById('visitModal'));
        if (self.dialogVersion !== version || self.selectedDate !== date || !modal || !modal._isShown) return;
        if (error) {
          self.showLoadError(function() {
            document.querySelector('.day-cell[data-date="' + date + '"]').click();
          });
          return;
        }
        if (visits.length === 0) {
          // No visits - open ADD modal
          self.openAddModal(date, date);
        } else if (visits.length === 1) {
          // Single visit - open EDIT modal
          self.openEditModal(visits[0].id);
        } else {
          // Border day - choose a visit in the dialog
          self.showVisitChoices(visits);
        }
      });
    },

    // Bind click handlers to day cells
    bindDayCellClicks: function() {
      var self = this;
      
      $(document).on('click keydown', '.day-cell', function(e) {
        if (e.type === 'keydown' && window.CalendarPresentation.moveDay(this, e)) return;
        if (e.type === 'keydown' && e.key !== 'Enter' && e.key !== ' ') return;
        if (self.suppressNextClick && e.type === 'click') {
          self.suppressNextClick = false;
          return;
        }

        e.preventDefault();
        e.stopPropagation();

        if (self.isTouchInteraction(e) && $(this).hasClass('has-travel')) {
          window.CalendarPresentation.setActiveDay(this);
          self.showTouchDayPopover(this);
          return;
        }

        self.hideTouchDayPopover();
        self.openDayModal(this);
      });
      $(document).on('focusin', '.day-cell', function() {
        window.CalendarPresentation.setActiveDay(this);
      });
    },
    
    // Bind drag-to-select functionality
    bindDragToSelect: function() {
      var self = this;
      var mouseSelecting = false;

      $(document).on('pointerdown', '.day-cell', function(e) {
        var pointer = e.originalEvent || e;
        if (pointer.pointerType !== 'mouse' || pointer.button !== 0) return;
        self.suppressNextClick = false;
        
        mouseSelecting = true;
        self.state.isSelecting = true;
        self.state.startDate = $(this).data('date');
        self.state.selectedCells = [this];
        
        $(this).addClass('selecting');
        e.preventDefault();
      });
      
      $(document).on('pointerover', '.day-cell', function(e) {
        if (!mouseSelecting || !self.state.isSelecting || (e.originalEvent || e).pointerType !== 'mouse') return;
        
        var currentDate = $(this).data('date');
        if (!currentDate) return;
        
        // Update selection
        self.updateSelection(self.state.startDate, currentDate);
      });
      
      $(document).on('pointerup', function(e) {
        if (!mouseSelecting || !self.state.isSelecting || (e.originalEvent || e).pointerType !== 'mouse') return;
        mouseSelecting = false;
        
        if (self.state.isSelecting && self.state.selectedCells.length > 1) {
          // Multi-day selection completed
          var dates = self.getSelectedDateRange();
          $('#visitModal').data('focus-return', self.state.selectedCells[0]);
          // A drag's click may target the grid rather than either day cell.
          self.suppressNextClick = true;
          setTimeout(function() { self.suppressNextClick = false; }, 0);
          self.openAddModal(dates.start, dates.end);
        }
        
        self.resetSelection();
      });

      function cancelDrag() {
        mouseSelecting = false;
        if (self.state.isSelecting) self.resetSelection();
      }
      $(document).on('pointercancel', function(e) {
        if ((e.originalEvent || e).pointerType === 'mouse') cancelDrag();
      });
      $(window).on('blur', cancelDrag);

      // Mobile touch-and-hold + drag date range selection
      var LONG_PRESS_MS = 350;
      var MOVE_CANCEL_PX = 10;
      var touchTimer = null;
      var touchSelecting = false;
      var touchStartX = 0;
      var touchStartY = 0;
      var touchStartCell = null;

      function clearTouchTimer() {
        if (touchTimer) {
          clearTimeout(touchTimer);
          touchTimer = null;
        }
      }

      function cancelTouchDrag() {
        clearTouchTimer();
        if (touchSelecting) {
          touchSelecting = false;
          $('.calendar-view-container').removeClass('is-touch-selecting');
          self.resetSelection();
        }
        touchStartCell = null;
      }

      document.addEventListener('touchstart', function(e) {
        if (e.touches.length !== 1) {
          cancelTouchDrag();
          return;
        }
        var cell = e.target && e.target.closest ? e.target.closest('.day-cell') : null;
        if (!cell || !cell.getAttribute('data-date')) return;

        clearTouchTimer();
        var touch = e.touches[0];
        touchStartX = touch.clientX;
        touchStartY = touch.clientY;
        touchStartCell = cell;

        touchTimer = setTimeout(function() {
          touchTimer = null;
          if (!touchStartCell) return;
          self.hideTouchDayPopover();
          touchSelecting = true;
          self.suppressNextClick = true;
          self.state.isSelecting = true;
          self.state.startDate = $(touchStartCell).data('date');
          self.state.endDate = self.state.startDate;
          self.state.selectedCells = [touchStartCell];
          $(touchStartCell).addClass('selecting');
          $('.calendar-view-container').addClass('is-touch-selecting');
          if (navigator.vibrate) {
            try { navigator.vibrate(15); } catch (_) {}
          }
        }, LONG_PRESS_MS);
      }, { passive: true });

      document.addEventListener('touchmove', function(e) {
        if (!touchStartCell && !touchSelecting) return;
        if (e.touches.length !== 1) {
          cancelTouchDrag();
          return;
        }
        var touch = e.touches[0];

        if (!touchSelecting) {
          var dx = touch.clientX - touchStartX;
          var dy = touch.clientY - touchStartY;
          if (Math.hypot(dx, dy) > MOVE_CANCEL_PX) {
            clearTouchTimer();
            touchStartCell = null;
          }
          return;
        }

        // Active touch drag selection: lock page scroll and track cell under finger
        if (e.cancelable) e.preventDefault();
        var el = document.elementFromPoint(touch.clientX, touch.clientY);
        var cell = el && el.closest ? el.closest('.day-cell') : null;
        if (!cell) return;
        var currentDate = $(cell).data('date');
        if (currentDate && currentDate !== self.state.endDate) {
          self.updateSelection(self.state.startDate, currentDate);
        }
      }, { passive: false });

      document.addEventListener('touchend', function() {
        clearTouchTimer();
        if (!touchSelecting) {
          touchStartCell = null;
          return;
        }
        touchSelecting = false;
        $('.calendar-view-container').removeClass('is-touch-selecting');

        if (self.state.isSelecting && self.state.startDate) {
          var heldVisitCell = self.state.selectedCells.length === 1 && touchStartCell && $(touchStartCell).hasClass('has-travel')
            ? touchStartCell
            : null;
          var dates = self.getSelectedDateRange();
          $('#visitModal').data('focus-return', touchStartCell || self.state.selectedCells[0]);
          self.suppressNextClick = true;
          setTimeout(function() { self.suppressNextClick = false; }, 400);
          if (heldVisitCell) {
            self.openDayModal(heldVisitCell);
          } else {
            self.openAddModal(dates.start, dates.end);
          }
        }

        touchStartCell = null;
        self.resetSelection();
      }, { passive: true });

      document.addEventListener('touchcancel', cancelTouchDrag, { passive: true });

      $(document).on('contextmenu', '.day-cell', function(e) {
        if (touchSelecting || touchTimer) {
          e.preventDefault();
        }
      });
    },
    
    // Update visual selection during drag
    updateSelection: function(startDate, currentDate) {
      var self = this;
      var start = new Date(startDate);
      var current = new Date(currentDate);
      var isReverse = current < start;
      
      // Clear previous selection
      $('.day-cell').removeClass('selecting');
      self.state.selectedCells = [];
      
      // Select all cells in range
      $('.day-cell').each(function() {
        var cellDate = new Date($(this).data('date'));
        var inRange = isReverse 
          ? (cellDate >= current && cellDate <= start)
          : (cellDate >= start && cellDate <= current);
        
        if (inRange) {
          $(this).addClass('selecting');
          self.state.selectedCells.push(this);
        }
      });
      
      self.state.endDate = currentDate;
    },
    
    // Get selected date range
    getSelectedDateRange: function() {
      var start = new Date(this.state.startDate);
      var end = new Date(this.state.endDate || this.state.startDate);
      
      return {
        start: start <= end ? this.state.startDate : this.state.endDate,
        end: start <= end ? this.state.endDate : this.state.startDate
      };
    },
    
    // Reset selection state
    resetSelection: function() {
      this.state.isSelecting = false;
      this.state.startDate = null;
      this.state.endDate = null;
      this.state.selectedCells = [];
      $('.day-cell').removeClass('selecting');
    },
    
    showDayInfo: function(date, activateDay) {
      this.selectedDate = date;
      var cell = /^\d{4}-\d{2}-\d{2}$/.test(date || '') && document.querySelector('.day-cell[data-date="' + date + '"]');
      var summary = document.getElementById('calendar-day-info');
      summary.hidden = !cell || !!document.querySelector('#calendar-visit-form form[data-visit-form], #calendar-visit-form form[data-inline-visa-form]');
      summary.querySelector('[data-day-add-visa]').hidden = !cell || !cell.hasAttribute('data-visa-missing');
      if (!cell) return;
      if (activateDay !== false) window.CalendarPresentation.setActiveDay(cell);
      var parts = date.split('-').map(Number);
      document.getElementById('calendar-day-info-date').textContent = new Intl.DateTimeFormat(
        document.documentElement.lang, { dateStyle: 'long' }
      ).format(new Date(parts[0], parts[1] - 1, parts[2]));
      document.getElementById('calendar-day-info-content').replaceChildren(window.DOMPurify.sanitize(
        cell.getAttribute('data-bs-title'), {
          ALLOWED_TAGS: ['strong', 'span', 'br'], ALLOWED_ATTR: ['class'], RETURN_DOM_FRAGMENT: true
        }
      ));
    },

    showLoading: function() {
      $('#calendar-visit-form').text($('#calendar-content').data('loading'));
      $('#saveVisitButton').prop('disabled', true);
      $('#deleteVisitButton').hide();
    },

    // Check if date has visits (AJAX call)
    checkVisitsForDate: function(date, callback) {
      var locale = $('html').attr('lang') || 'en';
      $.ajax({
        url: '/' + locale + '/visits/for_date.json',
        method: 'GET',
        data: { date: date },
        dataType: 'json',
        success: function(visits) {
          callback(visits);
        },
        error: function() { callback(null, true); }
      });
    },
    
    // Open ADD modal
    openAddModal: function(entryDate, exitDate) {
      var self = this;
      self.currentVisitId = null; // Clear current visit ID
      self.showDayInfo(entryDate);
      if ($('#visitModal').is('[data-nationality-required]')) {
        self.dialogVersion += 1;
        var $preferenceForm = $('#visitModal .calculator-nationality-form');
        $preferenceForm.find('input[name="entry_date"], input[name="exit_date"], input[data-viewer-continuation="true"]').remove();
        var viewerParams = new URLSearchParams(window.location.search);
        ['year', 'month', 'day'].forEach(function(name) {
          var value = viewerParams.get(name);
          if (!value) return;

          var $input = $preferenceForm.find('input[name="' + name + '"]');
          if ($input.length) {
            $input.val(value);
          } else {
            var input = document.createElement('input');
            input.type = 'hidden';
            input.name = name;
            input.value = value;
            input.dataset.viewerContinuation = 'true';
            $preferenceForm.get(0).appendChild(input);
          }
        });
        if (entryDate) {
          $preferenceForm.append($('<input>', { type: 'hidden', name: 'entry_date', value: entryDate }));
        }
        if (exitDate) {
          $preferenceForm.append($('<input>', { type: 'hidden', name: 'exit_date', value: exitDate }));
        }
        $('#deleteVisitButton').hide();
        $('#visitModal').modal('show');
        return;
      }
      var locale = $('html').attr('lang') || 'en';
      var params = {};
      if (entryDate) params.entry_date = entryDate;
      if (exitDate) params.exit_date = exitDate;
      self.loadVisitForm('/' + locale + '/visits/new.json', params, false);
    },
    
    // Open EDIT modal
    openEditModal: function(visitId) {
      var self = this;
      self.currentVisitId = visitId; // Store current visit ID
      var locale = $('html').attr('lang') || 'en';
      self.loadVisitForm('/' + locale + '/visits/' + visitId + '/edit.json', {}, true);
    },

    loadVisitForm: function(url, data, showDelete) {
      var self = this;
      var version = ++self.dialogVersion;
      self.cancelFormRequest();
      $('#saveVisitButton').show();
      self.showLoading();
      $('#visitModal').modal('show');
      self.formRequest = ModalInteractions.loadForm({
        url: url,
        data: data,
        isCurrent: function() { return self.isDialogCurrent(version); },
        onSuccess: window.CalendarRefresh.showForm,
        onError: function() { self.showLoadError(function() { self.loadVisitForm(url, data, showDelete); }); },
        deleteButtonSelector: '#deleteVisitButton',
        showDeleteButton: showDelete
      });
    },

    cancelFormRequest: function() {
      if (this.formRequest) this.formRequest.abort();
      this.formRequest = null;
    },

    showLoadError: function(retry) {
      var messages = document.getElementById('calendar-content').dataset;
      var container = document.getElementById('calendar-visit-form');
      var error = document.createElement('p');
      error.setAttribute('role', 'alert');
      error.textContent = messages.formError;
      var button = document.createElement('button');
      button.type = 'button';
      button.className = 'btn btn-outline-primary';
      button.textContent = messages.retry;
      button.addEventListener('click', retry, { once: true });
      container.replaceChildren(error, button);
      $('#saveVisitButton').prop('disabled', true);
      $('#deleteVisitButton').hide();
    },

    isDialogCurrent: function(version) {
      var modal = bootstrap.Modal.getInstance(document.getElementById('visitModal'));
      return this.dialogVersion === version && modal && modal._isShown;
    },
    
    // Border days can belong to more than one visit. Keep the choice in the dialog.
    showVisitChoices: function(visits) {
      var $list = $('<div>', { class: 'list-group' });
      visits.forEach(function(visit) {
        $('<button>', { type: 'button', class: 'list-group-item list-group-item-action' })
          .text(visit.country_name + ' · ' + visit.date_range_label)
          .on('click', function() { CalendarInteractions.openEditModal(visit.id); })
          .appendTo($list);
      });
      $('#calendar-visit-form').empty().append($list);
      this.showDayInfo(this.selectedDate, false);
      $('#deleteVisitButton, #saveVisitButton').hide();
      $('#visitModal').modal('show');
    }
  };
  
  window.CalendarInteractions = CalendarInteractions;

  // Initialize when document is ready
  $(document).ready(function() {
    CalendarInteractions.init();
  });
})();
