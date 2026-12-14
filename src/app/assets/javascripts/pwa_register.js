// Register lightweight PWA service worker after initial load (HTTPS only).
(function (window, navigator) {
  'use strict';

  if (!('serviceWorker' in navigator)) return;
  if (window.location.protocol !== 'https:') return;

  window.addEventListener('load', function () {
    navigator.serviceWorker.register('/sw.js', { scope: '/' }).catch(function () {
      // Ignore registration failures in private browsing or restricted contexts.
    });
  });
})(window, navigator);
