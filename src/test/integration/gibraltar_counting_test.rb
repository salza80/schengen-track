require 'test_helper'

class GibraltarCountingTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @person = people(:sally_person)
    @person.visits.delete_all
    @person.update!(passport_category: PassportCategory.resolve('GB'))
    @gibraltar = Country.create!(country_code: 'GI', name: 'Gibraltar', continent: countries(:Germany).continent,
                                 EU_member_state: false)
    @spain = Country.create!(country_code: 'ES', name: 'Spain', continent: countries(:Germany).continent,
                              EU_member_state: true, schengen_start_date: Date.new(1995, 3, 26))
    @cutoff = Date.new(2026, 7, 15)
    sign_in users(:Sally)
  end

  test 'the provisional date is inclusive and membership does not change' do
    [[@cutoff - 1, @cutoff - 1, 0], [@cutoff, @cutoff, 1], [@cutoff - 1, @cutoff + 1, 2]].each do |arrival, departure, count|
      visit = @person.visits.build(country: @gibraltar, entry_date: arrival, exit_date: departure)
      assert_equal count, visit.schengen_duration
      assert_equal count.positive?, @gibraltar.counts_toward_90_180?(departure)
      assert_nil visit.schengen_membership_entry_date
      refute @gibraltar.schengen?(departure)
    end
    get max_stay_info_visits_path(locale: :en, format: :json),
        params: { country_code: 'GI', date: '2026-07-14', exit_date: '2026-07-16' }
    assert_response :success
    assert_equal '2026-07-15', response.parsed_body.dig('entry_info', 'counted_from_iso')
    assert_equal 'Days used: 2/90', response.parsed_body.dig('departure_info', 'days_used')
  end

  test 'preview, saved Trips and Calendar report the 91st day' do
    @person.visits.create!(country: @spain, entry_date: '2026-08-01', exit_date: '2026-10-29')
    get max_stay_info_visits_path(locale: :en, format: :json),
        params: { country_code: 'GI', date: '2026-10-30', exit_date: '2026-10-30' }
    assert_response :success
    refute response.parsed_body['outside_schengen']
    assert response.parsed_body['gibraltar_guidance']
    assert_equal 'Days used: 91/90', response.parsed_body.dig('departure_info', 'days_used')

    trip = @person.visits.create!(country: @gibraltar, entry_date: '2026-10-30', exit_date: '2026-10-30')
    decorated = Schengen::Calculator.new(@person).find_visit(trip.id)
    assert_equal 91, decorated.schengen_days
    assert_equal 1, decorated.schengen_overstay_days
    calendar = Schengen::Days::Calculator.new(@person)
    assert_equal 91, calendar.find_by_date(trip.exit_date).schengen_days_count
    assert_equal 1, calendar.total_overstay_days

    get private_visits_path(locale: :en)
    assert_response :success
    assert_select '.trip-meta-note', text: /Counts toward 90\/180/
    assert_select 'a[href=?]', Country::GIBRALTAR_GUIDANCE_URL

    get private_visits_path(locale: :en, format: :csv)
    assert_response :success
    row = CSV.parse(response.body, headers: true).find { |record| record['Country'] == 'Gibraltar' }
    assert_equal ['91', '0', '1', 'Over limit'], row.values_at('Schengen Days Used', 'Days Remaining',
                                                             'Days Over Limit', '90/180 Status at Departure')
  end

  test 'a shared Spain and Gibraltar date counts once and rolls out after 180 days' do
    @person.visits.create!(country: @spain, entry_date: @cutoff, exit_date: @cutoff + 1)
    @person.visits.create!(country: @gibraltar, entry_date: @cutoff + 1, exit_date: @cutoff + 1)
    calc = Schengen::Days::Calculator.new(@person)
    assert_equal 2, calc.total_schengen_days
    assert_equal 2, calc.find_by_date(@cutoff + 179).schengen_days_count
    assert_equal 1, calc.find_by_date(@cutoff + 180).schengen_days_count
    assert_equal 0, calc.find_by_date(@cutoff + 181).schengen_days_count
  end

  test 'ordinary short-stay passports share the rule but free movement does not use the allowance' do
    @person.visits.create!(country: countries(:Australia), entry_date: @cutoff - 2, exit_date: @cutoff - 2)
    @person.visits.create!(country: @gibraltar, entry_date: @cutoff, exit_date: @cutoff)
    %w[GB CA IN].each do |code|
      @person.update!(passport_category: PassportCategory.resolve(code))
      calendar = Schengen::Days::Calculator.new(@person)
      assert_equal 1, calendar.total_schengen_days, code
      assert_equal 0, calendar.find_by_date(@cutoff - 2).schengen_days_count
      assert_equal 1, calendar.find_by_date(@cutoff).schengen_days_count
    end

    @person.update!(passport_category: PassportCategory.resolve('DE'))
    calendar = Schengen::Days::Calculator.new(@person)
    assert_equal 0, calendar.total_schengen_days
    assert_nil calendar.maximum_stay_from(@cutoff)
  end

  test 'including Gibraltar in the day count does not enable its visa checks' do
    @person.update!(passport_category: PassportCategory.resolve('IN'))
    assert @person.visa_tracking?
    trip = @person.visits.create!(country: @gibraltar, entry_date: @cutoff, exit_date: @cutoff)
    get max_stay_info_visits_path(locale: :en, format: :json),
        params: { country_code: 'GI', date: @cutoff.iso8601, exit_date: @cutoff.iso8601, visit_id: trip.id }
    assert_response :success
    assert_equal 'Days used: 1/90', response.parsed_body.dig('departure_info', 'days_used')
    assert_nil response.parsed_body.dig('entry_info', 'visa_status')
    refute Schengen::Days::Calculator.new(@person).find_by_date(@cutoff).visa_warning?
    assert_equal 0, trip.visa_entry_count

    travel_to @cutoff do
      get private_days_path(locale: :en)
      assert_response :success
      assert_select '.mobile-status-title .text-bg-warning', count: 0
    end
  end

  test 'the Calendar checks a Schengen arrival after a same-day Gibraltar stop' do
    @person.update!(passport_category: PassportCategory.resolve('IN'))
    @person.visas.delete_all
    @person.visits.create!(country: @gibraltar, entry_date: @cutoff, exit_date: @cutoff)
    @person.visits.create!(country: @spain, entry_date: @cutoff, exit_date: @cutoff + 1)

    calendar = Schengen::Days::Calculator.new(@person)
    shared_day = calendar.find_by_date(@cutoff)
    assert_equal 1, shared_day.schengen_days_count
    assert shared_day.schengen_member_day?
    assert_equal @spain, shared_day.entered_country
    assert_equal @gibraltar, shared_day.exited_country
    assert shared_day.visa_warning?
    assert_equal 2, calendar.total_schengen_days

    travel_to @cutoff do
      get private_days_path(locale: :en)
      assert_response :success
      assert_select '.mobile-status-title .text-bg-warning', text: /#{I18n.t('days.tooltip.no_visa', locale: :en)}/
    end
  end
end
