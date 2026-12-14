// Register lightweight PWA service worker after initial load.
(function (window, navigator) {
  'use strict';

  if (!('serviceWorker' in navigator)) return;

  window.addEventListener('load', function () {
    navigator.serviceWorker.register('/sw.js', { scope: '/' }).catch(function () {
      // Ignore registration failures in private browsing or restricted contexts.
    });
  });
})(window, navigator);
