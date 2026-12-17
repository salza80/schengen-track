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

// Both install buttons share the browser's single-use prompt. Leave the
// browser's own install promotion available, too.
(function (window, document, navigator) {
  'use strict';

  const buttons = document.querySelectorAll('[data-install-app]');
  const help = document.getElementById('install-help');
  if (!help || !buttons.length) return;

  const standalone = window.matchMedia('(display-mode: standalone)');
  let pending = null;
  let installed = false;
  let prompting = false;

  function updateButtons() {
    const hide = installed || standalone.matches || navigator.standalone === true;
    buttons.forEach(function (button) {
      button.hidden = hide || (!pending && typeof help.showModal !== 'function');
      button.disabled = prompting;
    });
    if (hide && help.open) help.close();
  }

  async function install() {
    if (prompting) return;
    if (!pending) {
      help.showModal();
      return;
    }

    const event = pending;
    pending = null;
    prompting = true;
    updateButtons();
    try {
      await event.prompt();
      const choice = await event.userChoice;
      if (choice.outcome === 'accepted') installed = true;
    } catch {
      // The native browser UI may have already consumed the prompt.
      if (!installed && typeof help.showModal === 'function') help.showModal();
    } finally {
      prompting = false;
      updateButtons();
    }
  }

  window.addEventListener('beforeinstallprompt', function (event) {
    pending = event;
    updateButtons();
  });
  window.addEventListener('appinstalled', function () {
    installed = true;
    pending = null;
    updateButtons();
  });
  if (standalone.addEventListener) standalone.addEventListener('change', updateButtons);
  buttons.forEach(function (button) { button.addEventListener('click', install); });
  updateButtons();
})(window, document, window.navigator);
