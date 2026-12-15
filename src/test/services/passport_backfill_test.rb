require 'test_helper'

class PassportBackfillTest < ActiveSupport::TestCase
  test 'dry run, apply and rerun reconcile without rewriting legacy selections or travel records' do
    primary = people(:sally_person)
    primary.update_columns(nationality_id: countries(:USA).id)
    guam = countries(:USA).dup
    guam.update!(country_code: 'GU', name: 'Guam')
    other = users(:Sally).people.create!(first_name: 'Unmatched', nationality: guam)
    blank = users(:Sally).people.create!(first_name: 'Missing')
    matched = users(:Sally).people.create!(first_name: 'Matched', nationality: countries(:USA))
    trips = Visit.order(:id).pluck(:id, :person_id, :country_id, :entry_date, :exit_date)
    visas = Visa.order(:id).pluck(:id, :person_id, :start_date, :end_date)
    report = PassportCatalog::Backfill.call
    assert_equal Person.count, report.values.sum { |counts| counts.values.sum }
    assert_equal 1, report['US'][:conflict]
    assert_equal 1, report['GU'][:unmatched]
    assert_equal 1, report['missing'][:unmatched]
    assert_nil matched.reload.passport_category_id
    assert_equal report, PassportCatalog::Backfill.call(apply: true)
    [primary, other, blank].each { |person| assert_nil person.reload.passport }
    assert_equal 'US', matched.reload.passport_category.code
    matched.update!(passport_category: PassportCategory.resolve('GB-BOTC'))
    added = users(:Sally).people.create!(first_name: 'New', passport_category: PassportCategory.resolve('GB-BOTC'))
    rerun = PassportCatalog::Backfill.call(apply: true)
    assert_equal 0, rerun.values.sum { |counts| counts[:matched] }
    assert_equal countries(:USA).id, matched.reload.nationality_id
    assert_equal guam.id, other.reload.nationality_id
    [added, matched].each { |person| assert_equal 'GB-BOTC', person.reload.passport.code }
    assert_equal trips, Visit.order(:id).pluck(:id, :person_id, :country_id, :entry_date, :exit_date)
    assert_equal visas, Visa.order(:id).pluck(:id, :person_id, :start_date, :end_date)
  end

  test 'only European France counts and freedom of movement is separate from visa guidance' do
    person = people(:sally_person)
    visits = %w[GF FR].each_with_index.map do |code, index|
      date = Time.zone.today - 1 + index
      country = Country.new(country_code: code, schengen_start_date: CountryCatalog.find_by_code(code).schengen_start_date)
      Visit.new(person: person, country: country, entry_date: date, exit_date: date)
    end
    { 'DE' => 0, 'US' => 1, 'IN' => 1 }.each do |code, count|
      person.passport_category = PassportCategory.resolve(code)
      calc = Schengen::Days::Calculator.new(person, visits: visits)
      assert_equal count, calc.find_by_date(Time.zone.today).schengen_days_count
      assert_equal (code == 'DE'), person.freedom_of_movement?
      assert_equal (code == 'IN'), person.visa_required?
    end
  end
end
