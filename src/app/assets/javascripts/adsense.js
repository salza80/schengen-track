(function(window, document) {
  'use strict';

  let loading = false;
  let waitingForVisible = false;

  function isSlotVisible(slot) {
    return slot.getBoundingClientRect().width > 0 && window.getComputedStyle(slot).visibility === 'visible';
  }

  function hasVisibleSlot(slots) {
    for (let i = 0; i < slots.length; i++) {
      if (isSlotVisible(slots[i])) return true;
    }
    return false;
  }

  function initializeSlots() {
    const pending = new Set(document.querySelectorAll('ins.adsense-slot'));
    let observer;

    function requestVisibleAds() {
      pending.forEach(function(slot) {
        if (!isSlotVisible(slot)) return;

        pending.delete(slot);
        if (observer) observer.unobserve(slot);
        // Only eligible slots carry Google's class, so a request cannot pick
        // an earlier hidden slot elsewhere in the document.
        slot.classList.add('adsbygoogle');
        (window.adsbygoogle = window.adsbygoogle || []).push({});
      });

      if (pending.size === 0) {
        if (observer) observer.disconnect();
        window.removeEventListener('resize', requestVisibleAds);
      }
    }

    if (typeof window.ResizeObserver !== 'undefined') {
      observer = new window.ResizeObserver(requestVisibleAds);
      pending.forEach(function(slot) { observer.observe(slot); });
    }
    // Also handles visibility changes at breakpoints and older browsers.
    window.addEventListener('resize', requestVisibleAds);
    requestVisibleAds();
  }

  function injectScript() {
    if (loading) return;
    loading = true;

    const script = document.createElement('script');
    script.src = 'https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js?client=ca-pub-8290979932488448';
    script.async = true;
    script.crossOrigin = 'anonymous';
    script.onload = initializeSlots;
    document.body.appendChild(script);
  }

  window.AdSense = {
    load: function() {
      if (loading || waitingForVisible) return;

      const slots = document.querySelectorAll('ins.adsense-slot');
      if (slots.length === 0) return;

      if (hasVisibleSlot(slots)) {
        injectScript();
        return;
      }

      // Slots exist but are hidden at the current breakpoint (e.g. mobile).
      // Wait until a resize makes a slot visible before loading AdSense/CMP.
      waitingForVisible = true;
      function onResize() {
        if (!hasVisibleSlot(document.querySelectorAll('ins.adsense-slot'))) return;
        waitingForVisible = false;
        window.removeEventListener('resize', onResize);
        injectScript();
      }
      window.addEventListener('resize', onResize);
    }
  };
})(window, document);
