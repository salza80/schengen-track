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
      assert_select 'select#landing-example-departure option[value="2027-04-30"][selected]'
      assert_select 'select#landing-example-departure option[value="2027-05-01"]'
      assert_select '#nationality #user_nationality_id'
      assert_select '#faq #faq-q3'
      assert_select 'a[href=?]', about_path(locale: locale)
      assert_select 'nav.navbar .nav-item.active', count: 0
      assert_includes response.headers['Cache-Control'], 'public'
      assert_nil response.headers['Set-Cookie']
    end
  end
end

class RootLandingPageBrowserTest < JavascriptIntegrationTest
  test 'interactive 60+30 globe example updates day count without creating guest trips' do
    assert_no_difference(['User.count', 'Person.count', 'Visit.count']) do
      visit '/'

      assert_selector '#landing-example-metric', text: '90 of 90 days'
      assert_selector '#landing-example-result-date', text: 'Used on 30 April · No days left'
      assert_selector '#landing-example-over', visible: :hidden

      select '1 May', from: 'landing-example-departure'
      assert_selector '#landing-example-metric.is-over', text: '91 of 90 days'
      assert_selector '#landing-example-result-date', text: 'Used on 1 May · 1 day over the limit'
      assert_selector '#landing-example-trip-range', text: '1 Apr–1 May'
      assert_selector '#landing-example-trip-days', text: '31 days'
      assert_selector '#landing-example-over', visible: true

      select '29 April', from: 'landing-example-departure'
      assert_selector '#landing-example-metric:not(.is-over)', text: '89 of 90 days'
      assert_selector '#landing-example-result-date', text: 'Used on 29 April · 1 day left'
      assert_selector '#landing-example-over', visible: :hidden

      globe = find('svg.landing-globe.animated-globe.is-interactive')
      assert_selector 'svg.landing-globe .globe-surface path[d^="M"]'
      assert_selector 'svg.landing-globe .globe-grid path[d^="M"]'
      assert_not globe[:class].include?('is-paused')
      globe.click
      assert_selector 'svg.landing-globe.animated-globe.is-interactive.is-paused'
      initial_path = find('svg.landing-globe .globe-surface path')[:d]
      page.driver.browser.action.move_to(globe.native).click_and_hold.move_by(-60, -45).release.perform
      assert_not_equal initial_path, find('svg.landing-globe .globe-surface path')[:d]
      globe.click
      assert_selector 'svg.landing-globe.animated-globe.is-interactive:not(.is-paused)'
    end
  end

  test 'interactive globe and readable hero pills render on guide and planner pages' do
    visit '/en/about'
    assert_selector 'header.guide-hero svg.guide-hero-globe.animated-globe.is-interactive'
    assert_selector 'header.guide-hero .guide-topic-pills a.guide-topic-pill[href="#faq"]'

    visit '/en/visits'
    assert_selector '.calendar-sidebar-status .planner-status-head svg.status-card-globe.animated-globe.is-interactive'
  end
end
