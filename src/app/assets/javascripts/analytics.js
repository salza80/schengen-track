// Basic Consent Mode. Google Privacy & messaging owns the consent state.
// https://developers.google.com/funding-choices/fc-api-docs
(function(window, document, $) {
  'use strict';

  const measurementId = document.querySelector('meta[name="ga-measurement-id"]')?.content;
  const disableKey = 'ga-disable-' + measurementId;
  let loaded = false;
  let ready = false;
  window.googlefc = window.googlefc || {};
  window.googlefc.callbackQueue = window.googlefc.callbackQueue || [];

  function analyticsAllowed() {
    const fc = window.googlefc;
    if (!measurementId || !ready || !fc || !fc.ConsentModePurposeStatusEnum || typeof fc.getGoogleConsentModeValues !== 'function') return false;
    let values;
    try {
      values = fc.getGoogleConsentModeValues();
    } catch {
      // A broken or blocked CMP must not interrupt a travel form submission.
      return false;
    }
    const status = values && values.analyticsStoragePurposeConsentStatus;
    const purposes = fc.ConsentModePurposeStatusEnum;
    return typeof status === 'number' &&
      (status === purposes.CONSENT_MODE_PURPOSE_STATUS_GRANTED ||
       status === purposes.CONSENT_MODE_PURPOSE_STATUS_NOT_APPLICABLE);
  }

  function updateAnalytics() {
    if (!measurementId) return;
    ready = true;
    window[disableKey] = !analyticsAllowed();
    if (window[disableKey] || loaded) return;
    loaded = true;
    window.dataLayer = window.dataLayer || [];
    window.gtag = window.gtag || function() { window.dataLayer.push(arguments); };
    window.gtag('js', new Date());
    window.gtag('config', measurementId, { allow_google_signals: false, allow_ad_personalization_signals: false });
    const script = document.createElement('script');
    script.async = true;
    script.src = 'https://www.googletagmanager.com/gtag/js?id=' + measurementId;
    document.head.appendChild(script);
  }

  // Never persist a second consent record. Only forward the current decision
  // with same-origin requests that can generate a server-side web event.
  $.ajaxPrefilter(function(options, originalOptions, xhr) {
    if (!options.crossDomain && options.type !== 'GET' && analyticsAllowed()) {
      xhr.setRequestHeader('X-Analytics-Allowed', '1');
    }
  });

  window.googlefc.callbackQueue.push({ CONSENT_MODE_DATA_READY: updateAnalytics });
  window.googlefc.callbackQueue.push({ CONSENT_API_READY: function() {
    if (typeof window.googlefc.showRevocationMessage !== 'function') return;
    document.querySelectorAll('[data-privacy-open]').forEach(function(button) {
      button.hidden = false;
      button.onclick = function() {
        ready = false;
        if (measurementId) window[disableKey] = true;
        window.googlefc.showRevocationMessage();
      };
    });
  } });
})(window, document, window.jQuery);
