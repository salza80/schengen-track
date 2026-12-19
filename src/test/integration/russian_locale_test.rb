# frozen_string_literal: true

require 'test_helper'

class RussianLocaleTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'Russian pluralization handles day counts 0, 1, 2, 5, 11, 21, 22, 25, and non-integers' do
    expected = {
      0 => 'дней',
      1 => 'день',
      2 => 'дня',
      5 => 'дней',
      11 => 'дней',
      21 => 'день',
      22 => 'дня',
      25 => 'дней',
      1.5 => 'дней'
    }

    expected.each do |count, form|
      assert_equal form, I18n.t('visits.day_plural', count: count, locale: :ru),
                   "Expected Russian plural #{form.inspect} for count #{count}"
    end

    assert_equal 'Россия', CountryCatalog.find_by_code('RU', locale: :ru).name
    assert_equal 'Казахстан', CountryCatalog.find_by_code('KZ', locale: :ru).name
    assert_equal 'Беларусь', CountryCatalog.find_by_code('BY', locale: :ru).name
    assert_equal 'Германия', CountryCatalog.find_by_code('DE', locale: :ru).name
  end

  test 'Russian public pages render with canonical, hreflang, alphabetical switchers, and travel loader' do
    expected_codes = %w[AR DE EN ES FR HI PT-BR RU TR UK ZH-CN]

    %w[/ru /ru/visits /ru/days /ru/about /ru/about/Russian /ru/blog].each do |path|
      get path
      assert_response :success, "Expected 200 OK for #{path}"
      assert_select 'html[lang="ru"][dir="ltr"]'
      assert_select 'link[rel="canonical"][href=?]', "https://www.example.com#{path}"
      assert_select 'link[rel="alternate"][hreflang="ru"][href=?]', "https://www.example.com#{path}"
      assert_select 'link[rel="alternate"][hreflang="x-default"]'
      assert_select 'select.language-select option[selected]', text: 'RU - Русский'
      assert_select '.header-language-toggle', text: /RU/
      assert_select '.header-language-menu a.dropdown-item.active[aria-current="true"]', text: 'RU - Русский'
      assert_select '.language-links-seo', count: 1

      footer_codes = css_select('select.language-select option').map { |opt| opt.text.split(' - ').first }
      header_codes = css_select('.header-language-menu a.dropdown-item').map { |link| link.text.split(' - ').first }
      assert_equal expected_codes, footer_codes, "Footer language picker must be alphabetical on #{path}"
      assert_equal expected_codes, header_codes, "Header language dropdown must be alphabetical on #{path}"

      refute_includes response.body, '[TRANSLATE]'
      assert_nil response.headers['Set-Cookie'], "Public #{path} must not set cookies"
    end

    get '/ru/visits'
    assert_select '#planner-loading svg.planner-loading-icon .planner-loading-orbit', count: 1
    assert_select '#planner-loading .planner-loading-text', text: I18n.t('days.loading', locale: :ru)

    get '/sw.js'
    assert_response :success
    assert_includes response.body, '|ru|'
  end

  test 'header and footer language switchers preserve viewed Calendar date' do
    get '/ru/days', params: { year: 2027, month: 4, day: 12 }
    assert_response :success
    assert_select 'select.language-select option[value="/en/days?day=12&month=4&year=2027"]'
    assert_select 'select.language-select option[selected][value="/ru/days?day=12&month=4&year=2027"]'
    assert_select '.header-language-menu a.dropdown-item[href="/en/days?day=12&month=4&year=2027"]'
    assert_select '.header-language-menu a.dropdown-item.active[href="/ru/days?day=12&month=4&year=2027"]'
  end

  test 'Russian 90-day and 91-day calculations match English results without inferring status from language' do
    sign_in users(:Sally)
    person = people(:sally_person)
    person.visits.destroy_all
    person.update!(passport_category: PassportCategory.resolve('US'))

    visit = person.visits.create!(
      country: Country.find_by!(country_code: 'DE'),
      entry_date: Date.new(2026, 1, 1),
      exit_date: Date.new(2026, 3, 31)
    )

    get private_visits_path(locale: :en)
    assert_response :success
    assert_includes css_select('.trip-days-value').first.text.squish, '90'

    get private_visits_path(locale: :ru)
    assert_response :success
    assert_includes css_select('.trip-days-value').first.text.squish, '90'
    assert_select '.trip-status-pill.is-ok', count: 1
    assert_select '.trip-status-pill.is-overstay', count: 0

    visit.update!(exit_date: Date.new(2026, 4, 1))

    get private_visits_path(locale: :en)
    assert_response :success
    assert_select '.trip-status-pill.is-overstay', count: 1

    get private_visits_path(locale: :ru)
    assert_response :success
    assert_select '.trip-status-pill.is-overstay', count: 1
    assert_select '.trip-days-value', text: /91/
  end
end

class HeaderLanguageSwitcherBrowserTest < JavascriptIntegrationTest
  test 'header and mobile language dropdown switches locale cleanly without overflow' do
    page.current_window.resize_to(1280, 900)
    visit '/en/about'
    assert_operator page.evaluate_script('document.documentElement.scrollWidth'), :<=, 1280
    find('.header-language-toggle').click
    find('.header-language-menu a.dropdown-item', text: 'RU - Русский').click
    assert_current_path '/ru/about'
    assert_selector 'html[lang="ru"]'

    page.current_window.resize_to(320, 844)
    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: 320, height: 844, deviceScaleFactor: 1, mobile: true)
    visit '/ru/about'
    assert_operator page.evaluate_script('document.documentElement.scrollWidth'), :<=, 320
    find('.navbar-toggler').click
    find('.header-language-toggle').click
    find('.header-language-menu a.dropdown-item', text: 'UK - Українська').click
    assert_current_path '/uk/about'
    assert_selector 'html[lang="uk"]'
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
    page.current_window.resize_to(1400, 1000)
  end
end
