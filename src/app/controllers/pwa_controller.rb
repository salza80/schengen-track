class PwaController < ApplicationController
  include PublicPage
  skip_forgery_protection only: :service_worker

  CACHE_VERSION = 'schengen-pwa-v1'.freeze

  def manifest
    response.headers['Cache-Control'] = 'public, max-age=3600'
    payload = {
      name: I18n.t('common.schengen_calculator', locale: :en),
      short_name: 'Schengen',
      description: I18n.t('default_description', locale: :en),
      start_url: '/visits',
      scope: '/',
      display: 'standalone',
      background_color: '#f6fbff',
      theme_color: '#102f57',
      icons: [
        {
          src: view_context.asset_path('android-chrome-192x192.png'),
          sizes: '192x192',
          type: 'image/png',
          purpose: 'any'
        },
        {
          src: view_context.asset_path('android-chrome-512x512.png'),
          sizes: '512x512',
          type: 'image/png',
          purpose: 'any'
        }
      ]
    }
    render json: payload, content_type: 'application/manifest+json; charset=utf-8'
  end

  def service_worker
    no_store
    response.headers['Service-Worker-Allowed'] = '/'
    render plain: service_worker_script, content_type: 'application/javascript; charset=utf-8'
  end

  private

  def service_worker_script
    <<~JS
      'use strict';

      var CACHE_NAME = '#{CACHE_VERSION}';
      var OFFLINE_URL = '/offline.html';
      // Never intercept auth/OAuth redirects, API/CSRF/session endpoints, or the service worker itself.
      var BYPASS_PATH_RE = /^\\/(?:(?:en|de|es|fr|ar|hi|pt-BR|ru|tr|uk|zh-CN)\\/)?(?:sw\\.js$|session_header$|csrf_token$|users(?:\\/|$)|calculations(?:\\/|$)|api(?:\\/|$))/;

      self.addEventListener('install', function (event) {
        event.waitUntil(
          caches.open(CACHE_NAME).then(function (cache) {
            return cache.add(new Request(OFFLINE_URL, { cache: 'reload' }));
          }).then(function () {
            return self.skipWaiting();
          })
        );
      });

      self.addEventListener('activate', function (event) {
        event.waitUntil(
          caches.keys().then(function (keys) {
            return Promise.all(
              keys.filter(function (key) { return key !== CACHE_NAME; })
                  .map(function (key) { return caches.delete(key); })
            );
          }).then(function () {
            return self.clients.claim();
          })
        );
      });

      self.addEventListener('fetch', function (event) {
        var req = event.request;
        if (req.method !== 'GET') return;

        var url = new URL(req.url);
        if (url.origin !== self.location.origin) return;
        if (BYPASS_PATH_RE.test(url.pathname)) return;

        // Cache-first strictly for immutable fingerprinted Sprockets assets.
        if (url.pathname.indexOf('/assets/') === 0) {
          event.respondWith(
            caches.match(req).then(function (cached) {
              if (cached) return cached;
              return fetch(req).then(function (res) {
                if (res && res.ok && res.type === 'basic') {
                  var copy = res.clone();
                  caches.open(CACHE_NAME).then(function (cache) { cache.put(req, copy); });
                }
                return res;
              });
            })
          );
          return;
        }

        // Network-only with branded offline fallback for page navigations (never caches HTML or private data).
        if (req.mode === 'navigate') {
          event.respondWith(
            fetch(req).catch(function () {
              return caches.match(OFFLINE_URL);
            })
          );
        }
      });
    JS
  end
end
