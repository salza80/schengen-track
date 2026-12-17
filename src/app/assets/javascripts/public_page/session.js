(function(page) {
  'use strict';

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

  var version = 0;

  function resetPage(container) {
    page.userMenu.showAnonymous(container);
    page.navigation.updatePlannerLinks(false);
  }

  // Entry point for cached pages. Cookies and cached menus are hints only.
  // Share one validated response across the menu, links, messages and planner.
  async function hydratePublicPage() {
    var container = document.getElementById('public-user-menu');
    if (!container) {
      page.userMenu.primePrivateHeaderCache();
      return;
    }

    var requestVersion = ++version;
    if (page.plannerLoading.timedOut()) {
      page.plannerLoading.settle();
      return;
    }

    var cachedHtml;
    if (page.hasSessionHint()) {
      page.navigation.updatePlannerLinks(false);
      cachedHtml = page.userMenu.prepare(container);
    } else {
      resetPage(container);
      page.plannerLoading.finishPlannerWait();
      if (!page.hasFlashHint()) return;
    }

    var initialSearch = window.location.search;
    var headerUrl = new URL(container.dataset.sessionHeaderUrl, window.location.href);
    var calculator = page.isCalculatorPage() && window.location.pathname.match(/\/(visits|days)$/);
    if (calculator) headerUrl.searchParams.set('calculator_page', calculator[1]);

    try {
      var response = await fetch(headerUrl.pathname + headerUrl.search, { credentials: 'same-origin', cache: 'no-store' });
      var data = response.ok && response.status !== 204 ? await response.json() : null;
      if (requestVersion !== version) return;
      if (calculator && data && page.navigation.continueToPlanner(data.calculator_path, headerUrl, initialSearch)) return;

      if (data) renderMessages(document.getElementById('public-notices'), data.messages);
      if (data && typeof data.html === 'string' && data.html) {
        page.navigation.updatePlannerLinks(true);
        page.userMenu.showValidated(container, data.html, cachedHtml);
      } else {
        resetPage(container);
      }
      if (data && data.csrf_token && window.CsrfBootstrap) {
        window.CsrfBootstrap.installToken({ param: 'authenticity_token', token: data.csrf_token });
      }
    } catch (error) {
      if (requestVersion !== version) return;
      resetPage(container);
    }
    page.plannerLoading.settle();
  }

  document.addEventListener('planner:timeout', function() {
    // Never redirect after the visitor has started editing the public form.
    version++;
    var container = document.getElementById('public-user-menu');
    if (container) resetPage(container);
    page.plannerLoading.settle();
  });

  window.addEventListener('pageshow', function(event) {
    if (!event.persisted) return;
    // A calendar personalised in place must revalidate even after logout.
    if (document.body.dataset.privateCalendar === 'true' || (page.isCalculatorPage() && page.hasSessionHint())) {
      window.location.reload();
      return;
    }
    if (document.getElementById('public-user-menu')) hydratePublicPage();
  });

  page.refresh = hydratePublicPage;
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', hydratePublicPage);
  else hydratePublicPage();
})(window.PublicPage);
