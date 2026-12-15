require 'test_helper'

class SchengenAccessionTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    sign_in users(:Sally)
    @person = people(:sally_person)
    @person.visits.delete_all
    @person.visas.delete_all
    @start = Date.new(2024, 3, 31)
    @country = countries(:Germany)
    @country.update!(name: 'Romania', country_code: 'RO', schengen_start_date: @start)
  end

  test 'limited visa preview counts the proposed entry once and replaces an edited trip' do
    @person.update!(passport_category: PassportCategory.resolve('IN'))
    @person.visas.create!(visa_type: 'S', no_entries: 1, start_date: @start, end_date: @start + 30)
    path = max_stay_info_visits_path(locale: :en, format: :json)
    params = { date: '2024-03-25', country_code: 'RO', exit_date: '2024-04-05' }
    get path, params: params
    assert_equal I18n.t('days.tooltip.entries', count: 1, total: 1), response.parsed_body.dig('entry_info', 'visa_entries')

    @person.visits.create!(country: @country, entry_date: @start - 6, exit_date: @start + 5)
    params.merge!(date: '2024-04-10', exit_date: '2024-04-11')
    get path, params: params
    info = response.parsed_body.fetch('entry_info')
    assert info['visa_entries_exceeded']
    assert_nil info['visa_status']
    assert_equal I18n.t('days.tooltip.entries_exceeded', count: 2, total: 1), info['visa_entries']
    second = @person.visits.create!(country: @country, entry_date: @start + 10, exit_date: @start + 11)
    assert Schengen::Calculator.new(@person).visits.last.visa_entry_overstay?

    get path, params: params.merge(visit_id: second.id, date: '2024-04-15', exit_date: '2024-04-16')
    assert_equal info['visa_entries'], response.parsed_body.dig('entry_info', 'visa_entries')

    get path, params: params.merge(visit_id: second.id, date: '2024-04-06')
    info = response.parsed_body.fetch('entry_info')
    assert_equal false, info['visa_entries_exceeded']
    assert_equal I18n.t('days.tooltip.entries', count: 1, total: 1), info['visa_entries']
  end

  test 'the last day determines whether a visit contains any Schengen days' do
    visit = Visit.new(country: @country, entry_date: @start - 6, exit_date: @start - 1)
    refute visit.schengen?
    assert_equal 0, visit.schengen_duration

    visit.exit_date = @start
    assert visit.schengen?
    assert_equal 1, visit.schengen_duration
    visit.entry_date = @start
    assert_equal 1, visit.schengen_duration
    visit.entry_date = @start + 1
    visit.exit_date = @start + 10
    assert_equal 10, visit.schengen_duration

    visit.country = countries(:Australia)
    refute visit.schengen?
    assert_equal 0, visit.schengen_duration
  end

  test 'preview, saved trip and calendar count only the portion from accession' do
    params = { date: '2024-03-25', country_code: 'RO', exit_date: '2024-04-05' }
    get max_stay_info_visits_path(locale: :en, format: :json), params: params.merge(exit_date: '2024-03-30')
    assert response.parsed_body['outside_schengen']
    get max_stay_info_visits_path(locale: :en, format: :json), params: params
    result = response.parsed_body
    refute result['outside_schengen']
    assert_equal 'Days used: 1/90', result.dig('entry_info', 'days_used')
    assert_equal 'In Schengen from March 31, 2024', result.dig('entry_info', 'counted_from')
    assert_equal 'Days used: 6/90', result.dig('departure_info', 'days_used')
    assert_equal 90, result['max_days']
    assert_equal '2024-06-28', result['exit_date_iso']

    trip = @person.visits.create!(country: @country, entry_date: @start - 6, exit_date: @start + 5)
    assert_equal 12, trip.no_days
    assert_equal 6, Schengen::Calculator.new(@person).visits.first.schengen_days
    get private_visits_path(locale: :en)
    assert_select '.trip-meta-note', text: /In Schengen from 31 Mar 2024/
    [@start - 1, @start].each do |date|
      get for_date_visits_path(locale: :en, format: :json), params: { date: date.iso8601 }
      assert_equal date == @start, response.parsed_body.first['schengen']
    end
  end

  test 'visa coverage and entry history start on the first counted day' do
    @person.update!(passport_category: PassportCategory.resolve('IN'))
    trip = @person.visits.create!(country: @country, entry_date: @start - 6, exit_date: @start + 5)
    assert_equal 6, trip.visa_date_overstay_days
    assert_equal 6, Schengen::Calculator.new(@person).visits.first.visa_overstay_days
    visa = @person.visas.create!(visa_type: 'S', no_entries: 1, start_date: @start, end_date: @start + 30)
    second = @person.visits.create!(country: @country, entry_date: @start + 10, exit_date: @start + 11)
    assert_equal visa, trip.schengen_visa
    assert_equal 2, second.visa_entry_count
    calc = Schengen::Calculator.new(@person)
    assert_equal 0, calc.visits.first.visa_overstay_days
    assert_equal 2, calc.visits.last.visa_entry_count
    assert_equal 2, calc.visits.last.visa_overstay_days
    history = Schengen::VisaHistory.new(@person)
    assert_equal 0, history.entry_count_on(@start - 1, visa)
    assert_equal 1, history.entry_count_on(@start, visa)
  end
end
