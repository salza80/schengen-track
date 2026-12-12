// Interactive spinnable 360° globe for hero banners (CSP-safe, pointer & touch friendly).
// Drag horizontally to spin with smooth momentum; click/tap without dragging to pause/resume.
(function(window, document) {
  'use strict';

  var TILE_WIDTH = 230;
  var AUTO_SPEED = 0.18; // px per frame (~11 px/sec gentle rotation)

  function wrapOffset(value) {
    var wrapped = value % TILE_WIDTH;
    if (wrapped > TILE_WIDTH / 2) wrapped -= TILE_WIDTH;
    if (wrapped < -TILE_WIDTH / 2) wrapped += TILE_WIDTH;
    return wrapped;
  }

  function initGlobe(svg) {
    if (svg.dataset.globeBound === 'true') return;
    var surface = svg.querySelector('.globe-surface');
    if (!surface) return;
    svg.dataset.globeBound = 'true';
    svg.classList.add('is-interactive');

    var reducedMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    var offset = 0;
    var velocity = 0;
    var paused = reducedMotion;
    var dragging = false;
    var moved = false;
    var lastX = 0;
    var activePointerId = null;

    function render() {
      surface.setAttribute('transform', 'translate(' + offset.toFixed(2) + ' 0)');
    }

    function tick() {
      if (!dragging) {
        if (Math.abs(velocity) > 0.02) {
          offset = wrapOffset(offset + velocity);
          velocity *= 0.94;
          render();
        } else {
          velocity = 0;
          if (!paused) {
            offset = wrapOffset(offset + AUTO_SPEED);
            render();
          }
        }
      }
      window.requestAnimationFrame(tick);
    }

    svg.addEventListener('pointerdown', function(event) {
      if (event.button && event.button !== 0) return;
      dragging = true;
      moved = false;
      velocity = 0;
      lastX = event.clientX;
      activePointerId = event.pointerId;
      svg.classList.add('is-dragging');
      if (svg.setPointerCapture) {
        try { svg.setPointerCapture(event.pointerId); } catch (_e) { /* ignore */ }
      }
    });

    svg.addEventListener('pointermove', function(event) {
      if (!dragging || event.pointerId !== activePointerId) return;
      var dx = event.clientX - lastX;
      lastX = event.clientX;
      if (Math.abs(dx) > 1.5) moved = true;
      offset = wrapOffset(offset + dx * 0.9);
      velocity = dx * 0.55;
      render();
    });

    function endDrag(event) {
      if (!dragging || (activePointerId !== null && event.pointerId !== activePointerId)) return;
      dragging = false;
      activePointerId = null;
      svg.classList.remove('is-dragging');
      if (!moved) {
        paused = !paused;
        velocity = 0;
        svg.classList.toggle('is-paused', paused);
      }
    }

    svg.addEventListener('pointerup', endDrag);
    svg.addEventListener('pointercancel', endDrag);

    render();
    window.requestAnimationFrame(tick);
  }

  function initAllGlobes() {
    document.querySelectorAll('svg.animated-globe').forEach(initGlobe);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initAllGlobes);
  } else {
    initAllGlobes();
  }
})(window, document);
