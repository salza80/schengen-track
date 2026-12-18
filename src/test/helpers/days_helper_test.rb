require 'test_helper'
require 'ostruct'

class DaysHelperTest < ActionView::TestCase
  include DaysHelper

  test 'the status date uses localized today copy or the actual date' do
    date = Time.zone.today - 1
    I18n.available_locales.each do |locale|
      I18n.with_locale(locale) do
        assert_equal I18n.t('common.as_of_today', raise: true), planner_status_date(Time.zone.today)
        assert_equal I18n.t('common.as_of_today', raise: true), planner_status_date(nil)
        assert_includes planner_status_date(date), I18n.l(date, format: :long)
      end
    end
  end

  test 'freedom of movement tooltips explain the exemption without a false allowance' do
    person = Person.new(passport_category: passport_categories(:passport_DE))
    trip = Visit.new(country: countries(:Germany), entry_date: '2027-01-01', exit_date: '2027-04-01')
    day = Schengen::Days::Calculator.new(person, visits: [trip]).find_by_date(Date.new(2027, 4, 1))
    I18n.available_locales.each do |locale|
      I18n.with_locale(locale) do
        tooltip = day_tooltip(day)
        assert_includes tooltip, I18n.t('days.tooltip.no_schengen_limit')
        refute_includes tooltip, I18n.t('days.tooltip.days_used', count: 0)
        refute_includes tooltip, I18n.l(Date.new(2027, 6, 30), format: :long)
      end
    end
  end

  test 'a tooltip localizes the rolling allowance and its inclusive end date' do
    day = OpenStruct.new(the_date: Date.new(2027, 4, 29), schengen?: true, hasCountry?: false,
                         schengen_days_count: 89, max_remaining_days: 1, overstay_days: 0)
    I18n.available_locales.each do |locale|
      I18n.with_locale(locale) do
        last_day = I18n.l(Date.new(2027, 4, 30), format: :long)
        allowance = I18n.t('days.tooltip.can_stay_html', days: 1, date: last_day)
        assert_includes Nokogiri::HTML.fragment(day_tooltip(day)).text, allowance
      end
    end
    day.max_remaining_days = 0
    refute_includes day_tooltip(day), 'Under the 90/180 rule:'
  end

  test 'country labels localize same-day trips and country changes without changing country names' do
    day = OpenStruct.new
    germany = OpenStruct.new(name: 'Allemagne')
    australia = OpenStruct.new(name: 'Australie')
    I18n.with_locale(:fr) do
      day.entered_country = germany
      day.exited_country = australia
      assert_equal 'Entrée : Allemagne · Sortie : Australie', day_country_name(day)
      day.exited_country = germany
      assert_equal 'Entrée et sortie : Allemagne', day_country_name(day)
      day.entered_country = nil
      assert_equal 'Allemagne', day_country_name(day)
      day.exited_country = nil
      assert_equal 'Hors Schengen', day_country_name(day)
      day.stayed_country = germany
      assert_equal 'Allemagne', day_country_name(day)
    end
  end
  
  # ====================
  # A. Day Cell Class Tests
  # ====================
  
  test "day_cell_class returns outside-schengen for recorded non-schengen days" do
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      schengen?: false,
      hasCountry?: true,
      danger?: false,
      warning?: false
    )
    
    assert_equal 'outside-schengen', day_cell_class(day)
  end

  test "day_cell_class returns no-travel when no country is recorded" do
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      schengen?: false,
      hasCountry?: false,
      danger?: false,
      warning?: false
    )

    assert_equal 'no-travel', day_cell_class(day)
  end
  
  test "day_cell_class returns in-schengen-safe for safe days" do
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      schengen?: true,
      schengen_days_count: 45,
      danger?: false,
      warning?: false
    )
    
    assert_equal 'in-schengen-safe', day_cell_class(day)
  end
  
  test "day_cell_class remains in-schengen-safe for days over 80" do
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      schengen?: true,
      schengen_days_count: 85,
      danger?: false,
      warning?: false
    )
    
    assert_equal 'in-schengen-safe', day_cell_class(day)
  end
  
  test "day_cell_class returns overstay for danger days" do
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      schengen?: true,
      schengen_days_count: 95,
      danger?: true,
      warning?: false
    )
    
    assert_equal 'overstay', day_cell_class(day)
  end
  
  test "day_tooltip includes country name" do
    country = OpenStruct.new(name: 'France')
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      hasCountry?: true,
      stayed_country: country,
      schengen_days_count: nil,
      max_remaining_days: nil,
      overstay_days: 0
    )
    
    tooltip = day_tooltip(day)
    assert_includes tooltip, '<strong>France</strong>'
  end
  
  test "day_tooltip includes days used" do
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      hasCountry?: false,
      schengen_days_count: 45,
      max_remaining_days: nil,
      overstay_days: 0
    )
    
    tooltip = day_tooltip(day)
    assert_includes tooltip, 'Days used: 45/90'
  end
  
  test "day_tooltip includes overstay warning" do
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      hasCountry?: false,
      schengen_days_count: nil,
      max_remaining_days: nil,
      overstay_days: 5
    )
    
    tooltip = day_tooltip(day)
    assert_includes tooltip, 'OVERSTAY: +5 days'
    assert_includes tooltip, 'text-danger'
  end
  
  test "day_tooltip combines multiple parts with br tags" do
    country = OpenStruct.new(name: 'Germany')
    day = OpenStruct.new(
      hasCountry?: true,
      stayed_country: country,
      the_date: Date.new(2024, 1, 1),
      schengen_days_count: 60,
      max_remaining_days: 30,
      overstay_days: 0
    )
    
    tooltip = day_tooltip(day)
    assert_includes tooltip, '<br>'
    assert_includes tooltip, 'Germany'
    assert_includes tooltip, 'Days used: 60/90'
    assert_includes tooltip, 'Under the 90/180 rule: 30 more days, through'
  end
  
  # ====================
  # C. Status Helper Tests
  # ====================

  test "status_text_class returns correct bootstrap colors" do
    assert_equal 'success', status_text_class('safe')
    assert_equal 'warning', status_text_class('warning')
    assert_equal 'danger', status_text_class('overstay')
    assert_equal 'info', status_text_class('unknown')
  end
  
  test "status_badge_class returns correct badge styles" do
    assert_equal 'text-bg-success', status_badge_class('safe')
    assert_equal 'text-bg-warning', status_badge_class('warning')
    assert_equal 'text-bg-danger', status_badge_class('overstay')
    assert_equal 'text-bg-info', status_badge_class('unknown')
  end
  
  # ====================
  # D. Date Helper Tests
  # ====================
  
  test "is_today? correctly identifies today's date" do
    # The host can already be on the next day while the app is still on yesterday.
    travel_to Time.zone.local(2026, 12, 14, 23, 30)
    today_day = OpenStruct.new(the_date: Date.new(2026, 12, 14))
    yesterday_day = OpenStruct.new(the_date: Date.new(2026, 12, 13))
    
    assert is_today?(today_day)
    assert_not is_today?(yesterday_day)
  end
  
  test "is_today? handles nil safely" do
    # The method returns nil for nil input, but we want it to be falsey
    result = is_today?(nil)
    assert_not result, "is_today?(nil) should be falsey"
  end
  
  # ====================
  # E. Visa Display Tests
  # ====================
  
  test "day_cell_class separates visa warnings from day overstays" do
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      schengen?: true,
      schengen_days_count: 45,
      danger?: false,
      warning?: false,
      visa_warning?: true
    )
    
    assert_equal 'visa-warning', day_cell_class(day)
  end
  
  test "day_cell_class prioritizes visa warning over safe" do
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      schengen?: true,
      schengen_days_count: 30,
      danger?: false,
      warning?: false,
      visa_warning?: true
    )
    
    assert_equal 'visa-warning', day_cell_class(day)
  end
  
  test "day_tooltip includes visa valid status" do
    visa = OpenStruct.new(start_date: Date.new(2024, 1, 1), end_date: Date.new(2024, 12, 31))
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      hasCountry?: true,
      stayed_country: OpenStruct.new(name: 'France'),
      user_requires_visa?: true,
      schengen?: true,
      visa: visa,
      visa_valid?: true,
      has_limited_entries?: false,
      schengen_days_count: 30,
      max_remaining_days: 60,
      overstay_days: 0
    )
    
    tooltip = day_tooltip(day)
    assert_includes tooltip, 'Visa recorded'
    assert_includes tooltip, 'text-muted'
  end
  
  test "day_tooltip shows no visa warning" do
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      hasCountry?: true,
      stayed_country: OpenStruct.new(name: 'Germany'),
      user_requires_visa?: true,
      schengen?: true,
      visa: nil,
      visa_valid?: false,
      schengen_days_count: 30,
      max_remaining_days: nil,
      overstay_days: 0
    )
    
    tooltip = day_tooltip(day)
    assert_includes tooltip, 'No visa saved'
    assert_includes tooltip, 'text-warning-emphasis'
  end
  
  test "day_tooltip shows visa entries when limited" do
    visa = OpenStruct.new(start_date: Date.new(2024, 1, 1), end_date: Date.new(2024, 12, 31))
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      hasCountry?: true,
      stayed_country: OpenStruct.new(name: 'Italy'),
      user_requires_visa?: true,
      schengen?: true,
      visa: visa,
      visa_valid?: true,
      visa_entry_valid?: true,
      has_limited_entries?: true,
      visa_entry_count: 2,
      visa_entries_allowed: 4,
      schengen_days_count: 45,
      max_remaining_days: 45,
      overstay_days: 0
    )
    
    tooltip = day_tooltip(day)
    assert_includes tooltip, 'Entries: 2/4'
  end
  
  test "day_tooltip shows entry limit exceeded" do
    visa = OpenStruct.new(start_date: Date.new(2024, 1, 1), end_date: Date.new(2024, 12, 31))
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      hasCountry?: true,
      stayed_country: OpenStruct.new(name: 'Spain'),
      user_requires_visa?: true,
      schengen?: true,
      visa: visa,
      visa_valid?: true,
      visa_entry_valid?: false,
      has_limited_entries?: true,
      visa_entry_count: 3,
      visa_entries_allowed: 2,
      schengen_days_count: 50,
      max_remaining_days: nil,
      overstay_days: 0
    )
    
    tooltip = day_tooltip(day)
    assert_includes tooltip, 'Entry limit exceeded: 3/2'
    assert_includes tooltip, 'text-warning-emphasis'
  end
  
  test "day_tooltip shows both visa and schengen overstay" do
    visa = OpenStruct.new(start_date: Date.new(2024, 1, 1), end_date: Date.new(2024, 12, 31))
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      hasCountry?: true,
      stayed_country: OpenStruct.new(name: 'France'),
      user_requires_visa?: true,
      schengen?: true,
      visa: visa,
      visa_valid?: true,
      visa_entry_valid?: false,
      has_limited_entries?: true,
      visa_entry_count: 3,
      visa_entries_allowed: 2,
      schengen_days_count: 95,
      max_remaining_days: nil,
      overstay_days: 5
    )
    
    tooltip = day_tooltip(day)
    assert_includes tooltip, 'Entry limit exceeded'
    assert_includes tooltip, 'SCHENGEN OVERSTAY: +5 days'
  end
  
  test "day_tooltip shows outside visa period" do
    visa = OpenStruct.new(start_date: Date.new(2024, 1, 1), end_date: Date.new(2024, 6, 30))
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      hasCountry?: true,
      stayed_country: OpenStruct.new(name: 'Germany'),
      user_requires_visa?: true,
      schengen?: true,
      visa: visa,
      visa_valid?: false,  # Outside period
      schengen_days_count: 20,
      max_remaining_days: nil,
      overstay_days: 0
    )
    
    tooltip = day_tooltip(day)
    assert_includes tooltip, 'Outside saved visa dates'
    assert_includes tooltip, 'text-warning-emphasis'
  end
  
  test "day_tooltip does not show visa info for non-schengen days" do
    day = OpenStruct.new(
      the_date: Date.new(2024, 1, 1),
      hasCountry?: true,
      stayed_country: OpenStruct.new(name: 'Australia'),
      user_requires_visa?: true,
      schengen?: false,  # Non-Schengen
      visa: nil,
      schengen_days_count: nil,
      max_remaining_days: nil,
      overstay_days: 0
    )
    
    tooltip = day_tooltip(day)
    assert_not_includes tooltip, 'visa'
    assert_not_includes tooltip, 'No visa saved'
  end
end
