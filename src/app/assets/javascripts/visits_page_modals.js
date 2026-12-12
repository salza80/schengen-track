// Visits Page Modal Interactions
// Handles add/edit for visits and visas on the visits index page

(function() {
  'use strict';
  
  var VisitsPageModals = {
    formRequest: null,
    pendingSaves: 0,
    refreshPending: false,
    
    // Initialize on page load
    init: function() {
      var self = this;
      
      // Only run on visits page
      if (!$('body').data('controller') || $('body').data('controller') !== 'visits') {
        // Fallback: check if we're on visits page by presence of modals
        if (!$('#visitModal').length || !$('#visaModal').length) {
          return;
        }
      }

      ModalInteractions.bindFocusGuard('#visitModal, #visaModal');
      $('.modal').on('hidden.bs.modal.tripsSaved', function() {
        self.refreshIfReady();
      });
      $('#visitModal').on('visit:visa-saved', function(event, refreshInfo) {
        refreshInfo();
        self.refreshWhenDialogsClose();
      });
      
      // Bind add visit button
      $('[data-action="add-visit"]').on('click', function(e) {
        e.preventDefault();
        $('#visitModal').data('focus-return', e.currentTarget);
        self.openAddVisitModal();
      });
      
      // Bind add visa button
      $('[data-action="add-visa"]').on('click', function(e) {
        e.preventDefault();
        $('#visaModal').data('focus-return', e.currentTarget);
        self.openVisaForm(null);
      });
      
      // Bind edit visit links
      $(document).on('click', '.edit-visit-link', function(e) {
        e.preventDefault();
        var visitId = $(this).data('visit-id');
        $('#visitModal').data('focus-return', e.currentTarget);
        self.openVisitForm(visitId);
      });
      
      // Bind edit visa links
      $(document).on('click', '.edit-visa-link', function(e) {
        e.preventDefault();
        var visaId = $(this).data('visa-id');
        $('#visaModal').data('focus-return', e.currentTarget);
        self.openVisaForm(visaId);
      });
      
      // Bind delete visit links
      $(document).on('click', '.delete-visit-link', function(e) {
        e.preventDefault();
        var deleteUrl = $(this).data('delete-url');
        ModalInteractions.openDeleteModal(deleteUrl, { trigger: e.currentTarget });
      });
      
      // Bind delete visa links
      $(document).on('click', '.delete-visa-link', function(e) {
        e.preventDefault();
        var deleteUrl = $(this).data('delete-url');
        ModalInteractions.openDeleteModal(deleteUrl, { trigger: e.currentTarget });
      });
      
      // Bind modal Save button (visits)
      $('#saveVisitButton').on('click', function(e) {
        e.preventDefault();
        ModalInteractions.submitForm('#visitModal form', '#saveVisitButton');
      });
      
      $('#deleteVisitButton, #deleteVisaButton').on('click', function(e) {
        e.preventDefault();
        var deleteUrl = $(this).data('delete-url');
        if (!deleteUrl) return;
        var $modal = $(this).closest('.modal');
        var focusReturn = $modal.data('focus-return');
        $modal.removeData('focus-return');
        $modal.modal('hide');
        ModalInteractions.openDeleteModal(deleteUrl, { trigger: focusReturn });
      });
      
      // Bind modal Save button (visas)
      $('#saveVisaButton').on('click', function(e) {
        e.preventDefault();
        ModalInteractions.submitForm('#visaModal form', '#saveVisaButton');
      });

      self.bindFormSave('#visitModal', 'form[data-visit-form]', '#saveVisitButton');
      self.bindFormSave('#visaModal', 'form[data-inline-visa-form]', '#saveVisaButton');
      $(document).on('ajax:beforeSend',
        '#visitModal form[data-visit-form], #visitModal form[data-inline-visa-form], #visaModal form[data-inline-visa-form]',
        function(event, xhr) {
          self.pendingSaves += 1;
          xhr.always(function() {
            self.pendingSaves -= 1;
            self.refreshIfReady();
          });
        });

      // Bind clickable visit rows (navigate to calendar)
      $(document).on('click', 'tr[data-clickable-row="true"]', function(e) {
        // Don't navigate if clicking edit/delete links or any anchor tag
        if ($(e.target).is('a') || $(e.target).closest('a').length) {
          return;
        }
        
        var year = $(this).data('entry-year');
        var month = $(this).data('entry-month');
        var day = $(this).data('entry-day');
        var locale = $('html').attr('lang') || 'en';
        
        // Navigate to calendar page with year and month
        window.location.href = '/' + locale + '/my/days?year=' + year + '&month=' + month + '&day=' + day;
      });

      // CloudFront intentionally does not forward Trips query parameters to
      // Rails. Continue the Add Travel flow from the viewer URL instead,
      // waiting for public_header.js if a private calculator redirect is pending.
      var runContinuation = function() {
        var continuation = new URLSearchParams(window.location.search);
        if (continuation.get('open') === 'trip' || continuation.get('open') === 'visa') {
          var openType = continuation.get('open');
          continuation.delete('open');
          window.history.replaceState({}, '', window.location.pathname + (continuation.toString() ? '?' + continuation.toString() : ''));
          if (openType === 'trip' && $('#visitModal').is('[data-nationality-required]')) {
            var inlineForm = document.querySelector('.planner-nationality-card form.calculator-nationality-form');
            if (inlineForm && !inlineForm.querySelector('input[name="open"]')) {
              var hiddenOpen = document.createElement('input');
              hiddenOpen.type = 'hidden';
              hiddenOpen.name = 'open';
              hiddenOpen.value = 'trip';
              inlineForm.appendChild(hiddenOpen);
            }
          }
          if (openType === 'visa') self.openVisaForm(null);
          else self.openAddVisitModal();
        }
      };

      var pendingPrivateRedirect = window.PublicPageHydration &&
        window.PublicPageHydration.isCalculatorPage() &&
        window.PublicPageHydration.hasCookie('has_calculator_session', '1');
      if (pendingPrivateRedirect) {
        document.addEventListener('public-header:settled', runContinuation, { once: true });
      } else {
        runContinuation();
      }

    },
    
    refreshWhenDialogsClose: function() {
      this.refreshPending = true;
      this.refreshIfReady();
    },

    refreshIfReady: function() {
      if (!this.refreshPending || this.formRequest || this.pendingSaves) return;
      var dialogOpen = $('.modal').toArray().some(function(element) {
        var dialog = bootstrap.Modal.getInstance(element);
        return dialog && (dialog._isShown || dialog._isTransitioning);
      });
      if (dialogOpen) return;
      this.refreshPending = false;
      window.location.reload();
    },

    bindFormSave: function(modalSelector, formSelector, buttonSelector) {
      var self = this;
      var $modal = $(modalSelector);
      var containerSelector = modalSelector + ' .modal-body';
      $(document).on('ajax:beforeSend', containerSelector + ' ' + formSelector, function(event, xhr) {
        var form = this;
        if (form.getAttribute('aria-busy') === 'true') return false;
        var saved = false;

        form.setAttribute('aria-busy', 'true');
        $(buttonSelector).prop('disabled', true);
        $(form).find('.trips-save-error').remove();

        xhr.done(function(data) {
          if (!data.saved) return;
          saved = true;
          if (form.isConnected && $modal.is(':visible')) {
            ModalInteractions.hideModal($modal);
          }
          self.refreshWhenDialogsClose();
        }).fail(function(response) {
          if (!form.isConnected || !$modal.is(':visible')) return;
          var data = response.responseJSON || {};
          if (data.redirect_to) {
            window.location.assign(data.redirect_to);
          } else if (response.status === 422 && data.html) {
            ModalInteractions.renderForm(modalSelector, containerSelector, buttonSelector, data);
            ModalInteractions.focusForm(document.querySelector(containerSelector + ' form'));
          } else {
            var error = document.createElement('div');
            error.className = 'trips-save-error alert alert-danger';
            error.setAttribute('role', 'alert');
            error.textContent = data.error && data.error.message || form.dataset.saveError;
            form.prepend(error);
            error.scrollIntoView({ block: 'nearest' });
          }
        }).always(function() {
          if (saved) return;
          form.removeAttribute('aria-busy');
          if (form.isConnected) $(buttonSelector).prop('disabled', false);
        });
      });
    },

    loadRecordForm: function(options) {
      var self = this;
      var $modal = $(options.modalSelector);
      var container = options.modalSelector + ' .modal-body';
      var previousRequest = self.formRequest;

      var request = ModalInteractions.loadForm({
        url: options.url,
        deleteButtonSelector: options.deleteButton,
        showDeleteButton: !!options.deleteUrl,
        onSuccess: function(data) {
          $(options.deleteButton).data('delete-url', options.deleteUrl);
          ModalInteractions.renderForm(options.modalSelector, container, options.saveButton, data);
          $modal.modal('show');
        },
        errorMessage: $modal.data('form-error')
      });
      self.formRequest = request;
      if (previousRequest) previousRequest.abort();
      request.always(function() {
        if (self.formRequest !== request) return;
        self.formRequest = null;
        self.refreshIfReady();
      });
    },

    openAddVisitModal: function() {
      if ($('#visitModal').is('[data-nationality-required]')) {
        $('#deleteVisitButton').hide();
        $('#visitModal').modal('show');
        if (this.formRequest) this.formRequest.abort();
        return;
      }
      this.openVisitForm(null);
    },

    openVisitForm: function(visitId) {
      var locale = document.documentElement.lang || 'en';
      var visitsPath = '/' + locale + '/visits';
      this.loadRecordForm({
        url: visitsPath + '/' + (visitId ? visitId + '/edit' : 'new') + '.json',
        modalSelector: '#visitModal',
        saveButton: '#saveVisitButton',
        deleteButton: '#deleteVisitButton',
        deleteUrl: visitId ? visitsPath + '/' + visitId : null
      });
    },

    openVisaForm: function(visaId) {
      var locale = document.documentElement.lang || 'en';
      var visasPath = '/' + locale + '/visas';
      this.loadRecordForm({
        url: visasPath + '/' + (visaId ? visaId + '/edit' : 'new') + '.json',
        modalSelector: '#visaModal',
        saveButton: '#saveVisaButton',
        deleteButton: '#deleteVisaButton',
        deleteUrl: visaId ? visasPath + '/' + visaId : null
      });
    }
  };
  
  // Initialize when document is ready
  $(document).ready(function() {
    VisitsPageModals.init();
  });
})();
