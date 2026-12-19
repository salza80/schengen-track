# frozen_string_literal: true

require 'test_helper'

class UkrainianLocaleTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'Ukrainian pluralization handles day counts 0, 1, 2, 5, 11, 21, and non-integers' do
    expected = {
      0 => 'днів',
      1 => 'день',
      2 => 'дні',
      5 => 'днів',
      11 => 'днів',
      21 => 'день',
      1.5 => 'днів'
    }

    expected.each do |count, form|
      assert_equal form, I18n.t('visits.day_plural', count: count, locale: :uk),
                   "Expected Ukrainian plural #{form.inspect} for count #{count}"
    end

    assert_equal 'Україна', CountryCatalog.find_by_code('UA', locale: :uk).name
    assert_equal 'Німеччина', CountryCatalog.find_by_code('DE', locale: :uk).name
  end

  test 'Ukrainian public pages render with canonical, hreflang, JSON-LD, and Ukrainian selector' do
    %w[/uk /uk/visits /uk/days /uk/about /uk/about/Ukrainian /uk/blog].each do |path|
      get path
      assert_response :success, "Expected 200 OK for #{path}"
      assert_select 'html[lang="uk"][dir="ltr"]'
      assert_select 'link[rel="canonical"][href=?]', "https://www.example.com#{path}"
      assert_select 'link[rel="alternate"][hreflang="uk"][href=?]', "https://www.example.com#{path}"
      assert_select 'link[rel="alternate"][hreflang="x-default"]'
      assert_select 'select.language-select option[selected]', text: 'UK - Українська'
      refute_includes response.body, '[TRANSLATE]'
      assert_nil response.headers['Set-Cookie'], "Public #{path} must not set cookies"
    end

    get '/uk/about'
    assert_select '#faq-q12', text: /тимчасов/i

    get '/uk/about/Ukrainian'
    assert_select 'a[href="https://commission.europa.eu/topics/eu-solidarity-ukraine/eu-assistance-ukraine/information-people-fleeing-war-ukraine/fleeing-ukraine-your-rights-eu_en"]'
    assert_select 'a[href="https://www.germany4ukraine.de/EN/einreise-aufenthalt-und-rueckkehr/seite_node"]'
    assert_select 'a[href="https://www.gov.pl/web/ua"]'
    assert_select 'a[href="https://info.mobywatel.gov.pl/dokumenty/diia-pl"]'
    assert_select 'a[href="https://igi.mai.gov.ro/ucraina/"]'

    get '/sw.js'
    assert_response :success
    assert_includes response.body, '|uk|'
  end

  test 'Ukrainian language switcher preserves viewed Calendar date' do
    get '/uk/days', params: { year: 2027, month: 4, day: 12 }
    assert_response :success
    assert_select 'select.language-select option[value="/en/days?day=12&month=4&year=2027"]'
    assert_select 'select.language-select option[selected][value="/uk/days?day=12&month=4&year=2027"]'
  end

  test 'Ukrainian 90-day and 91-day calculations match English results without inferring status from language' do
    sign_in users(:Sally)
    person = people(:sally_person)
    person.visits.destroy_all
    person.update!(passport_category: PassportCategory.resolve('US'))

    # 90-day stay (1 Jan - 31 Mar 2026 = 90 days, within limit)
    visit = person.visits.create!(
      country: Country.find_by!(country_code: 'DE'),
      entry_date: Date.new(2026, 1, 1),
      exit_date: Date.new(2026, 3, 31)
    )

    get private_visits_path(locale: :en)
    assert_response :success
    en_90_days = css_select('.trip-days-value').first.text.squish

    get private_visits_path(locale: :uk)
    assert_response :success
    uk_90_days = css_select('.trip-days-value').first.text.squish
    assert_includes en_90_days, '90'
    assert_includes uk_90_days, '90'
    assert_select '.trip-status-pill.is-ok', count: 1
    assert_select '.trip-status-pill.is-overstay', count: 0

    # 91-day stay (1 Jan - 1 Apr 2026 = 91 days, 1 day overstay)
    visit.update!(exit_date: Date.new(2026, 4, 1))

    get private_visits_path(locale: :en)
    assert_response :success
    assert_select '.trip-status-pill.is-overstay', count: 1

    get private_visits_path(locale: :uk)
    assert_response :success
    assert_select '.trip-status-pill.is-overstay', count: 1
    assert_select '.trip-days-value', text: /91/
  end
end
