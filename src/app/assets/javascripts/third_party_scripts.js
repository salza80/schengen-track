// Public HTML is shared. Resolve optional services in the browser only.
(function(window, document) {
  'use strict';

  function preference() {
    var cookie = document.cookie.split('; ').find(function(item) { return item.startsWith('planner_services='); });
    var value = cookie && cookie.split('=')[1];
    return ['none', 'ads', 'analytics', 'both'].includes(value) ? value : null;
  }

  function initialize() {
    var panel = document.getElementById('privacy-choices');
    if (!panel) return;
    var current = preference();
    var ads = panel.querySelector('#allow-ads');
    var analytics = panel.querySelector('#allow-analytics');
    var options = panel.querySelector('#privacy-options');
    var manage = panel.querySelector('[data-privacy-manage]');
    var partners = panel.querySelector('[data-privacy-partners]');
    var adsEnabled = current === 'ads' || current === 'both';
    var analyticsEnabled = current === 'analytics' || current === 'both';
    var slots = document.querySelector('ins.adsense-slot');
    panel.hidden = !slots || Boolean(current);
    function expand(open) {
      options.hidden = !open;
      manage.setAttribute('aria-expanded', String(open));
      ads.checked = adsEnabled;
      analytics.checked = analyticsEnabled;
    }
    function save(choice) {
      document.cookie = 'planner_services=' + choice + '; Path=/; Max-Age=15552000; SameSite=Lax' +
        (window.location.protocol === 'https:' ? '; Secure' : '');
      if (preference() !== choice) {
        panel.querySelector('[data-privacy-status]').textContent = panel.dataset.storageError;
        return;
      }
      panel.hidden = true;
      if (choice !== current && (adsEnabled || analyticsEnabled || choice !== 'none')) window.location.reload();
    }
    document.querySelectorAll('[data-privacy-open]').forEach(function(button) {
      button.hidden = false;
      button.addEventListener('click', function() {
        panel.hidden = false;
        expand(true);
        panel.focus();
      });
    });
    manage.addEventListener('click', function() { expand(options.hidden); });
    panel.querySelector('[data-privacy-reject]').addEventListener('click', function() { save('none'); });
    panel.querySelector('[data-privacy-save]').addEventListener('click', function() {
      save(ads.checked ? (analytics.checked ? 'both' : 'ads') : (analytics.checked ? 'analytics' : 'none'));
    });
    if (analyticsEnabled) window.loadPlannerAnalytics();
    if (adsEnabled && slots) {
      window.googlefc = window.googlefc || {};
      window.googlefc.callbackQueue = window.googlefc.callbackQueue || [];
      window.googlefc.callbackQueue.push({ CONSENT_API_READY: function() {
        if (typeof window.googlefc.showRevocationMessage === 'function') partners.hidden = false;
      } });
      partners.addEventListener('click', function() { window.googlefc.showRevocationMessage(); });
      window.AdSense.load();
    }
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', initialize);
  else initialize();
})(window, document);
