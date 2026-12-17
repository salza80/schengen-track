require 'test_helper'
require 'csv'

class PassportGuidanceTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @person = people(:sally_person)
    @person.visits.delete_all
    @person.visas.delete_all
    @france = countries(:Germany).dup
    @france.update!(name: 'France', country_code: 'FR')
    @entry = Date.new(2026, 9, 1)
  end

  test 'missing and expired visas warn separately from a covering visa and never change the exported balance' do
    sign_in users(:Sally)
    @person.update!(passport_category: PassportCategory.resolve('IN'))
    visit = @person.visits.create!(country: @france, entry_date: @entry, exit_date: @entry + 59)
    [60, 90, 91].each do |length|
      visit.update!(exit_date: @entry + length - 1)
      travel_to visit.exit_date.noon do
        [nil, @entry + 10, visit.exit_date].each do |expiry|
          @person.visas.delete_all
          if expiry
            @person.visas.create!(visa_type: 'S', start_date: @entry, end_date: expiry, no_entries: 0)
          end
          remaining = [90 - length, 0].max
          trip = Schengen::Calculator.new(@person.reload).visits.sole
          assert_equal remaining, trip.schengen_days_remaining
          assert_equal (expiry.present? && expiry != visit.exit_date), trip.visa_overstay?
          row = exported_trip
          assert_equal remaining.to_s, row['Days Remaining']
          assert_equal [length - 90, 0].max.to_s, row['Days Over Limit']
          [private_days_path(locale: :en), private_visits_path(locale: :en)].each do |path|
            get path
            assert_response :success
            assert_select '.mobile-status-metrics .mobile-metric:first-child strong', text: length.to_s
            assert_select '.mobile-status-metrics .mobile-metric:last-child strong', text: remaining.to_s
            assert_select '.calendar-status-card .visa-status-info', count: expiry == visit.exit_date ? 0 : 1
          end
        end
      end
    end
  end

  test 'switching away from free movement restores the underlying balance on the same saved trip' do
    sign_in users(:Sally)
    visit = @person.visits.create!(country: @france, entry_date: @entry, exit_date: @entry + 59)
    %w[DE DK-GL].each do |code|
      @person.update!(passport_category: PassportCategory.resolve(code))
      assert_nil Schengen::Calculator.new(@person.reload).visits.sole.schengen_days_remaining
      row = exported_trip
      assert_equal '60', row['Trip Days']
      assert_equal ['Country', 'Entry Date', 'Exit Date', 'Trip Days'], row.headers
      get max_stay_info_visits_path(locale: :en, format: :json),
          params: { date: @entry, exit_date: visit.exit_date, country_code: 'FR', visit_id: visit.id }
      assert_response :success
      assert_nil response.parsed_body['departure_info']
      assert_nil response.parsed_body['max_days']
    end
    %w[US GB-BOTC UA DK-FO].each do |code|
      @person.update!(passport_category: PassportCategory.resolve(code))
      assert_equal '30', exported_trip['Days Remaining']
    end
    assert_equal [@entry, @entry + 59], [visit.reload.entry_date, visit.exit_date]
  end

  test 'the API does not invent an allowance or an overstay for free movement' do
    %w[DE DK-GL].each do |code|
      result = calculate(code, 91)
      assert_equal 'not_applicable', result['status']
      %w[days_used days_remaining overstay overstay_days peak_window_excess_days next_entry_date].each do |field|
        assert_nil result.fetch(field), field
      end
      assert_match(/does not apply/, result['summary'])
      assert_equal 91, result.dig('trips', 0, 'days')
    end
  end

  test 'API balances are independent of visa coverage and distinguish maximum stay from exit balance' do
    [60, 90, 91, 214].each do |length|
      [[], [{ start_date: @entry, end_date: @entry + length, no_entries: 0 }]].each do |visas|
        result = calculate('IN', length, visas)
        assert_equal [length, 180].min, result['days_used']
        assert_equal [90 - length, 0].max, result['days_remaining']
        assert_equal (length > 90), result['overstay']
        assert_equal [length - 90, 0].max, result['overstay_days']
        assert_equal (length - 90).clamp(0, 90), result['peak_window_excess_days']
      end
    end
    post api_v1_calculations_path, as: :json, params: {
      user: { passport: 'US' }, trips: [@entry - 179, @entry].map { |d| { country_code: 'FR', entry_date: d, exit_date: d } }
    }
    assert_response :created
    assert_equal [2, 88], response.parsed_body.values_at('days_used', 'days_remaining')
  end

  test 'the API separates total overstay dates from peak excess and the final balance' do
    @entry = Date.new(2026, 1, 1)
    result = calculate('US', 214)
    assert_equal '2026-08-02', result['reference_date']
    assert_equal [124, 90, 180, 0], result.values_at('overstay_days', 'peak_window_excess_days', 'days_used', 'days_remaining')
    assert_includes result['summary'], '124 days over the limit'
    assert_includes result['user_message'], '90 days in a single 180-day window'
    assert_includes result['user_message'], '0 days remaining'
  end

  test 'the API counts a shared overstay date once and excludes unoccupied days between trips' do
    first = { country_code: 'FR', entry_date: @entry, exit_date: @entry + 90 }
    [[90, 2, 3, 3, 93], [271, 90, 2, 1, 91], [271, 1, 1, 1, 2]].each do |offset, duration, total, peak, used|
      arrival = @entry + offset
      second = { country_code: 'DE', entry_date: arrival, exit_date: arrival + duration }
      post api_v1_calculations_path, as: :json, params: { user: { passport: 'US' }, trips: [first, second] }
      assert_response :created
      result = response.parsed_body
      assert_equal [total, peak, used, [90 - used, 0].max],
                   result.values_at('overstay_days', 'peak_window_excess_days', 'days_used', 'days_remaining')
    end
  end

  test 'the Guide and API show ordered active conditions and always link to official guidance' do
    travel_to Time.zone.local(2027, 2, 28, 23, 45) do
      { 'GE' => %w[biometric georgia_official], 'UA' => %w[biometric], 'TW' => %w[identity_number],
        'MO' => %w[macao], 'HK' => %w[hong_kong], 'DK-FO' => [] }.each do |code, ids|
        guidance = calculate(code, 1).fetch('passport_guidance')
        assert_equal 'conditional', guidance['requirement']
        assert_equal ids, guidance['conditions'].pluck('id')
        assert_equal 2, guidance['conditions'].pluck('url').uniq.size if code == 'GE'
        get URI(guidance.fetch('guide_url')).request_uri
        assert_response :success
        assert_select '.passport-conditions li', count: ids.size
        assert_select '.passport-verification a[href=?]', guidance.fetch('official_url')
        assert_select '.guide-hero-lead', text: 'Conditions apply'
        guidance['conditions'].each do |note|
          assert_select '.passport-conditions li', text: /#{Regexp.escape(note.fetch('text'))}/, count: 1 do
            assert_select 'a[href=?]', note.fetch('url')
          end
        end
        assert_includes response.headers['Cache-Control'], 's-maxage=900' if code == 'GE'
      end
    end
    travel_to Time.zone.local(2027, 3, 1) do
      guidance = calculate('GE', 1).fetch('passport_guidance')
      assert_equal ['biometric'], guidance['conditions'].pluck('id')
      get URI(guidance['guide_url']).request_uri
      assert_select '.passport-conditions li', count: 1
      refute_includes response.body, I18n.t('passports.notes.georgia_official')
    end
  end

  test 'place-only codes cannot identify a traveller and passport-only codes cannot identify a trip' do
    guam = countries(:Australia).dup
    guam.update!(country_code: 'GU', name: 'Guam')
    payload = { user: { passport: 'GB-BOTC' }, trips: [{ country_code: 'GU', entry_date: @entry, exit_date: @entry }] }
    post api_v1_calculations_path, params: payload, as: :json
    assert_response :created
    assert_equal 'visa_free', response.parsed_body.dig('passport_guidance', 'requirement')
    assert_equal 0, response.parsed_body['days_used']
    assert_no_difference('User.count') do
      payload[:user][:passport] = 'GU'
      post api_v1_calculations_path, params: payload, as: :json
      assert_response :unprocessable_entity
      assert_equal 'user.passport', response.parsed_body.dig('errors', 0, 'field')
      assert_includes response.parsed_body.dig('errors', 0, 'message'), 'list_supported_passports'
      payload[:user][:passport] = 'US'
      payload[:trips].first[:country_code] = 'GB-BOTC'
      post api_v1_calculations_path, params: payload, as: :json
      assert_response :unprocessable_entity
      assert_equal 'trips[0].country_code', response.parsed_body.dig('errors', 0, 'field')
      assert_includes response.parsed_body.dig('errors', 0, 'message'), 'list_supported_countries'
    end
  end

  test 'status shows the exit balance even when a day expires tomorrow' do
    sign_in users(:Sally)
    @person.update!(passport_category: PassportCategory.resolve('US'))
    [@entry - 179, @entry].each do |date|
      @person.visits.create!(country: @france, entry_date: date, exit_date: date)
    end
    travel_to @entry.noon do
      [private_days_path(locale: :en), private_visits_path(locale: :en)].each do |path|
        get path
        assert_response :success
        assert_select '.mobile-status-metrics .mobile-metric:last-child strong', text: '88'
        assert_select '.calendar-sidebar-status .status-info strong', text: '88'
      end
      get max_stay_info_visits_path(locale: :en, format: :json), params: { date: @entry + 1, country_code: 'FR' }
      assert_response :success
      assert_equal 89, response.parsed_body.fetch('max_days')
    end
  end

  test 'changing passport removes a single-entry warning without changing the balance' do
    sign_in users(:Sally)
    @person.visas.create!(visa_type: 'S', start_date: @entry, end_date: @entry + 10, no_entries: 1)
    [@entry, @entry + 3].each do |date|
      @person.visits.create!(country: @france, entry_date: date, exit_date: date)
    end
    travel_to (@entry + 3).noon do
      %w[IN US].each do |code|
        @person.update!(passport_category: PassportCategory.resolve(code))
        get private_visits_path(locale: :en)
        assert_response :success
        assert_select '.mobile-status-metrics .mobile-metric:last-child strong', text: '88'
        assert_select '.calendar-sidebar-status:not(.d-none) small', text: '2/1', count: code == 'IN' ? 1 : 0
        assert_select '.calendar-status-card .visa-status-info', count: code == 'IN' ? 1 : 0
      end
    end
  end

  %i[guest account].each do |target|
    [{}, { visa_tracking_enabled: false }, { visa_tracking_enabled: true }].each do |options|
      test "API tracking #{options.fetch(:visa_tracking_enabled, :omitted)} survives a #{target} claim independently of visa records" do
        enabled = options.fetch(:visa_tracking_enabled, false)
        visas = enabled ? [] : [{ start_date: @entry, end_date: @entry + 59, no_entries: 1 }]
        body = calculate('IN', 60, visas, **options)
        assert_equal enabled, body.fetch('person').fetch('visa_tracking_enabled')
        assert_equal 'visa_required', body.dig('passport_guidance', 'requirement')
        assert_includes body.fetch('user_message'), 'visa is generally required'
        assert_equal [60, 30], body.values_at('days_used', 'days_remaining')

        sign_in users(:Sally) if target == :account
        post claim_calculation_path, params: { token: body.fetch('calculation_id') }
        assert_response :see_other
        owner = target == :account ? users(:Sally) : User.find(session[:guest_user_id])
        traveller = owner.people.find(session[:current_person_id])
        assert_equal enabled, traveller.visa_tracking_enabled
        assert_equal enabled, traveller.visa_tracking?
        assert_equal visas.size, traveller.visas.count
      end
    end

    test "BOTC calculation can be claimed once into a #{target} with the same trip and balance" do
      body = calculate('GB-BOTC', 60)
      assert_equal 'GB-BOTC', body.dig('person', 'passport')
      assert_equal [60, 30], body.values_at('days_used', 'days_remaining')
      sign_in users(:Sally) if target == :account
      path = URI.parse(body.fetch('claim_url')).path
      get path
      assert_response :success
      post claim_calculation_path, params: { token: body.fetch('calculation_id') }
      assert_response :see_other
      owner = target == :account ? users(:Sally) : User.find(session[:guest_user_id])
      traveller = owner.people.find(session[:current_person_id])
      assert_equal 'GB-BOTC', traveller.passport_category.code
      trip = traveller.visits.sole
      assert_equal ['FR', @entry, @entry + 59], [trip.country.country_code, trip.entry_date, trip.exit_date]
      day = Schengen::Days::Calculator.new(traveller).calculated_days.find { |d| d.the_date == trip.exit_date }
      assert_equal body['days_used'], day.schengen_days_count
      get path
      assert_redirected_to root_path(locale: :en)
    end
  end

  private

  def exported_trip
    get private_visits_path(locale: :en, format: :csv)
    assert_response :success
    CSV.parse(response.body, headers: true).sole
  end

  def calculate(code, length, visas = [], **options)
    post api_v1_calculations_path, as: :json, params: {
      user: { passport: code, **options }, visas: visas,
      trips: [{ country_code: 'FR', entry_date: @entry, exit_date: @entry + length - 1 }]
    }
    assert_response :created
    response.parsed_body
  end
end
