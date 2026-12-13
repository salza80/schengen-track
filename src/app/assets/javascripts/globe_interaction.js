// Interactive 3D orthographic world globe for hero banners & status cards (CSP-safe).
// Spins naturally around Earth's polar axis; drag in any direction (up, down, left, right)
// with momentum, or click/tap without dragging to pause/resume.
(function(window, document) {
  'use strict';

  var SVG_NS = 'http://www.w3.org/2000/svg';
  var CX = 158;
  var CY = 145;
  var R = 115;
  var DEG = Math.PI / 180;
  var AUTO_LON_SPEED = 0.16; // degrees per frame (~9.6 deg/sec, west-to-east Earth rotation)
  var MAX_LAT = 80;

  // Compact, accurate world continent & major island polygons in [lon, lat] degrees.
  var WORLD_POLYGONS = [
    // North America
    [
      [-168, 66], [-164, 70], [-156, 71], [-141, 70], [-128, 70], [-115, 68],
      [-95, 69], [-83, 66], [-94, 60], [-88, 56], [-79, 52], [-77, 62],
      [-64, 60], [-56, 52], [-60, 46], [-67, 45], [-70, 42], [-75, 38],
      [-76, 35], [-81, 31], [-80, 25], [-82, 25], [-84, 30], [-90, 29],
      [-97, 26], [-97, 21], [-90, 21], [-87, 21], [-88, 16], [-83, 15],
      [-83, 10], [-78, 8], [-80, 7], [-85, 10], [-92, 15], [-105, 19],
      [-110, 24], [-114, 31], [-110, 23], [-112, 26], [-117, 32], [-122, 37],
      [-124, 42], [-124, 48], [-130, 54], [-138, 59], [-150, 60], [-161, 55],
      [-165, 60], [-162, 64]
    ],
    // Greenland
    [
      [-44, 60], [-52, 64], [-55, 70], [-68, 76], [-60, 82], [-35, 83],
      [-18, 81], [-20, 74], [-25, 69], [-38, 65]
    ],
    // Baffin / Arctic Canada
    [
      [-84, 72], [-72, 73], [-63, 66], [-68, 62], [-78, 65]
    ],
    // Cuba & Caribbean
    [
      [-85, 22], [-79, 23], [-74, 20], [-77, 20], [-82, 21]
    ],
    // South America
    [
      [-78, 9], [-72, 12], [-62, 10], [-51, 2], [-49, 0], [-41, -3],
      [-35, -6], [-35, -10], [-39, -15], [-41, -23], [-48, -26], [-53, -34],
      [-58, -38], [-64, -41], [-66, -47], [-68, -55], [-73, -54], [-75, -46],
      [-72, -37], [-71, -29], [-70, -18], [-77, -12], [-81, -5], [-80, 1],
      [-78, 5]
    ],
    // Eurasia (Europe + Asia)
    [
      [-9, 37], [-9, 43], [-2, 43], [-5, 48], [2, 51], [8, 54], [10, 57],
      [12, 55], [19, 55], [22, 57], [28, 60], [21, 61], [21, 65], [16, 61],
      [11, 58], [5, 59], [5, 62], [13, 67], [20, 70], [31, 70], [41, 67],
      [44, 66], [58, 69], [68, 72], [85, 73], [104, 77], [125, 73], [148, 72],
      [172, 69], [178, 66], [170, 60], [162, 58], [156, 51], [161, 56],
      [152, 60], [141, 55], [141, 48], [135, 44], [130, 42], [129, 35],
      [126, 35], [126, 39], [122, 40], [118, 39], [122, 37], [120, 34],
      [122, 31], [120, 26], [114, 22], [108, 21], [109, 12], [104, 10],
      [101, 13], [104, 2], [100, 5], [98, 16], [92, 22], [88, 22],
      [80, 15], [77, 8], [72, 20], [68, 23], [61, 25], [56, 27],
      [48, 30], [56, 25], [59, 22], [53, 16], [44, 13], [39, 21],
      [35, 29], [36, 36], [27, 37], [26, 40], [23, 37], [20, 40],
      [14, 45], [18, 40], [15, 38], [12, 42], [8, 44], [3, 42],
      [0, 38], [-5, 36]
    ],
    // Great Britain
    [
      [-5, 50], [-3, 53], [-5, 56], [-4, 58], [-2, 58], [0, 54], [2, 52], [-1, 50]
    ],
    // Ireland
    [
      [-10, 52], [-10, 54], [-6, 55], [-6, 52]
    ],
    // Iceland
    [
      [-24, 65], [-21, 66], [-14, 66], [-14, 64], [-22, 64]
    ],
    // Africa
    [
      [-17, 15], [-16, 21], [-10, 30], [-6, 36], [3, 37], [11, 37],
      [11, 33], [20, 32], [25, 32], [32, 31], [35, 27], [38, 20],
      [43, 12], [51, 12], [49, 6], [41, -1], [40, -10], [40, -15],
      [35, -20], [33, -26], [28, -33], [20, -35], [18, -33], [14, -22],
      [12, -16], [13, -8], [9, -1], [9, 4], [2, 6], [-8, 5], [-14, 10]
    ],
    // Madagascar
    [
      [44, -25], [44, -18], [49, -12], [50, -16], [47, -25]
    ],
    // Japan
    [
      [130, 32], [132, 34], [136, 35], [140, 36], [141, 41], [145, 44],
      [142, 45], [140, 41], [138, 37], [133, 35], [130, 33]
    ],
    // Taiwan & Philippines
    [
      [120, 14], [122, 18], [126, 12], [126, 7], [122, 7], [121, 11]
    ],
    // Sumatra
    [
      [95, 5], [100, 3], [105, -5], [103, -6], [98, 0]
    ],
    // Borneo
    [
      [109, 1], [115, 5], [119, 5], [118, -3], [112, -3]
    ],
    // Java
    [
      [106, -6], [114, -8], [114, -9], [106, -7]
    ],
    // New Guinea
    [
      [131, -2], [137, -2], [145, -5], [150, -10], [143, -9], [136, -5]
    ],
    // Australia
    [
      [114, -22], [122, -18], [131, -12], [136, -12], [136, -15], [141, -16],
      [143, -11], [146, -18], [153, -26], [150, -37], [141, -38], [136, -35],
      [131, -32], [122, -34], [115, -34], [113, -26]
    ],
    // New Zealand
    [
      [167, -46], [172, -41], [175, -37], [178, -38], [175, -42], [170, -46]
    ],
    // Antarctica
    [
      [-180, -78], [-150, -76], [-120, -74], [-90, -73], [-64, -64], [-56, -63],
      [-59, -71], [-40, -77], [-15, -72], [15, -70], [45, -68], [75, -69],
      [110, -66], [145, -67], [170, -72], [175, -78]
    ]
  ];

  // Subdivide long polygon edges so coastlines curve smoothly over the sphere.
  function subdividePolygon(ring, maxStepDeg) {
    var out = [];
    for (var i = 0; i < ring.length; i++) {
      var a = ring[i];
      var b = ring[(i + 1) % ring.length];
      var dLon = b[0] - a[0];
      if (dLon > 180) dLon -= 360;
      if (dLon < -180) dLon += 360;
      var dLat = b[1] - a[1];
      var dist = Math.hypot(dLon, dLat);
      var steps = Math.max(1, Math.ceil(dist / maxStepDeg));
      for (var s = 0; s < steps; s++) {
        var t = s / steps;
        out.push([a[0] + dLon * t, a[1] + dLat * t]);
      }
    }
    return out;
  }

  var SUBDIVIDED_POLYGONS = WORLD_POLYGONS.map(function(ring) {
    return subdividePolygon(ring, 5);
  });

  function wrapLon(lon) {
    var w = ((lon + 180) % 360 + 360) % 360 - 180;
    return w;
  }

  function clampLat(lat) {
    if (lat > MAX_LAT) return MAX_LAT;
    if (lat < -MAX_LAT) return -MAX_LAT;
    return lat;
  }

  // Project (lon, lat) in degrees onto unit sphere in view coordinates.
  // z >= 0 is the visible front hemisphere.
  function projectPoint(lon, lat, centerLon, sinCLat, cosCLat) {
    var dLon = (lon - centerLon) * DEG;
    var latR = lat * DEG;
    var sinLat = Math.sin(latR);
    var cosLat = Math.cos(latR);
    var cosDLon = Math.cos(dLon);
    var x = cosLat * Math.sin(dLon);
    var y = -(cosCLat * sinLat - sinCLat * cosLat * cosDLon);
    var z = sinCLat * sinLat + cosCLat * cosLat * cosDLon;
    return { x: x, y: y, z: z };
  }

  function limbPoint(p) {
    var len = Math.hypot(p.x, p.y);
    if (len < 1e-6) return { x: 1, y: 0 };
    return { x: p.x / len, y: p.y / len };
  }

  function appendLimbArc(pts, fromPt, toPt) {
    var a1 = Math.atan2(fromPt.y, fromPt.x);
    var a2 = Math.atan2(toPt.y, toPt.x);
    var diff = a2 - a1;
    if (diff > Math.PI) diff -= 2 * Math.PI;
    if (diff < -Math.PI) diff += 2 * Math.PI;
    var steps = Math.max(1, Math.ceil(Math.abs(diff) / 0.14));
    for (var s = 1; s <= steps; s++) {
      var a = a1 + (diff * s) / steps;
      pts.push([CX + Math.cos(a) * R, CY + Math.sin(a) * R]);
    }
  }

  // Project a closed polygon onto the front hemisphere with smooth limb clipping.
  function projectPolygonPath(ring, centerLon, sinCLat, cosCLat) {
    var proj = new Array(ring.length);
    var anyVisible = false;
    var allVisible = true;
    for (var i = 0; i < ring.length; i++) {
      var p = projectPoint(ring[i][0], ring[i][1], centerLon, sinCLat, cosCLat);
      proj[i] = p;
      if (p.z >= 0) {
        anyVisible = true;
      } else {
        allVisible = false;
      }
    }
    if (!anyVisible) return '';

    var pts = [];
    if (allVisible) {
      for (var j = 0; j < proj.length; j++) {
        pts.push([CX + proj[j].x * R, CY + proj[j].y * R]);
      }
    } else {
      for (var k = 0; k < proj.length; k++) {
        var a = proj[k];
        var b = proj[(k + 1) % proj.length];
        if (a.z >= 0 && b.z >= 0) {
          pts.push([CX + b.x * R, CY + b.y * R]);
        } else if (a.z >= 0 && b.z < 0) {
          var t1 = a.z / (a.z - b.z);
          var h1 = limbPoint({ x: a.x + (b.x - a.x) * t1, y: a.y + (b.y - a.y) * t1 });
          var bLimb = limbPoint(b);
          pts.push([CX + h1.x * R, CY + h1.y * R]);
          appendLimbArc(pts, h1, bLimb);
        } else if (a.z < 0 && b.z < 0) {
          appendLimbArc(pts, limbPoint(a), limbPoint(b));
        } else {
          var t2 = a.z / (a.z - b.z);
          var h2 = limbPoint({ x: a.x + (b.x - a.x) * t2, y: a.y + (b.y - a.y) * t2 });
          appendLimbArc(pts, limbPoint(a), h2);
          pts.push([CX + b.x * R, CY + b.y * R]);
        }
      }
    }

    if (pts.length < 3) return '';
    var d = 'M' + pts[0][0].toFixed(1) + ' ' + pts[0][1].toFixed(1);
    for (var m = 1; m < pts.length; m++) {
      d += 'L' + pts[m][0].toFixed(1) + ' ' + pts[m][1].toFixed(1);
    }
    return d + 'Z';
  }

  // Project an open polyline (graticule line or flight arc), splitting on hidden segments.
  function projectCurvePath(coords, centerLon, sinCLat, cosCLat, lift) {
    var d = '';
    var drawing = false;
    var n = coords.length;
    for (var i = 0; i < n; i++) {
      var p = projectPoint(coords[i][0], coords[i][1], centerLon, sinCLat, cosCLat);
      var scale = lift ? 1 + lift * Math.sin((Math.PI * i) / (n - 1)) : 1;
      if (p.z >= 0) {
        var sx = CX + p.x * R * scale;
        var sy = CY + p.y * R * scale;
        d += (drawing ? 'L' : 'M') + sx.toFixed(1) + ' ' + sy.toFixed(1);
        drawing = true;
      } else {
        drawing = false;
      }
    }
    return d;
  }

  // Precompute graticule curves (parallels & meridians).
  var GRATICULE_LINES = (function() {
    var lines = [];
    var lats = [-60, -30, 0, 30, 60];
    for (var i = 0; i < lats.length; i++) {
      var parallel = [];
      for (var lon = -180; lon <= 180; lon += 6) {
        parallel.push([lon, lats[i]]);
      }
      lines.push(parallel);
    }
    for (var mLon = -180; mLon < 180; mLon += 30) {
      var meridian = [];
      for (var lat = -84; lat <= 84; lat += 6) {
        meridian.push([mLon, lat]);
      }
      lines.push(meridian);
    }
    return lines;
  })();

  // Precompute spherical great-circle interpolation between two [lon, lat] cities.
  function greatCirclePoints(start, end, steps) {
    var lon1 = start[0] * DEG, lat1 = start[1] * DEG;
    var lon2 = end[0] * DEG, lat2 = end[1] * DEG;
    var x1 = Math.cos(lat1) * Math.cos(lon1), y1 = Math.cos(lat1) * Math.sin(lon1), z1 = Math.sin(lat1);
    var x2 = Math.cos(lat2) * Math.cos(lon2), y2 = Math.cos(lat2) * Math.sin(lon2), z2 = Math.sin(lat2);
    var dot = Math.max(-1, Math.min(1, x1 * x2 + y1 * y2 + z1 * z2));
    var omega = Math.acos(dot);
    var sinO = Math.sin(omega);
    var pts = [];
    for (var i = 0; i <= steps; i++) {
      var t = i / steps;
      var a = sinO > 1e-5 ? Math.sin((1 - t) * omega) / sinO : 1 - t;
      var b = sinO > 1e-5 ? Math.sin(t * omega) / sinO : t;
      var x = a * x1 + b * x2;
      var y = a * y1 + b * y2;
      var z = a * z1 + b * z2;
      pts.push([Math.atan2(y, x) / DEG, Math.atan2(z, Math.hypot(x, y)) / DEG]);
    }
    return pts;
  }

  // Schengen hub (Central Europe) + iconic transatlantic & Eurasian flight routes.
  var PIN_SCHENGEN = [10, 48];
  var PIN_DEST = [139.7, 35.7]; // Tokyo
  var ROUTE_WEST = greatCirclePoints([-74, 40.7], PIN_SCHENGEN, 28); // New York -> Schengen
  var ROUTE_EAST = greatCirclePoints(PIN_SCHENGEN, PIN_DEST, 32);    // Schengen -> Tokyo

  function initGlobe(svg) {
    if (svg.dataset.globeBound === 'true') return;
    var surface = svg.querySelector('.globe-surface');
    var grid = svg.querySelector('.globe-grid');
    if (!surface || !grid) return;

    svg.dataset.globeBound = 'true';
    svg.classList.add('is-interactive');

    var landGrad = svg.querySelector('linearGradient[id$="-land"]');
    var landFill = landGrad ? 'url(#' + landGrad.id + ')' : '#9ed269';

    // Replace static SSR paths with dynamic 3D projected SVG path elements.
    surface.innerHTML = '';
    surface.removeAttribute('transform');
    var landPath = document.createElementNS(SVG_NS, 'path');
    landPath.setAttribute('fill', landFill);
    landPath.setAttribute('stroke', '#7cb352');
    landPath.setAttribute('stroke-opacity', '0.35');
    landPath.setAttribute('stroke-width', '0.6');
    landPath.setAttribute('stroke-linejoin', 'round');
    surface.appendChild(landPath);

    grid.innerHTML = '';
    var gridPath = document.createElementNS(SVG_NS, 'path');
    gridPath.setAttribute('fill', 'none');
    grid.appendChild(gridPath);

    var routePath = svg.querySelector('.globe-route');
    var pinPulse = svg.querySelector('.globe-pin-pulse');
    var pinDot = svg.querySelector('.globe-pin-dot');
    var pinDest = svg.querySelector('.globe-pin-dest');

    var reducedMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    var centerLon = 12; // Start centered on Europe / Schengen
    var centerLat = 36;
    var velLon = 0;
    var velLat = 0;
    var paused = reducedMotion;
    var dragging = false;
    var moved = false;
    var inView = true;
    var lastX = 0;
    var lastY = 0;
    var activePointerId = null;
    var toggleBtn = null;

    function syncToggleButton() {
      if (!toggleBtn) return;
      toggleBtn.setAttribute('aria-pressed', paused ? 'true' : 'false');
      toggleBtn.setAttribute('aria-label', paused ? 'Resume globe animation' : 'Pause globe animation');
      toggleBtn.textContent = paused ? '▶' : '❚❚';
    }

    function setPaused(nextPaused) {
      paused = !!nextPaused;
      velLon = 0;
      velLat = 0;
      svg.classList.toggle('is-paused', paused);
      syncToggleButton();
    }

    if (svg.parentElement && !svg.classList.contains('mobile-status-globe') && !svg.parentElement.querySelector('.globe-motion-toggle')) {
      toggleBtn = document.createElement('button');
      toggleBtn.type = 'button';
      toggleBtn.className = 'globe-motion-toggle';
      toggleBtn.addEventListener('click', function(event) {
        event.stopPropagation();
        setPaused(!paused);
      });
      svg.parentElement.appendChild(toggleBtn);
    }

    setPaused(paused);

    function updatePin(el, lonLat) {
      if (!el) return;
      var cLatR = centerLat * DEG;
      var p = projectPoint(lonLat[0], lonLat[1], centerLon, Math.sin(cLatR), Math.cos(cLatR));
      if (p.z > 0.05) {
        el.setAttribute('cx', (CX + p.x * R).toFixed(1));
        el.setAttribute('cy', (CY + p.y * R).toFixed(1));
        el.style.display = '';
      } else {
        el.style.display = 'none';
      }
    }

    function render() {
      var cLatR = centerLat * DEG;
      var sinCLat = Math.sin(cLatR);
      var cosCLat = Math.cos(cLatR);

      var landD = '';
      for (var i = 0; i < SUBDIVIDED_POLYGONS.length; i++) {
        landD += projectPolygonPath(SUBDIVIDED_POLYGONS[i], centerLon, sinCLat, cosCLat);
      }
      landPath.setAttribute('d', landD);

      var gridD = '';
      for (var g = 0; g < GRATICULE_LINES.length; g++) {
        gridD += projectCurvePath(GRATICULE_LINES[g], centerLon, sinCLat, cosCLat, 0);
      }
      gridPath.setAttribute('d', gridD);

      if (routePath) {
        var rD = projectCurvePath(ROUTE_WEST, centerLon, sinCLat, cosCLat, 0.055) +
                 projectCurvePath(ROUTE_EAST, centerLon, sinCLat, cosCLat, 0.055);
        routePath.setAttribute('d', rD);
      }

      updatePin(pinPulse, PIN_SCHENGEN);
      updatePin(pinDot, PIN_SCHENGEN);
      updatePin(pinDest, PIN_DEST);
    }

    function tick() {
      if (inView && !dragging && !paused) {
        var hasMomentum = Math.abs(velLon) > 0.02 || Math.abs(velLat) > 0.02;
        if (hasMomentum) {
          centerLon = wrapLon(centerLon + velLon);
          centerLat = clampLat(centerLat + velLat);
          velLon *= 0.93;
          velLat *= 0.90;
          render();
        } else {
          velLon = 0;
          velLat = 0;
          centerLon = wrapLon(centerLon - AUTO_LON_SPEED);
          render();
        }
      }
      window.requestAnimationFrame(tick);
    }

    if (window.IntersectionObserver) {
      var observer = new window.IntersectionObserver(function(entries) {
        if (entries[0]) inView = entries[0].isIntersecting;
      }, { threshold: 0.01 });
      observer.observe(svg);
    }

    var touchAxis = null;
    var touchOriginX = 0;
    var touchOriginY = 0;

    svg.addEventListener('touchstart', function(event) {
      if (event.touches.length !== 1) {
        touchAxis = null;
        return;
      }
      touchAxis = null;
      touchOriginX = event.touches[0].clientX;
      touchOriginY = event.touches[0].clientY;
    }, { passive: true });

    svg.addEventListener('touchmove', function(event) {
      if (event.touches.length !== 1) return;
      var t = event.touches[0];
      var dx = t.clientX - touchOriginX;
      var dy = t.clientY - touchOriginY;
      if (!touchAxis && (Math.abs(dx) > 6 || Math.abs(dy) > 6)) {
        touchAxis = Math.abs(dx) >= Math.abs(dy) ? 'spin' : 'scroll';
      }
      if (touchAxis === 'spin' && event.cancelable) {
        event.preventDefault();
      }
    }, { passive: false });

    function clearTouchAxis() {
      touchAxis = null;
    }
    svg.addEventListener('touchend', clearTouchAxis, { passive: true });
    svg.addEventListener('touchcancel', clearTouchAxis, { passive: true });

    svg.addEventListener('pointerdown', function(event) {
      if (event.button && event.button !== 0) return;
      dragging = true;
      moved = false;
      velLon = 0;
      velLat = 0;
      lastX = event.clientX;
      lastY = event.clientY;
      activePointerId = event.pointerId;
      svg.classList.add('is-dragging');
      if (svg.setPointerCapture) {
        try { svg.setPointerCapture(event.pointerId); } catch (_e) { /* ignore */ }
      }
    });

    svg.addEventListener('pointermove', function(event) {
      if (!dragging || event.pointerId !== activePointerId) return;
      if (event.pointerType === 'touch' && touchAxis === 'scroll') return;
      var dx = event.clientX - lastX;
      var dy = event.clientY - lastY;
      lastX = event.clientX;
      lastY = event.clientY;
      if (Math.abs(dx) > 1.5 || Math.abs(dy) > 1.5) moved = true;
      var dLon = -dx * 0.55;
      var dLat = dy * 0.55;
      centerLon = wrapLon(centerLon + dLon);
      centerLat = clampLat(centerLat + dLat);
      if (paused) {
        velLon = 0;
        velLat = 0;
      } else {
        velLon = dLon * 0.65;
        velLat = dLat * 0.55;
      }
      render();
    });

    function endDrag(event) {
      if (!dragging || (activePointerId !== null && event.pointerId !== activePointerId)) return;
      dragging = false;
      activePointerId = null;
      svg.classList.remove('is-dragging');
      if (!moved) {
        setPaused(!paused);
      }
    }

    function cancelDrag(event) {
      if (!dragging || (activePointerId !== null && event.pointerId !== activePointerId)) return;
      dragging = false;
      activePointerId = null;
      velLon = 0;
      velLat = 0;
      svg.classList.remove('is-dragging');
    }

    svg.addEventListener('pointerup', endDrag);
    svg.addEventListener('pointercancel', cancelDrag);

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
