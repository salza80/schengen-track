require 'test_helper'

class PwaTest < ActionDispatch::IntegrationTest
  test 'manifest.webmanifest returns valid standalone PWA manifest without session cookies' do
    assert_no_difference(['User.count', 'Person.count', 'Visit.count']) do
      get '/manifest.webmanifest'
    end

    assert_response :success
    assert_includes response.content_type, 'application/manifest+json'
    assert_nil response.headers['Set-Cookie']
    assert_includes response.headers['Cache-Control'], 'public'

    manifest = JSON.parse(response.body)
    assert_equal 'Schengen Calculator', manifest['name']
    assert_equal 'Schengen', manifest['short_name']
    assert_equal '/visits', manifest['start_url']
    assert_equal '/', manifest['scope']
    assert_equal 'standalone', manifest['display']
    assert_equal '#102f57', manifest['theme_color']
    assert_equal '#f6fbff', manifest['background_color']

    sizes = manifest['icons'].map { |icon| icon['sizes'] }
    assert_includes sizes, '192x192'
    assert_includes sizes, '512x512'
    assert manifest['icons'].any? { |icon| icon['purpose'].to_s.include?('maskable') }
  end

  test 'sw.js serves uncached service worker script without session cookies' do
    get '/sw.js'

    assert_response :success
    assert_includes response.content_type, 'application/javascript'
    assert_nil response.headers['Set-Cookie']
    assert_includes response.headers['Cache-Control'], 'no-store'
    assert_equal '/', response.headers['Service-Worker-Allowed']
    assert_includes response.body, '/offline.html'
    assert_includes response.body, 'session_header'
    assert_includes response.body, 'csrf_token'
  end

  test 'layout includes PWA manifest, theme-color, iOS standalone meta tags, and worker-src CSP' do
    get '/'

    assert_response :success
    assert_select 'link[rel="manifest"][href="/manifest.webmanifest"]'
    assert_select 'meta[name="theme-color"][content="#102f57"]'
    assert_select 'meta[name="apple-mobile-web-app-capable"][content="yes"]'
    assert_select 'meta[name="apple-mobile-web-app-status-bar-style"][content="black-translucent"]'
    assert_select 'meta[name="apple-mobile-web-app-title"][content="Schengen"]'

    csp = response.headers['Content-Security-Policy'].to_s
    assert_includes csp, "worker-src 'self'"
    assert_includes csp, "manifest-src 'self'"
  end

  test 'offline fallback page exists and has no inline scripts' do
    offline_html = Rails.public_path.join('offline.html').read
    assert_includes offline_html, 'Schengen Calculator'
    assert_not_includes offline_html, '<script'
  end
end
