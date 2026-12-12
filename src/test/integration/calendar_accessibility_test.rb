require 'test_helper'

class CalendarAccessibilityTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  test 'empty public calendar days keep short date aria-labels and omit repetitive 0/90 badges' do
    get days_path(locale: :en, year: 2027)
    assert_response :success

    assert_select '[data-date="2027-04-12"][aria-label="April 12, 2027"]'
    assert_select '[data-date="2027-04-12"] .day-count', count: 0
    assert_select '.planner-switch-link.is-active[aria-current="page"]', text: I18n.t('common.calendar', locale: :en)
  end

  test 'tracked calendar day cells announce country and rolling count in aria-label (#299)' do
    sign_in users(:Sally)

    %i[en ar].each do |locale|
      get private_days_path(locale: locale, year: 2014)
      assert_response :success

      cell = css_select('[data-date="2014-03-15"]').first
      assert cell, "Expected tracked day cell in #{locale}"
      label = cell['aria-label']
      assert_includes label, I18n.l(Date.new(2014, 3, 15), locale: locale, format: :long)
      assert_includes label, countries(:Germany).localized_name(locale)
      assert_includes label, I18n.t('days.tooltip.days_used', locale: locale, count: 6)
    end
  end
end
