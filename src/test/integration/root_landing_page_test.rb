require 'test_helper'

class RootLandingPageTest < ActionDispatch::IntegrationTest
  test 'root landing page renders globe hero, primary CTA, interactive example, and core SEO sections across all locales' do
    I18n.available_locales.each do |locale|
      path = locale == :en ? '/' : "/#{locale}"
      assert_no_difference(['User.count', 'Person.count', 'Visit.count']) { get path }
      assert_response :success

      assert_select 'section.landing-hero h1.landing-hero-title'
      assert_select 'a.landing-btn-primary[href=?]', "/#{locale}/visits?open=trip",
                    text: I18n.t('about.home.primary_cta', locale: locale)
      assert_select 'article#example svg.landing-globe'
      assert_select 'article#example button.landing-scenario-btn[data-scenario="limit"].is-active'
      assert_select 'article#example button.landing-scenario-btn[data-scenario="rolloff"]'
      assert_select 'article#example button.landing-scenario-btn[data-scenario="short"]'
      assert_select '#nationality #user_nationality_id'
      assert_select '#faq #faq-q3'
      assert_select 'a[href=?]', about_path(locale: locale)
      assert_select 'nav.navbar .nav-item.active', count: 0
      assert_includes response.headers['Cache-Control'], 'public'
      assert_nil response.headers['Set-Cookie']
    end
  end

  test 'root JSON-LD emits WebPage and only visible homepage FAQs while guide keeps AboutPage and all 10 FAQs' do
    get '/'
    assert_response :success
    schemas = css_select('script[type="application/ld+json"]').flat_map { |node| Array.wrap(JSON.parse(node.text)) }
    webpage = schemas.find { |s| s['@type'] == 'WebPage' }
    faq = schemas.find { |s| s['@type'] == 'FAQPage' }
    assert webpage, 'Expected WebPage schema on /'
    assert_equal 1, webpage.dig('breadcrumb', 'itemListElement').length
    assert_equal 3, faq['mainEntity'].length

    get '/en/about'
    assert_response :success
    about_schemas = css_select('script[type="application/ld+json"]').flat_map { |node| Array.wrap(JSON.parse(node.text)) }
    about_page = about_schemas.find { |s| s['@type'] == 'AboutPage' }
    about_faq = about_schemas.find { |s| s['@type'] == 'FAQPage' }
    assert about_page, 'Expected AboutPage schema on /en/about'
    assert_equal 2, about_page.dig('breadcrumb', 'itemListElement').length
    assert_equal 13, about_faq['mainEntity'].length
    assert_select 'details#faq-q8'
    assert_select 'details#faq-q9'
    assert_select 'details#faq-q10'
    assert_select 'details#faq-q11'
    assert_select 'details#faq-q12'
    assert_select 'details#faq-q13'
  end
end

class RootLandingPageBrowserTest < JavascriptIntegrationTest
  test 'interactive 60+30 globe example updates day count without creating guest trips' do
    assert_no_difference(['User.count', 'Person.count', 'Visit.count']) do
      visit '/'

      assert_selector '#landing-example-metric:not(.is-over)', text: '90 of 90 days'
      assert_selector '#landing-example-over', visible: :hidden

      find('button.landing-exit-btn[data-exit-variant="over"]').click
      assert_selector '#landing-example-metric.is-over', text: '91 of 90 days'
      assert_selector '#landing-example-over', visible: true

      # Right Arrow moves focus and selects the next scenario tab
      find('button.landing-scenario-btn[data-scenario="limit"]').send_keys(:arrow_right)
      assert_selector 'button.landing-scenario-btn[data-scenario="rolloff"].is-active:focus'
      assert_selector '#landing-example-metric:not(.is-over)', text: '90 of 90 days'
      assert_selector '#landing-example-over', visible: :hidden

      find('button.landing-scenario-btn[data-scenario="short"]').click
      assert_selector '#landing-example-metric:not(.is-over)', text: '80 of 90 days'
      assert_selector '#landing-example-over', visible: :hidden

      globe = find('svg.landing-globe.animated-globe.is-interactive')
      toggle = find('.landing-demo-head button.globe-motion-toggle')
      assert_selector 'svg.landing-globe .globe-surface path[d^="M"]'
      assert_selector 'svg.landing-globe .globe-grid path[d^="M"]'
      assert_not globe[:class].include?('is-paused')
      assert_equal 'false', toggle['aria-pressed']

      toggle.click
      assert_selector 'svg.landing-globe.animated-globe.is-interactive.is-paused'
      assert_equal 'true', toggle['aria-pressed']

      # pointercancel must not unpause a paused globe
      page.execute_script(<<~JS)
        const svg = document.querySelector('svg.landing-globe');
        svg.dispatchEvent(new PointerEvent('pointerdown', { pointerId: 1, clientX: 100, clientY: 100, button: 0 }));
        svg.dispatchEvent(new PointerEvent('pointercancel', { pointerId: 1, clientX: 100, clientY: 100 }));
      JS
      assert_selector 'svg.landing-globe.animated-globe.is-interactive.is-paused'

      initial_path = find('svg.landing-globe .globe-surface path')[:d]
      page.driver.browser.action.move_to(globe.native).click_and_hold.move_by(-60, -45).release.perform
      assert_not_equal initial_path, find('svg.landing-globe .globe-surface path')[:d]
      assert_selector 'svg.landing-globe.animated-globe.is-interactive.is-paused'

      toggle.click
      assert_selector 'svg.landing-globe.animated-globe.is-interactive:not(.is-paused)'
      assert_equal 'false', toggle['aria-pressed']
    end
  end

  test 'interactive globe and guide navigation render on guide and planner pages' do
    visit '/en/about'
    assert_selector 'header.guide-hero svg.guide-hero-globe.animated-globe.is-interactive'
    assert_selector '.page-sidebar a[href="#faq"]'

    visit '/en/visits'
    assert_selector '.calendar-sidebar-status .planner-status-head svg.status-card-globe.animated-globe.is-interactive'
  end

  test 'fresh guest primary CTA carries open=trip through nationality setup once without saving a trip' do
    assert_no_difference(['Visit.count']) do
      visit '/'
      find('section.landing-hero a.landing-btn-primary').click

      assert_selector '#visitModal.show #calculator_nationality_step'
      select 'United Kingdom', from: 'calculator_nationality_step'
      click_button 'Continue'

      assert_current_path '/en/my/visits', ignore_query: true
      assert_selector '#visitModal.show form[data-visit-form]'
      assert_no_match(/open=trip/, page.current_url)

      find('#visitModal .btn-close').click
      assert_no_selector '#visitModal.show'

      # Returning to /en/visits?open=trip with an active session cookie still forwards open=trip to /en/my/visits
      visit '/en/visits?open=trip'
      assert_current_path '/en/my/visits', ignore_query: true
      assert_selector '#visitModal.show form[data-visit-form]'
      assert_no_match(/open=trip/, page.current_url)
    end
  end

  test 'legacy root FAQ bookmarks redirect to localized guide and expand the linked answer' do
    visit '/#faq-q5'
    assert_current_path '/en/about', ignore_query: true
    assert_equal '#faq-q5', page.evaluate_script('window.location.hash')
    assert_selector 'details#faq-q5[open]'

    visit '/de#faq-q5'
    assert_current_path '/de/about', ignore_query: true
    assert_equal '#faq-q5', page.evaluate_script('window.location.hash')
    assert_selector 'details#faq-q5[open]'

    visit '/#faq-q3'
    assert_current_path '/', ignore_query: true
    assert_selector 'details#faq-q3[open]'

    visit '/#unknown-legacy-fragment'
    assert_current_path '/', ignore_query: true
  end
end
