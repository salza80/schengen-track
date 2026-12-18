require 'test_helper'
require 'csv'

class VisaTrackingTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    sign_in users(:Sally)
    @person = people(:sally_person)
    @person.update!(passport_category: PassportCategory.resolve('IN'))
    @person.visits.delete_all
    @person.visas.delete_all
    france = countries(:Germany).dup
    france.update!(country_code: 'FR', name: 'France')
    @start = Date.new(2026, 9, 1)
    @trip = @person.visits.create!(country: france, entry_date: @start, exit_date: @start + 59)
    travel_to @trip.exit_date.noon
  end

  test 'only a missing visa in the displayed year links the legend to this traveller' do
    target = edit_person_path(@person, locale: :en, anchor: 'person_visa_tracking_enabled')
    selector = "a[href='#{target}']"
    get private_days_path(locale: :en, year: 2026)
    assert_select ".legend-item #{selector}:not([target])", count: 1
    assert_select ".calendar-legend-mobile #{selector}:not([target])", count: 1
    get private_days_path(locale: :en, year: 2027)
    assert_select selector, count: 0
    @person.update!(visa_tracking_enabled: false)
    get private_days_path(locale: :en, year: 2026)
    assert_select selector, count: 0
    @person.update!(visa_tracking_enabled: true)
    visa(0, 90).update!(no_entries: 1)
    @person.visits.create!(country: @trip.country, entry_date: @start + 64, exit_date: @start + 65)
    get private_days_path(locale: :en, year: 2026)
    assert_select '.day-cell.visa-warning', count: 2
    assert_select selector, count: 0
  end

  test 'an internal transfer after a visa change does not consume an entry on the new visa' do
    visa(0, 4).update!(no_entries: 1)
    second = visa(5, 29)
    second.update!(no_entries: 1)
    @trip.update!(exit_date: @start + 6)
    transfer = @person.visits.create!(country: countries(:Germany), entry_date: @start + 6, exit_date: @start + 9)
    @person.visits.create!(country: countries(:Australia), entry_date: @start + 9, exit_date: @start + 11)
    back = @person.visits.create!(country: @trip.country, entry_date: @start + 11, exit_date: @start + 15)
    assert_equal 0, transfer.visa_entry_count
    assert_equal 1, back.visa_entry_count
    get private_visits_path(locale: :en)
    assert_select '.trip-row .visa-warning', count: 0
    get private_visits_path(locale: :en, format: :csv)
    rows = CSV.parse(response.body, headers: true)
    assert_equal ['1', '0', nil, '1'], rows['Entries Used']
    assert_equal ['1', '1', nil, '1'], rows['Entries Allowed']
    assert_equal ['Yes', 'Yes', nil, 'Yes'], rows['Visa Recorded on Entry']
    assert_nil rows[2]['Days Outside Visa Dates']
    assert_equal '75', rows[-1]['Days Remaining']
    get private_days_path(locale: :en, year: 2026)
    assert_select '.day-cell.visa-warning', count: 0
    assert_select '.day-cell[data-date="2026-09-07"] .day-visa-count strong', text: '0'
    assert_select '.day-cell[data-date="2026-09-12"] .day-visa-count strong', text: '1'
    get max_stay_info_visits_path(locale: :en, format: :json),
        params: { date: back.entry_date, exit_date: back.exit_date, country_code: 'FR', visit_id: back.id }
    assert_equal 'Entries: 1/1', response.parsed_body.dig('entry_info', 'visa_entries')
    second.update!(start_date: @start + 6)
    assert_equal 1, @trip.visa_date_overstay_days
    @person.visas.where.not(id: second.id).delete_all
    assert_equal 6, @trip.visa_date_overstay_days
    assert_equal 0, transfer.visa_entry_count
    assert_equal 1, back.visa_entry_count
  end

  test 'entry limits must be whole nonnegative numbers on creation and update' do
    [-1, '1.5', 'many'].each do |value|
      post visas_path(locale: :en, format: :json), params: { visa: { start_date: @start, end_date: @start + 10, no_entries: value } }
      assert_response :unprocessable_entity
      assert response.parsed_body.key?('no_entries')
    end
    assert_empty @person.visas
    record = visa(0, 59)
    patch visa_path(record, locale: :en, format: :json), params: { visa: { no_entries: -1 } }
    assert_response :unprocessable_entity
    assert_equal 0, record.reload.no_entries
    assert_equal %w[1 Unlimited], export.fields('Entries Used', 'Entries Allowed')
  end

  test 'legacy invalid entry limits retain date coverage without a fabricated entry warning' do
    record = visa(0, 59)
    record.update_column(:no_entries, -1)
    assert_equal ['Yes', nil, nil], export.fields('Visa Recorded on Entry', 'Entries Used', 'Entries Allowed')
    assert_equal '0', export['Days Outside Visa Dates']
    refute preview.fetch('entry_info').key?('visa_entries')
    get private_days_path(locale: :en, year: 2026)
    assert_select '.day-cell.visa-warning', count: 0
    get private_visits_path(locale: :en)
    assert_select '.trip-row .visa-warning', count: 0
    assert_select '.trip-row', text: /of -1/, count: 0
    get private_visas_path(locale: :en)
    assert_select '.visa-entries', text: /Check entry limit/
  end

  test 'the visa page and form explain the duration limit in every language' do
    I18n.available_locales.each do |locale|
      note = I18n.t!('visas.duration_note', locale: locale)
      get private_visas_path(locale: locale)
      assert_select '.visa-duration-note', text: note
      get new_visa_path(locale: locale, format: :json)
      assert_includes response.parsed_body.fetch('html'), ERB::Util.html_escape(note)
    end
  end

  test 'visa tracking status and settings link are shown on desktop and mobile in both states' do
    [true, false].each do |tracking|
      @person.update!(visa_tracking_enabled: tracking)
      I18n.available_locales.each do |locale|
        get private_visas_path(locale: locale)
        assert_response :success
        label = I18n.t!(tracking ? 'visas.tracking_on' : 'visas.tracking_off', locale: locale)
        target = edit_person_path(@person, locale: locale, return_to: 'visas', anchor: 'person_visa_tracking_enabled')
        assert_select '.visa-tracking-status', count: 1 do
          assert_select 'strong', text: I18n.t!('visas.tracking_label', locale: locale)
          badge_theme = tracking ? 'bg-success-subtle' : 'bg-body-secondary'
          assert_select "span.badge.rounded-pill.#{badge_theme}", text: label
          assert_select 'a[href=?]:not([target])', target, text: I18n.t!('common.traveler_settings', locale: locale)
        end
      end
    end
  end

  test 'missing records cannot establish visa overstay or an exceeded entry limit' do
    assert_equal ['No', nil, nil, nil], export.fields('Visa Recorded on Entry', 'Entries Used', 'Entries Allowed', 'Days Outside Visa Dates')
    refute @trip.visa_entry_overstay?
    check_coverage(nil, 'No visa saved')
  end

  test 'consecutive visas cover the trip and a one-day gap only counts once' do
    visa(0, 29)
    second = visa(30, 59)
    assert_equal '0', export['Days Outside Visa Dates']
    check_coverage(0, nil)
    second.update!(start_date: @start + 31)
    assert_equal %w[2026-10-01 2026-10-01], preview.fetch('entry_info').values_at('visa_start', 'visa_end')
    check_coverage(1, 'Outside saved visa dates')
  end

  test 'CSV returns whole days outside recorded dates' do
    visa(0, 44)
    assert_equal '15', export['Days Outside Visa Dates']
    check_coverage(15, 'Outside saved visa dates')
  end

  test 'unset follows passport and hidden tracking is inactive even with an explicit choice' do
    other = @person.user.people.create!(first_name: 'Other', passport_category: PassportCategory.resolve('UA'))
    assert @person.visa_tracking?
    change('UA')
    assert_nil @person.visa_tracking_enabled
    refute @person.visa_tracking?
    change('UA', '1')
    assert @person.visa_tracking?
    refute other.reload.visa_tracking?
    %w[US DE].each do |code|
      change(code, '0')
      refute @person.visa_tracking?
      assert @person.visa_tracking_enabled
      get new_visa_path(locale: :en, format: :json)
      assert_response :forbidden
    end
    change('UA')
    assert @person.visa_tracking?
    patch my_details_path(locale: :en), params: { user: { visa_tracking_enabled: '0' } }
    assert_response :redirect
    change('US')
    change('IN')
    assert_equal false, @person.visa_tracking_enabled
    refute @person.visa_tracking?
  end

  test 'tracking off keeps visas separate from checks and links to this traveller in every locale' do
    @person.update!(passport_category: PassportCategory.resolve('CN'), visa_tracking_enabled: false)
    I18n.available_locales.each do |locale|
      get private_visits_path(locale: locale)
      assert_select '[data-planner-switch=visas]'
      assert_select '.visa-guidance', count: 0
      get private_visas_path(locale: locale)
      assert_response :success
      assert_select '.visa-tracking-status .badge', text: I18n.t!('visas.tracking_off', locale: locale)
      assert_select '.visa-guidance', text: /#{Regexp.escape(I18n.t!('passports.required', locale: locale))}/
      target = edit_person_path(@person, locale: locale, return_to: 'visas', anchor: 'person_visa_tracking_enabled')
      assert_select '.visa-tracking-status a[href=?]:not([target])', target
      assert_select '.visa-guidance a[href=?][target="_blank"][rel="noopener noreferrer"]', PassportCatalog.official_guidance_url,
                    text: I18n.t!('visas.verify_rules', locale: locale)
      assert_select '.visa-duration-note, .planner-lead', count: 0
      assert_select '[data-action=add-visa]', count: 1
    end
    post visas_path(locale: :en, format: :json), params: { visa: { start_date: @start, end_date: @start + 2, no_entries: 1 } }
    assert_response :created
    refute @person.reload.visa_tracking?
    get private_visas_path(locale: :en)
    assert_select '.visa-row', count: 1
    assert_select '.alert-info.visa-guidance', count: 2
    assert_select '.visa-dates .trip-meta-note', text: 'Validity period · 3 days'
    assert_select '#visas caption', text: 'Saved Schengen visas'
    assert_select '[data-action=add-visa]', count: 1
    assert_select '.visa-duration-note', count: 0
    refute preview.fetch('entry_info').key?('visa_status')
    get private_days_path(locale: :en, year: 2026)
    assert_select '.day-cell.visa-warning, .day-visa-count, .visa-guidance', count: 0
  end

  test 'conditional tracking permits storing visas without checking them' do
    change('UA')
    attrs = { start_date: @start, end_date: @trip.exit_date, no_entries: 0 }
    post visas_path(locale: :en, format: :json), params: { visa: attrs }
    assert_response :created
    refute @person.reload.visa_tracking?
    record = @person.visas.sole
    change('UA', '0')
    get private_visas_path(locale: :en)
    assert_response :success
    patch visa_path(record, locale: :en, format: :json), params: { visa: { end_date: @start + 58 } }
    assert_response :success
    change('UA', '1')
    assert_equal '1', export['Days Outside Visa Dates']
    change('UA', '0')
    delete visa_path(record, locale: :en, format: :json)
    assert_response :no_content
    get private_visas_path(locale: :en)
    assert_response :success
    assert_select '[data-action=add-visa]'
    assert_select '.visa-guidance a[href="/en/about/Ukrainian"][target="_blank"]'
    assert_select '.visa-guidance', text: /Visa-free if conditions are met/
  end

  test 'conditional guidance appears only on visas beneath the list on mobile' do
    change('UA')

    get private_visits_path(locale: :en)
    assert_response :success
    assert_select '.passport-notice, .visa-guidance', count: 0

    get private_days_path(locale: :en, year: 2026)
    assert_response :success
    assert_select '.passport-notice, .visa-guidance', count: 0

    get private_visas_path(locale: :en)
    assert_response :success
    assert_select '.visa-guidance', text: /Visa-free if conditions are met/
    assert_select '.calendar-status-card', count: 1
    assert_select '.visa-tracking-status + .visa-guidance.d-none.d-lg-block + .visa-list-section', count: 1
    assert_select '.visa-list-section + .alert-info.visa-guidance.d-lg-none', text: /Visa-free if conditions are met/
    assert_select '.visa-guidance.d-lg-none a[href=?][target="_blank"]', PassportCatalog.official_guidance_url
    assert_select '.visa-guidance .visa-tracking-status', count: 0
    assert_select '.alert-info.visa-guidance', count: 2 do |guidance|
      assert_equal guidance.first.inner_html, guidance.last.inner_html
    end

    visa(0, 59)
    get private_visas_path(locale: :en)
    assert_response :success
    assert_select '.visa-list-section .visa-row', count: 1
    assert_select '.visa-list-section + .alert-info.visa-guidance.d-lg-none', count: 1
  end

  test 'a same-day internal transfer before departure uses only one entry everywhere' do
    visa(0, 59).update!(no_entries: 1)
    date = @start + 2
    @trip.update!(exit_date: date)
    @person.visits.create!(country: countries(:Australia), entry_date: date, exit_date: date + 2)
    transfer = @person.visits.create!(country: countries(:Germany), entry_date: date, exit_date: date)
    assert_equal 1, transfer.visa_entry_count
    get private_visits_path(locale: :en)
    assert_select '.trip-row .visa-warning', count: 0
    get private_visits_path(locale: :en, format: :csv)
    rows = CSV.parse(response.body, headers: true)
    assert_equal %w[1 1], rows.find { |row| row['Country'] == 'Germany' }.fields('Entries Used', 'Entries Allowed')
    get private_days_path(locale: :en, year: 2026)
    assert_select ".day-cell[data-date='#{date}'] .day-visa-count strong", text: '1'
    get max_stay_info_visits_path(locale: :en, format: :json),
        params: { date: date, exit_date: date, country_code: 'DE', visit_id: transfer.id }
    assert_equal false, response.parsed_body.dig('entry_info', 'visa_entries_exceeded')
    assert_equal 'Entries: 1/1', response.parsed_body.dig('entry_info', 'visa_entries')
  end

  test 'an outside stop between adjacent days counts as another entry in both timelines' do
    record = visa(0, 59)
    record.update!(no_entries: 1)
    @trip.update!(exit_date: @start + 2)
    @person.visits.create!(country: countries(:USA), entry_date: @start + 2, exit_date: @start + 3)
    last = @person.visits.create!(country: @trip.country, entry_date: @start + 3, exit_date: @start + 4)
    history = Schengen::VisaHistory.new(@person)
    assert_equal 2, history.entry_count_for(last)
    assert_equal 2, history.entry_count_on(last.entry_date, record)
  end

  test 'settings retain the submitted choice while the account name is corrected' do
    patch my_details_path(locale: :en), params: { user: { first_name: ' ', passport_code: 'UA', visa_tracking_enabled: '1' } }
    assert_response :unprocessable_entity
    assert_select '#user_passport_code option[selected][value=UA]'
    assert_select '[data-tracking-control] input[type=hidden][value="1"]:not([disabled])'
    assert_nil @person.reload.visa_tracking_enabled
  end

  test 'claims retain the guest preference without changing the account holder' do
    source = User.create!(guest: true, first_name: 'Guest', last_name: 'Test', password: 'pass123456', email: 'tracking@example.org')
    guest = source.people.first || source.ensure_primary_person
    guest.update!(passport_category: PassportCategory.resolve('IN'), visa_tracking_enabled: false)
    record = guest.visas.create!(visa_type: 'S', no_entries: 1, start_date: @start, end_date: @start + 10)
    record.update_column(:no_entries, -1)
    result = AgentCalculations::Claim.new(token: source.signed_id(purpose: :agent_calculation),
                                          guest: nil, account: @person.user).call
    assert_equal false, result.person.reload.visa_tracking_enabled
    copied = result.person.visas.sole
    assert_nil copied.entry_limit
    refute copied.update(no_entries: -2)
    assert copied.update(no_entries: 1)
    assert @person.reload.visa_tracking?
  end

  test '91 counted days remain an overstay with tracking enabled or disabled' do
    @trip.update!(exit_date: @start + 90)
    travel_to @trip.exit_date.noon
    [true, false].each do |enabled|
      @person.update!(visa_tracking_enabled: enabled)
      assert_equal '1', export['Days Over Limit']
      get private_visits_path(locale: :en)
      assert_select '.trip-row .is-overstay'
      assert_select '.trip-row .visa-warning', count: enabled ? 1 : 0
    end
  end

  private

  def change(code, choice = nil)
    patch person_path(@person, locale: :en), params: { person: { passport_code: code, visa_tracking_enabled: choice }.compact }
    assert_response :redirect
    @person.reload
  end

  def visa(first, last)
    @person.visas.create!(visa_type: 'S', no_entries: 0, start_date: @start + first, end_date: @start + last)
  end

  def export
    get private_visits_path(locale: :en, format: :csv)
    assert_response :success
    CSV.parse(response.body, headers: true).sole
  end

  def preview
    get max_stay_info_visits_path(locale: :en, format: :json),
        params: { date: @start, exit_date: @trip.exit_date, country_code: 'FR', visit_id: @trip.id }
    assert_response :success
    response.parsed_body
  end

  def check_balance
    get people_path(locale: :en)
    assert_select '.status-info strong.h4', text: '60'
    assert_select '.status-info strong', text: '30'
    options = css_select('.next-entry-item').map(&:text)
    assert_not_empty options
    options
  end

  def check_coverage(count, warning)
    options = check_balance
    row = export
    assert_equal ['30', '0'], row.fields('Days Remaining', 'Days Over Limit')
    assert_equal 'Within limit', row['90/180 Status at Departure']
    assert_equal [count&.to_s], row.fields('Days Outside Visa Dates')
    get private_visits_path(locale: :en)
    assert_select '.trip-row .visa-warning', count: warning ? 1 : 0
    assert_select '.trip-row .visa-warning', text: warning if warning
    get private_days_path(locale: :en, year: 2026)
    assert_select '.day-cell[data-visa-missing]', count: count || 60
    result = preview
    assert_equal [count], [result.dig('entry_info', 'visa_days_outside')]
    assert_equal warning, result.dig('entry_info', 'visa_status') if warning
    @person.update!(visa_tracking_enabled: false)
    assert_equal options, check_balance
    disabled_row = export
    assert_equal ['30', '0'], disabled_row.fields('Days Remaining', 'Days Over Limit')
    assert_empty disabled_row.headers & ['Visa Recorded on Entry', 'Entries Used', 'Entries Allowed', 'Days Outside Visa Dates']
    get private_visits_path(locale: :en)
    assert_select '.trip-row .visa-warning', count: 0
    get private_days_path(locale: :en, year: 2026)
    assert_select '.day-cell[data-visa-missing]', count: 0
    disabled = preview
    refute disabled.fetch('entry_info').key?('visa_status')
    assert_equal result.values_at('max_days', 'departure_info'), disabled.values_at('max_days', 'departure_info')
    @person.update!(visa_tracking_enabled: nil)
  end
end
