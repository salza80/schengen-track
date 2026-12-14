// The live Google loader has no immutable release/hash contract. Keep this
// dependency explicit; CSP does not provide integrity protection for its bytes.
window.loadPlannerAnalytics = function() {
  'use strict';
  window.dataLayer = window.dataLayer || [];
  window.gtag = function() { window.dataLayer.push(arguments); };
  window.gtag('js', new Date());
  window.gtag('config', 'G-E9CCZDHLJF', { allow_google_signals: false, allow_ad_personalization_signals: false });
  var script = document.createElement('script');
  script.async = true;
  script.src = 'https://www.googletagmanager.com/gtag/js?id=G-E9CCZDHLJF';
  document.head.appendChild(script);
};
