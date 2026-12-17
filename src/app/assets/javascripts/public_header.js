(function () {
  function renderMessages(container, messages) {
    if (!container || !Array.isArray(messages)) return;

    var fragment = document.createDocumentFragment();
    messages.forEach(function (message) {
      if (!message || typeof message.text !== 'string' ||
          (message.type !== 'notice' && message.type !== 'alert')) return;

      var notice = document.createElement('div');
      notice.className = 'alert alert-' + (message.type === 'notice' ? 'success' : 'warning') +
        ' alert-dismissible fade show';
      notice.id = message.type === 'notice' ? 'success' : 'notice';
      notice.setAttribute('role', 'alert');
      notice.textContent = message.text;

      var close = document.createElement('button');
      close.className = 'btn-close';
      close.type = 'button';
      close.setAttribute('data-bs-dismiss', 'alert');
      close.setAttribute('aria-label', 'Close');
      notice.appendChild(close);
      fragment.appendChild(notice);
    });
    container.replaceChildren(fragment);
  }

  function menuUrlAllowed(value, prefix, paths) {
    try {
      var url = new URL(value, window.location.href);
      return url.origin === window.location.origin && !url.username && !url.password && !url.search && !url.hash &&
        url.pathname.indexOf(prefix + '/') === 0 && paths.test(url.pathname.slice(prefix.length));
    } catch (error) {
      return false;
    }
  }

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
      if (!menuUrlAllowed(href, prefix, /^\/(?:people(?:\/(?:new|\d+\/edit))?|my_details|users\/(?:sign_in|sign_up))$/)) {
        link.removeAttribute('href');
      }
    });
    fragment.querySelectorAll('form').forEach(function (form) {
      if (form.getAttribute('method') !== 'post' ||
          !menuUrlAllowed(form.getAttribute('action'), prefix, /^\/(?:people\/\d+\/(?:set_current|update_passport)|users\/sign_out)$/)) {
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
    if (!window.PublicPageHydration || !window.PublicPageHydration.hasCookie('has_calculator_session', '1')) {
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

  function updateReturningCtas(active) {
    if (typeof document.querySelectorAll !== 'function') return;
    // Only rewrite local planner paths. Keep dates, actions and anchors intact.
    var route = /^(\/(?:[a-z]{2}(?:-[A-Z]{2})?\/)?)(visits|days)(?=[?#]|$)/;
    document.querySelectorAll('a[href^="/"]:not([data-returning-cta])').forEach(function (link) {
      if (!active) {
        if (link.dataset.publicPlannerHref) {
          link.setAttribute('href', link.dataset.publicPlannerHref);
          delete link.dataset.publicPlannerHref;
        }
        return;
      }
      var href = link.getAttribute('href');
      if (href.startsWith('/my/') || !route.test(href)) return;
      link.dataset.publicPlannerHref = href;
      link.setAttribute('href', href.replace(route, '$1my/$2'));
    });
    document.querySelectorAll('[data-returning-cta="true"]').forEach(function (link) {
      if (active) {
        if (!link.dataset.originalLabel) link.dataset.originalLabel = link.textContent;
        if (!link.dataset.originalHref) link.dataset.originalHref = link.getAttribute('href') || '';
        if (link.dataset.returningLabel) link.textContent = link.dataset.returningLabel;
        if (link.dataset.returningHref) link.setAttribute('href', link.dataset.returningHref);
      } else if (link.dataset.originalLabel || link.dataset.originalHref) {
        if (link.dataset.originalLabel) link.textContent = link.dataset.originalLabel;
        if (link.dataset.originalHref) link.setAttribute('href', link.dataset.originalHref);
      }
    });
  }

  function finishPlannerWait() {
    if (!window.plannerFallback) return;
    window.clearTimeout(window.plannerFallback);
    window.plannerFallback = null;
    document.documentElement.classList.remove('planner-pending');
  }

  function notifySettled() {
    finishPlannerWait();
    if (window.PublicPageHydration) window.PublicPageHydration.headerSettled = true;
    if (typeof document.dispatchEvent === 'function' && typeof window.CustomEvent === 'function') {
      document.dispatchEvent(new window.CustomEvent('public-header:settled'));
    }
  }

  // Keep the original localized login links so an expired session can undo
  // a cached menu without rebuilding the header or reloading the page.
  var anonymousMenu;
  var headerVersion = 0;

  function showAnonymousMenu(container) {
    clearCachedHeaders();
    container.replaceChildren(...anonymousMenu);
    updateReturningCtas(false);
    setHydrating(container, false);
  }

  function hydratePublicHeader() {
    var container = document.getElementById('public-user-menu');
    if (!container) {
      primePrivateHeaderCache();
      return;
    }

    if (!anonymousMenu) anonymousMenu = Array.from(container.childNodes);
    var version = ++headerVersion;
    if (window.plannerTimedOut && window.PublicPageHydration.isCalculatorPage()) {
      notifySettled();
      return;
    }
    var hasSession = window.PublicPageHydration.hasCookie('has_calculator_session', '1');
    var hasFlash = window.PublicPageHydration.hasCookie('has_flash_message', '1');
    if (!hasSession) {
      showAnonymousMenu(container);
      finishPlannerWait();
      if (!hasFlash) return;
    }

    // Paint cached signed-in menu immediately (zero flash) or hide anonymous buttons until fetch settles.
    var appliedCachedHtml = null;
    if (hasSession) {
      updateReturningCtas(false);
      var cachedHtml = readCachedHeader();
      if (cachedHtml) {
        var cachedMenu = sanitizedMenu(cachedHtml, container.dataset.sessionHeaderUrl);
        if (cachedMenu) {
          container.replaceChildren(cachedMenu);
          appliedCachedHtml = cachedHtml;
        }
      }
      if (!appliedCachedHtml) {
        setHydrating(container, true);
      }
    }

    var initialSearch = window.location.search;
    var headerUrl = new URL(container.dataset.sessionHeaderUrl, window.location.href);
    var calculatorPage = window.PublicPageHydration.isCalculatorPage() &&
      window.location.pathname.match(/\/(visits|days)$/);
    if (calculatorPage) headerUrl.searchParams.set('calculator_page', calculatorPage[1]);
    fetch(headerUrl.pathname + headerUrl.search, { credentials: 'same-origin', cache: 'no-store' })
      .then(function (response) {
        if (response.status === 204) return null;
        if (!response.ok) return null;
        return response.json();
      })
      .then(function (data) {
        if (version !== headerVersion) return;
        if (!data) {
          showAnonymousMenu(container);
          notifySettled();
          return;
        }
        if (calculatorPage && window.PublicPageHydration.isCalculatorPage() && typeof data.calculator_path === 'string') {
          var prefix = headerUrl.pathname.replace(/\/session_header$/, '');
          if (menuUrlAllowed(data.calculator_path, prefix, /^\/my\/(?:visits|days)$/)) {
            var destination = new URL(data.calculator_path, window.location.href);
            var presentation = new URLSearchParams(initialSearch);
            ['year', 'month', 'day', 'entry_date', 'exit_date', 'open'].forEach(function (name) {
              if (presentation.has(name)) destination.searchParams.set(name, presentation.get(name));
            });
            destination.hash = window.location.hash;
            window.location.replace(destination.toString());
            return;
          }
        }
        renderMessages(document.getElementById('public-notices'), data.messages);
        if (typeof data.html === 'string' && data.html) {
          updateReturningCtas(true);
          writeCachedHeader(data.html);
          var dropdownOpen = typeof container.querySelector === 'function' &&
            container.querySelector('#personDropdown[aria-expanded="true"]');
          if (!dropdownOpen && data.html !== appliedCachedHtml) {
            var menu = sanitizedMenu(data.html, container.dataset.sessionHeaderUrl);
            if (menu) container.replaceChildren(menu);
          }
        } else {
          showAnonymousMenu(container);
        }
        if (data.csrf_token && window.CsrfBootstrap) {
          window.CsrfBootstrap.installToken({
            param: 'authenticity_token',
            token: data.csrf_token
          });
        }
        setHydrating(container, false);
        notifySettled();
      })
      .catch(function () {
        if (version !== headerVersion) return;
        showAnonymousMenu(container);
        notifySettled();
      });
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

  if (typeof document.addEventListener === 'function') {
    document.addEventListener('planner:timeout', function () {
      // Ignore a late redirect once the visitor can start editing the public form.
      headerVersion++;
      var container = document.getElementById('public-user-menu');
      if (container && anonymousMenu) showAnonymousMenu(container);
      notifySettled();
    });
    document.addEventListener('submit', function (event) {
      if (isHeaderMutatingForm(event.target)) clearCachedHeaders();
    });
  }
  window.addEventListener('pageshow', function(event) {
    if (!event.persisted) return;
    var container = document.getElementById('public-user-menu');
    if (!container || !anonymousMenu) return;
    // A frozen page can predate logout or a switch back to a guest account.
    container.replaceChildren(...anonymousMenu);
    hydratePublicHeader();
  });
  window.PublicHeader = { refresh: hydratePublicHeader };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', hydratePublicHeader);
  else hydratePublicHeader();
})();
