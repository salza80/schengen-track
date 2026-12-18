require 'test_helper'
require 'csv'

class PlannerConsistencyTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 14, 12)
    @person = people(:sally_person)
    @person.visits.delete_all
    @person.update!(passport_category: PassportCategory.resolve('US'))
    sign_in users(:Sally)
    @france = countries(:Germany)
    @france.update!(name: 'France', country_code: 'FR')
  end

  def trip(start, finish, country = @france)
    @person.visits.create!(entry_date: start, exit_date: finish, country: country)
  end

  def preview(start, finish, **extra)
    get max_stay_info_visits_path(locale: :en, format: :json),
        params: { date: start, exit_date: finish, country_code: 'FR' }.merge(extra)
    assert_response :success
    response.parsed_body
  end

  test 'mobile Trips and Calendar share the same next-entry summary and list' do
    trip('2026-09-01', '2026-10-30')
    get private_visits_path(locale: :en)
    assert_select '.calendar-status-card .card-body .mobile-next-entry', text: /Today\s*·\s*up to 30 days/ do
      assert_select 'a[href="#next-entry-dates"]', text: 'More dates'
      assert_select '.next-entry-help summary', text: I18n.t!('days.next_entry_help_label')
      assert_select '.next-entry-help-panel', text: I18n.t!('days.next_entry_explanation')
    end
    assert_select '.mobile-next-entry-full' do
      assert_select '.mobile-next-entry-full-date', text: I18n.l(Date.new(2027, 1, 29), format: :travel)
      assert_select '.next-entry-help summary', text: I18n.t!('days.next_entry_full_help_label')
      assert_select '.next-entry-help-panel', text: I18n.t!('days.next_entry_full_explanation')
    end
    assert_select '.calendar-status-card .card-header .mobile-next-entry', count: 0
    assert_select '#next-entry-dates.d-lg-none', count: 1 do
      assert_select '.next-entry-help-panel', text: I18n.t!('days.next_entry_explanation')
      assert_select '.next-entry-item:first-of-type .entry-date', text: /December 14, 2026/
      assert_select '.next-entry-item:first-of-type .entry-duration', text: /30 days/
    end
    assert_select '#next-entry-dates', count: 1

    get private_days_path(locale: :en)
    assert_response :success
    assert_select '.calendar-status-card .mobile-next-entry-option', text: /Today\s*·\s*up to 30 days/
    assert_select '.calendar-status-card .mobile-next-entry-full-date', text: I18n.l(Date.new(2027, 1, 29), format: :travel)
    assert_select '.calendar-status-card a[href="#next-entry-dates"]', text: 'More dates'
    assert_select '#next-entry-dates.d-lg-none', count: 1
    assert_select '#next-entry-dates', count: 1

    @person.update!(passport_category: PassportCategory.resolve('IN'), visa_tracking_enabled: false)
    get private_visas_path(locale: :en)
    assert_response :success
    assert_select '.visa-tracking-status .badge', text: 'Off'
    assert_select '.mobile-next-entry, #next-entry-dates', count: 0

    @person.update!(passport_category: PassportCategory.resolve('DE'))
    [private_visits_path(locale: :en), private_days_path(locale: :en)].each do |path|
      get path
      assert_select '.mobile-next-entry, #next-entry-dates', count: 0
    end
  end

  test 'mobile next entry does not repeat the date if it already offers 90 days' do
    trip('2026-01-01', '2026-01-02')
    get private_visits_path(locale: :en)
    assert_select '.mobile-next-entry-option', text: /up to 90 days/
    assert_select '.mobile-next-entry-full', count: 0
  end

  test 'mobile next entry points to the existing caution after a recent overstay' do
    trip('2026-09-01', '2026-11-30')
    get private_visits_path(locale: :en)
    assert_response :success
    assert_select '.mobile-next-entry', count: 1 do
      assert_select '.mobile-next-entry-option, .mobile-next-entry-full', count: 0
      assert_select 'a[href="#next-entry-dates"] .visually-hidden', text: I18n.t!('days.reentry_caution')
    end
    assert_select '#next-entry-dates .card-body > p', text: I18n.t!('days.reentry_caution')
  end

  test 'trip duration stays with the dates even when the rolling allowance does not apply' do
    trip('2026-09-01', '2026-09-30')
    trip('2026-10-01', '2026-10-20')
    trip('2026-10-21', '2026-10-21', countries(:Australia))
    get private_visits_path(locale: :en)
    assert_select '.trip-days-heading', text: /Schengen days/
    assert_select '.trip-row[data-entry-month="10"][data-entry-day="1"]' do
      assert_select '.trip-dates .trip-duration', text: '20 days'
      assert_select '.trip-days-value bdi', text: /50\s*\/ 90/
    end
    assert_select '.trip-row[data-entry-day="21"]' do
      assert_select '.trip-duration', text: '1 day'
      assert_select '.trip-days', text: '—'
      assert_select '.trip-status-pill.is-outside'
    end

    @person.update!(passport_category: PassportCategory.resolve('DE'))
    get private_visits_path(locale: :en)
    assert_select '.trip-days, .trip-days-heading, .trip-status', count: 0
    assert_select '.trip-duration', count: 3
  end

  test 'one planner export covers past, ongoing and upcoming trips for this traveller' do
    get private_visits_path(locale: :en)
    assert_select '.trips-export-btn', count: 0
    dates = %w[2026-09-01 2026-12-14 2027-01-01]
    dates.reverse_each { |day| trip(day, day) }
    get private_visits_path(locale: :en)
    assert_select '.trips-export-btn', count: 1
    assert_select '.planner-header-cta a.trips-export-btn[href=?]', private_visits_path(locale: :en, format: :csv)
    get private_visits_path(locale: :en, format: :csv)
    assert_response :success
    assert_equal 'text/csv', response.media_type
    assert_includes response.headers['Content-Disposition'], 'attachment'
    assert_includes response.headers['Content-Disposition'], 'schengen-trips-2026-12-14.csv'
    rows = CSV.parse(response.body, headers: true)
    assert_equal dates, rows['Entry Date']
    assert_equal %w[1 1 1], rows['Trip Days']
    assert_equal %w[1 2 3], rows['Schengen Days Used']
    assert_equal ['Within limit'] * 3, rows['90/180 Status at Departure']
    assert_equal %w[0 0 0], rows['Trip Overstay Days']
    assert_equal [nil] * 3, rows['First Overstay Date']
  end

  test 'CSV distinguishes window excess at departure from every over-limit day of a long trip' do
    trip('2026-01-01', '2026-08-02')
    get private_visits_path(locale: :en, format: :csv)
    row = CSV.parse(response.body, headers: true).sole
    assert_equal ['Country', 'Entry Date', 'Exit Date', 'Trip Days', 'Schengen Days Used', 'Days Remaining',
                  'Days Over Limit', '90/180 Status at Departure', 'Trip Overstay Days', 'First Overstay Date'], row.headers
    assert_equal ['France', '2026-01-01', '2026-08-02', '214', '180', '0', '90', 'Over limit', '124', '2026-04-01'], row.fields
  end

  test 'an empty export still supplies the English headers on localized routes' do
    get private_visits_path(locale: :de, format: :csv)
    rows = CSV.parse(response.body, headers: true)
    assert_empty rows
    assert_includes rows.headers, 'Schengen Days Used'
  end

  test 'passport changes preserve the same balance across preview, Trips, Calendar and API' do
    entry = '2026-10-16'
    departure = '2026-12-14'
    saved = trip(entry, departure)
    %w[GB-BOTC UA DK-FO IN].each do |code|
      patch update_passport_person_path(@person, locale: :en), params: { passport_code: code }
      assert_equal code, @person.reload.passport.code
      draft = preview(entry, departure, visit_id: saved.id)
      assert_equal 'Days used: 60/90', draft.dig('departure_info', 'days_used'), code
      assert_equal I18n.t('visits.remaining_after_visit', count: 30), draft.dig('departure_info', 'remaining'), code

      [private_visits_path(locale: :en), private_days_path(locale: :en)].each do |path|
        get path
        assert_response :success
        assert_select '.mobile-status-metrics .mobile-metric:first-child strong', text: '60'
        assert_select '.mobile-status-metrics .mobile-metric:last-child strong', text: '30'
        assert_select '.calendar-sidebar-status .status-info strong.h4', text: '60'
        assert_select '.calendar-sidebar-status .status-info strong', text: '30'
      end

      post api_v1_calculations_path, as: :json, params: {
        user: { passport: code }, trips: [{ country_code: 'FR', entry_date: entry, exit_date: departure }]
      }
      assert_response :created
      totals = response.parsed_body.values_at('reference_date', 'days_used', 'days_remaining', 'overstay')
      assert_equal [departure, 60, 30, false], totals, code
    end
  end

  test 'guest and signed-in people show active history in the desktop sidebar and switch to empty' do
    [false, true].each do |guest|
      if guest
        sign_out users(:Sally)
        reset!
        patch calculator_preferences_path(locale: :en), params: { passport_code: 'US', destination: 'trips' }
        post visits_path(locale: :en), params: { visit: { entry_date: '2026-09-01', exit_date: '2026-10-30', country_code: 'FR' } }
        @person = User.find(session[:guest_user_id]).people.first
      else
        trip('2026-09-01', '2026-10-30')
      end
      get people_path(locale: :en)
      assert_select '.calendar-sidebar', count: 1
      assert_select '.calendar-sidebar-col.d-none.d-lg-block' do
        assert_select '.calendar-sidebar-status .status-info strong.h4', text: '60', count: 1
        assert_select '.calendar-sidebar-status .status-info strong', text: '30', count: 1
      end
      assert_select '.next-entry-item:first-of-type .entry-date', text: /December 14, 2026/
      assert_select '.next-entry-item:first-of-type .entry-until', text: /January 12, 2027/
      empty = @person.user.people.create!(first_name: 'Other', passport_category: passport_categories(:passport_US))
      post set_current_person_path(empty, locale: :en)
      get people_path(locale: :en)
      assert_select '.calendar-sidebar-col.d-none.d-lg-block .calendar-sidebar-status .status-badge-empty', count: 1
      assert_nil preview('2026-09-04', '2026-09-08')['validation_error']
    end
  end

  test 'shared dates, defaults and inclusive grouping preserve totals and export' do
    trip('2026-09-01', '2026-10-30')
    assert_equal Date.new(2026, 10, 31), Visit.with_default(@person).entry_date
    assert_equal 31, preview('2026-10-30', '2026-10-31')['max_days']
    assert_equal 'Days used: 61/90', preview('2026-10-30', '2026-10-31').dig('departure_info', 'days_used')
    draft = preview('2026-10-31', '2026-12-15')
    assert_equal 30, draft['max_days']
    assert_equal '2026-11-29', draft['exit_date_iso']
    assert_equal 'Days used: 106/90', draft.dig('departure_info', 'days_used')
    assert_match /16 .*1 projected/, draft.dig('departure_info', 'trip_overstay')
    trip('2026-10-31', '2026-12-15')
    get private_visits_path(locale: :en)
    assert_select '.trips-group-ongoing .trip-days', text: /106\s*\/ 90/
    assert_select '.calendar-sidebar-status .status-info', text: /105.*window: 15/m
    assert_select '.trips-export-btn', count: 1
    assert_select '.trips-group-upcoming', count: 0
    @person.visits.delete_all
    trip('2026-12-14', '2026-12-14')
    trip('2026-12-31', '2026-12-31')
    assert_equal Date.new(2027, 1, 1), Visit.with_default(@person).entry_date
    get private_visits_path(locale: :en)
    assert_select '.trips-group-ongoing .trip-row', count: 1
    assert_select '.trips-group-upcoming .trip-row', count: 1
    assert_select '.trips-export-btn', count: 1
  end

  test 'conflicts are scoped, localized and use the same boundary rules as saving' do
    saved = trip('2026-09-01', '2026-10-30')
    [%w[09-10 09-15], %w[08-30 11-01], %w[08-20 09-05], %w[10-15 11-04]].each do |start, finish|
      result = preview("2026-#{start}", "2026-#{finish}", country_code: 'AU')
      assert_match /France.*1 Sep 2026.*30 Oct 2026/, result['validation_error']
      assert_nil result['departure_info']
    end
    assert_nil preview('2026-09-01', '2026-10-30', visit_id: saved.id)['validation_error']
    assert_nil preview('2026-08-01', '2026-09-01')['validation_error']
    assert_nil preview('2026-10-31', '2026-11-01')['validation_error']
    assert preview('2026-11-02', '2026-11-01')['validation_error']
  end

  test 'losing the browser session leaves the server record private' do
    sign_out users(:Sally)
    reset!
    patch calculator_preferences_path(locale: :en), params: { passport_code: 'US', destination: 'trips' }
    post visits_path(locale: :en), params: { visit: { country_code: 'FR', entry_date: '2026-09-01', exit_date: '2026-09-02' } }
    guest = User.find(session[:guest_user_id])
    saved = guest.people.first.visits.first
    reset!
    get visits_path(locale: :en)
    assert_select '.trip-row', count: 0
    assert_nil session[:guest_user_id]
    assert Visit.exists?(saved.id)
  end

  test 'future plans and inclusive arrival and departure dates' do
    future = trip('2026-12-20', '2026-12-27')
    get people_path(locale: :en)
    assert_select '.calendar-sidebar-status .status-info strong.h4', text: '0'
    assert_select '.status-badge-empty', count: 0
    assert_select '.next-entry-item:first-of-type .entry-date', text: /December 28, 2026/
    [future.entry_date, future.exit_date].each do |date|
      travel_to date
      get private_visits_path(locale: :de)
      assert_select '.trips-group-ongoing h2', text: I18n.t('planner.ongoing', locale: :de)
      assert_select '.trips-export-btn', count: 1
    end
  end

  test 'the rolling allowance and whole trip excess are distinct' do
    trip('2026-01-01', '2026-02-17')
    forecast = preview('2026-05-19', '2026-08-16')
    assert_equal 'Days used: 49/90', forecast.dig('entry_info', 'days_used')
    assert_equal 90, forecast['max_days']
    assert_equal 'Days used: 90/90', forecast.dig('departure_info', 'days_used')
    @person.visits.delete_all
    long = preview('2026-01-01', '2026-08-02')['departure_info']
    assert_match /90 days/, long['overstay']
    assert_match /124 .*1 Apr 2026/, long['trip_overstay']
    trip('2026-01-01', '2026-08-02')
    visit = Schengen::Calculator.new(@person).visits.first
    assert_equal 90, visit.schengen_overstay_days
    assert_equal 124, visit.trip_overstay[:total]
  end
end
