//= require country_picker
//= require visit_visa_flow
// Initialize server-rendered modal forms without embedding executable code in HTML.
(function(window, document, $) {
  'use strict';

  function initializeForms() {
    document.querySelectorAll('form[data-visit-form]').forEach(function(form) {
      if (form.dataset.visitFormInitialized) return;
      form.dataset.visitFormInitialized = 'true';
      var $form = $(form);
      new App.CountryPicker(form.querySelector('[data-country-picker]'));
      var entry = form.querySelector('#visit_entry_date');
      var exit = form.querySelector('#visit_exit_date');
      var locale = document.documentElement.lang;
      var numbers = new Intl.NumberFormat(locale);
      var plurals = new Intl.PluralRules(locale);
      var units = JSON.parse(form.dataset.durationUnits);
      function updateExitMinimum() {
        var minimum = entry.value || exit.dataset.firstDate;
        // Rewriting the constraint can reset Chromium's in-progress date segments.
        if (exit.min !== minimum) exit.min = minimum;
      }

      function updateDuration() {
        var duration = form.querySelector('.visit-duration');
        var start = Date.parse(entry.value + 'T00:00:00Z');
        var finish = Date.parse(exit.value + 'T00:00:00Z');
        if (!Number.isFinite(start) || !Number.isFinite(finish) || finish < start) {
          duration.textContent = '';
          return;
        }
        var days = Math.round((finish - start) / 86400000) + 1;
        var plural = plurals.select(days);
        duration.textContent = form.dataset.durationLabel
          .replace('__DAYS__', numbers.format(days))
          .replace('__UNIT__', units[plural] || units.other);
      }
      $(entry).on('input change', updateExitMinimum);
      $(entry).add(exit).on('input change', updateDuration);
      updateExitMinimum();
      updateDuration();
      var maxStayRequest;
      var info = form.querySelector('#entry-date-info');
      var outsideNote = form.querySelector('#outside-schengen-note');
      var gibraltarGuidance = form.querySelector('[data-gibraltar-guidance]');
      var conflict = form.querySelector('[data-visit-conflict]');
      var version = 0;
      function resetPreview() {
        version += 1;
        if (maxStayRequest) maxStayRequest.abort();
        if (info) info.hidden = true;
        if (outsideNote) outsideNote.hidden = true;
        if (gibraltarGuidance) gibraltarGuidance.hidden = true;
        conflict.hidden = true;
        conflict.textContent = '';
        form.dataset.visaStartDate = '';
        form.dataset.visaEndDate = '';
      }
      function clearErrors() {
        resetPreview();
        var errors = form.querySelector('[data-visit-errors]');
        if (errors) errors.remove();
        form.querySelectorAll('.field_with_errors').forEach(function(field) {
          field.replaceWith.apply(field, Array.from(field.childNodes));
        });
      }
      $(entry).add(exit).on('input', clearErrors);
      var isPersisted = Boolean(form.dataset.visitId);
      var initialEntry = entry.value || '';
      var initialExit = exit.value || '';
      var initialCountry = $form.find('#visit_country_code').val() || '';

      function hasUnsavedChanges() {
        if (!isPersisted) return true;
        return (entry.value || '') !== initialEntry ||
          (exit.value || '') !== initialExit ||
          ($form.find('#visit_country_code').val() || '') !== initialCountry;
      }

      function updateEntryInfo(result) {
        if (gibraltarGuidance) gibraltarGuidance.hidden = !result.gibraltar_guidance;
        var countrySelected = Boolean($form.find('#visit_country_code').val());
        if (result.outside_schengen) {
          info.hidden = true;
          if (outsideNote) outsideNote.hidden = false;
          return;
        }
        if (outsideNote) outsideNote.hidden = true;

        var details = result.entry_info;
        info.querySelector('[data-entry-date-label]').textContent = details && !details.counted_from ? details.date : '';
        form.dataset.visaStartDate = (details && (details.visa_start || details.counted_from_iso)) || '';
        form.dataset.visaEndDate = (details && details.visa_end) || '';
        var heading = info.querySelector('[data-entry-heading]');
        if (heading) heading.textContent = (details && details.counted_from) || heading.dataset.entryHeading;
        var daysUsed = info.querySelector('[data-entry-days-used]');
        var visa = info.querySelector('[data-entry-visa]');
        var entries = info.querySelector('[data-entry-visa-entries]');
        daysUsed.textContent = details ? details.days_used : '';
        daysUsed.classList.toggle('text-danger-emphasis', !!(details && details.overstay));
        visa.hidden = !details || !details.visa_status;
        info.querySelector('[data-entry-visa-status]').textContent =
          details ? [details.visa_status, details.visa_gap].filter(Boolean).join(' · ') : '';
        visa.classList.toggle('text-warning-emphasis', !!(details && details.visa_missing));
        info.querySelector('[data-visit-add-visa]').hidden = Boolean(result.validation_error) || !details || !details.visa_missing;
        info.querySelector('[data-missing-help]').hidden = !details || !details.visa_missing;
        entries.hidden = !details || !details.visa_entries;
        entries.textContent = details ? details.visa_entries || '' : '';
        entries.classList.toggle('text-warning-emphasis', !!(details && details.visa_entries_exceeded));
        ['overstay', 'caution'].forEach(function(kind) {
          var warning = info.querySelector('[data-entry-' + kind + ']');
          warning.textContent = details ? details[kind] || '' : '';
          warning.hidden = !details || !details[kind];
        });
        var departure = result.departure_info;
        info.querySelector('[data-departure-date]').textContent = departure ? departure.date : '';
        info.querySelector('[data-trip-overstay]').textContent = departure && departure.trip_overstay || '';
        info.querySelector('[data-departure-info]').hidden = !departure;
        info.querySelector('[data-departure-days-used]').textContent = departure ? departure.days_used : '';
        info.querySelector('[data-departure-remaining]').textContent = departure ? departure.remaining : '';
        var departureWarning = info.querySelector('[data-departure-overstay]');
        departureWarning.textContent = departure ? departure.window_over || departure.overstay || '' : '';
        departureWarning.hidden = !departure || !departure.overstay;

        var outcome = info.querySelector('[data-visit-outcome]');
        var unsaved = info.querySelector('[data-visit-unsaved]');
        var badgesRow = info.querySelector('.visit-info-badges');
        if (outcome) {
          var overstayText = (departure && departure.overstay) || (details && details.overstay) || '';
          if (result.validation_error || !countrySelected || !exit.validity.valid) {
            outcome.hidden = true;
          } else if (overstayText) {
            outcome.textContent = overstayText;
            outcome.className = 'visit-info-outcome is-overstay';
            outcome.hidden = false;
          } else if (details && (details.visa_entries_exceeded || details.visa_missing)) {
            outcome.hidden = true;
          } else if (details || departure) {
            outcome.textContent = form.dataset.outcomeOk || '';
            outcome.className = 'visit-info-outcome is-ok';
            outcome.hidden = false;
          } else {
            outcome.hidden = true;
          }
        }
        if (unsaved) {
          unsaved.hidden = !countrySelected || !hasUnsavedChanges();
        }
        if (badgesRow) {
          badgesRow.hidden = (!outcome || outcome.hidden) && (!unsaved || unsaved.hidden);
        }

        var showAllowance = !result.validation_error && result.show && result.max_days > 0;
        info.querySelector('[data-entry-allowance]').hidden = !showAllowance;
        info.hidden = !details && !showAllowance;
      }

      function updateMaxStayInfo() {
        var countryCode = $form.find('#visit_country_code').val();
        resetPreview();
        var requestedVersion = version;
        if (!entry.value || !entry.validity.valid) return;
        var data = { date: entry.value };
        if (exit.value && exit.validity.valid) data.exit_date = exit.value;
        if (countryCode) data.country_code = countryCode;
        if (form.dataset.visitId) data.visit_id = form.dataset.visitId;
        maxStayRequest = $.ajax({
          url: '/' + document.documentElement.lang + '/visits/max_stay_info',
          data: data,
          dataType: 'json',
          success: function(result) {
            if (version !== requestedVersion) return;
            if (result.validation_error && !form.querySelector('[data-visit-errors]')) {
              conflict.hidden = false;
              conflict.textContent = result.validation_error;
            }
            if (!info) return;
            // Keep the arrival snapshot, but never offer an invalid stay as a recommendation.
            updateEntryInfo(result);
            if (result.validation_error) return;
            if (result.outside_schengen || !result.show || result.max_days <= 0) return;
            var parts = form.dataset.daysUntil.replace('__DAYS__', numbers.format(result.max_days)).split('__DATE__');
            var $message = $form.find('#max-stay-info').empty();
            $message.append(document.createTextNode(parts[0]));
            var $link = $('<a>', { href: '#', class: 'exit-date-link' }).text(result.exit_date);
            $link.css({ textDecoration: 'underline', color: 'inherit', cursor: 'pointer' });
            $link.on('click', function(event) {
              event.preventDefault();
              $form.find('#visit_exit_date').val(result.exit_date_iso).trigger('change');
            });
            $message.append($link, document.createTextNode(parts.slice(1).join('__DATE__')));
            if (result.constrained) {
              if (result.constraint_type === 'schengen') {
                $message.append(document.createTextNode(' ' + form.dataset.schengenConstraint));
              } else if (result.constraint_type === 'next_visit') {
                $message.append(document.createTextNode(' ' + form.dataset.nextVisitConstraint.replace('__DATE__', result.next_entry_date)));
              }
            }
          }
        });
      }

      $form.find('#visit_entry_date, #visit_exit_date, #visit_country_code')
        .on('change', clearErrors).on('change', updateMaxStayInfo);
      $form.on('visit:refresh-info', updateMaxStayInfo);
      updateMaxStayInfo();
    });
  }

  document.addEventListener('DOMContentLoaded', initializeForms);
  $(document).ajaxSuccess(initializeForms);
  $(document).on('modal:form-rendered', initializeForms);
})(window, document, window.jQuery);
