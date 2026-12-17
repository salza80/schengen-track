(function(page) {
  'use strict';

  function sanitizedMenu(html, headerUrl) {
    if (!window.DOMPurify || !window.DOMPurify.isSupported) return null;

    var fragment = window.DOMPurify.sanitize(html, {
      ALLOWED_TAGS: ['li', 'a', 'span', 'small', 'div', 'i', 'form', 'input', 'button', 'label', 'select', 'option'],
      ALLOWED_ATTR: ['id', 'class', 'dir', 'href', 'action', 'method', 'type', 'name', 'value', 'for', 'selected',
        'aria-label', 'aria-labelledby', 'aria-haspopup', 'aria-expanded', 'aria-hidden',
        'data-bs-toggle', 'data-turbo', 'data-passport-picker', 'data-auto-submit'],
      ALLOW_DATA_ATTR: false,
      ALLOW_ARIA_ATTR: false,
      RETURN_DOM_FRAGMENT: true
    });

    // Keep only the routes and identifiers used by this menu. Process the
    // sanitized nodes directly so the fragment is never reparsed as HTML.
    var prefix = new URL(headerUrl, window.location.href).pathname.replace(/\/session_header$/, '');
    fragment.querySelectorAll('a').forEach(function (link) {
      var href = link.getAttribute('href');
      if (href === '#' && link.id === 'personDropdown') return;
      if (!page.navigation.allowedRoute(href, prefix, /^\/(?:people(?:\/(?:new|\d+\/edit))?|my_details|users\/(?:sign_in|sign_up))$/)) {
        link.removeAttribute('href');
      }
    });
    fragment.querySelectorAll('form').forEach(function (form) {
      if (form.getAttribute('method') !== 'post' ||
          !page.navigation.allowedRoute(form.getAttribute('action'), prefix, /^\/(?:people\/\d+\/(?:set_current|update_passport)|users\/sign_out)$/)) {
        form.remove();
      }
    });
    fragment.querySelectorAll('[id]').forEach(function (element) {
      if (element.id !== 'personDropdown' && element.id !== 'logout-form' &&
          element.id !== 'header_passport_code' && element.id !== 'mobile_header_passport_code') {
        element.removeAttribute('id');
      }
    });
    fragment.querySelectorAll('[name], input, select').forEach(function (element) {
      if (element.tagName === 'SELECT' && element.name === 'passport_code') return;
      if (element.tagName !== 'INPUT' || element.getAttribute('type') !== 'hidden' ||
          (element.name !== 'authenticity_token' && element.name !== '_method')) element.remove();
    });
    return fragment;
  }

  var HEADER_CACHE_PREFIX = 'schengen_header_menu_';

  function headerCacheKey() {
    var locale = (document.documentElement && document.documentElement.lang) || 'en';
    // Read only the current markup, but clear all versions on account changes.
    return HEADER_CACHE_PREFIX + 'v2:' + locale;
  }

  function readCachedHeader() {
    try {
      return window.sessionStorage.getItem(headerCacheKey());
    } catch (_) {
      return null;
    }
  }

  function writeCachedHeader(html) {
    try {
      if (typeof html === 'string' && html) {
        window.sessionStorage.setItem(headerCacheKey(), html);
      }
    } catch (_) {}
  }

  function clearCachedHeaders() {
    try {
      for (var i = window.sessionStorage.length - 1; i >= 0; i--) {
        var key = window.sessionStorage.key(i);
        if (key && key.indexOf(HEADER_CACHE_PREFIX) === 0) {
          window.sessionStorage.removeItem(key);
        }
      }
    } catch (_) {}
  }

  function primePrivateHeaderCache() {
    if (!page.hasSessionHint()) {
      clearCachedHeaders();
      return;
    }
    var personToggle = document.getElementById('personDropdown');
    var menuList = personToggle && personToggle.closest ? personToggle.closest('ul.navbar-nav') : null;
    if (menuList && menuList.id !== 'public-user-menu') {
      writeCachedHeader(menuList.innerHTML);
    }
  }

  function setHydrating(container, active) {
    if (!container || !container.classList) return;
    if (active) container.classList.add('header-hydrating');
    else container.classList.remove('header-hydrating');
  }

  function isHeaderMutatingForm(form) {
    if (!form) return false;
    if (form.id === 'logout-form') return true;
    var action = typeof form.getAttribute === 'function' ? form.getAttribute('action') : '';
    if (!action) return false;
    try {
      var pathname = new URL(action, window.location.href).pathname;
      return /(?:^|\/)users(?:$|\/(?:sign_in|sign_out|auth\/))/.test(pathname) ||
        /\/people\/\d+\/(?:set_current|update_passport)$/.test(pathname);
    } catch (_) {
      return false;
    }
  }

  document.addEventListener('submit', function(event) {
    if (isHeaderMutatingForm(event.target)) clearCachedHeaders();
  });

  // Preserve the original localized login links across refreshes and history restores.
  var anonymousMenu;

  function prepare(container) {
    if (!anonymousMenu) anonymousMenu = Array.from(container.childNodes);
    var html = readCachedHeader();
    var menu = html && sanitizedMenu(html, container.dataset.sessionHeaderUrl);
    if (menu) container.replaceChildren(menu);
    else {
      container.replaceChildren(...anonymousMenu);
      setHydrating(container, true);
    }
    return menu ? html : null;
  }

  function showAnonymous(container) {
    clearCachedHeaders();
    if (!anonymousMenu) anonymousMenu = Array.from(container.childNodes);
    else container.replaceChildren(...anonymousMenu);
    setHydrating(container, false);
  }

  function showValidated(container, html, cachedHtml) {
    writeCachedHeader(html);
    var dropdownOpen = container.querySelector('#personDropdown[aria-expanded="true"]');
    if (!dropdownOpen && html !== cachedHtml) {
      var menu = sanitizedMenu(html, container.dataset.sessionHeaderUrl);
      if (menu) container.replaceChildren(menu);
    }
    setHydrating(container, false);
  }

  page.userMenu = { primePrivateHeaderCache, prepare, showAnonymous, showValidated };
})(window.PublicPage);
