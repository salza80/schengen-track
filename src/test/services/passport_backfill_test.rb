require 'test_helper'
require Rails.root.join('db/migrate/20261215130000_backfill_traveller_passports')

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

  test 'the deployment imports missing categories and uses the account update cutoff for all travellers' do
    travel_to Time.utc(2026, 12, 15, 12) do
      cutoff = 14.days.ago
      old = users(:Test1)
      boundary = users(:Test2)
      recent = users(:VisaRequiredUser)
      registered = users(:Sally)
      { old => cutoff - 1.second, boundary => cutoff, recent => cutoff + 1.second, registered => 50.days.ago }.each do |user, updated|
        user.update_columns(guest: user != registered, created_at: 60.days.ago, updated_at: updated)
      end
      companion = boundary.people.create!(first_name: 'Other', nationality: countries(:USA))
      skipped = old.people.create!(first_name: 'Recent traveller', nationality: countries(:USA))
      chosen = old.people.create!(first_name: 'Already set', passport_category: PassportCategory.resolve('GB-BOTC'))
      PassportCategory.find_by!(code: 'IN').delete
      users_before = User.order(:id).pluck(:id, :updated_at)
      people_before = Person.order(:id).pluck(:id, :updated_at, :nationality_id)

      assert_raises(RuntimeError) { PassportCatalog::Backfill.call(apply: true) }
      assert_nil companion.reload.passport_category_id
      BackfillTravellerPassports.new.up

      assert_equal 'AU', people(:sally_person).reload.passport_category.code
      assert_equal 'AU', people(:test2_person).reload.passport_category.code
      assert_equal 'US', companion.reload.passport_category.code
      assert_equal 'IN', people(:visa_required_person).reload.passport_category.code
      assert_equal 'GB-BOTC', chosen.reload.passport_category.code
      assert_nil people(:test1_person).reload.passport_category_id
      assert_nil skipped.reload.passport_category_id
      assert_equal 'US', skipped.passport.code
      assert_equal users_before, User.order(:id).pluck(:id, :updated_at)
      assert_equal people_before, Person.order(:id).pluck(:id, :updated_at, :nationality_id)

      companion.update!(passport_category: PassportCategory.resolve('GB-BOTC'))
      selections = Person.order(:id).pluck(:id, :passport_category_id)
      BackfillTravellerPassports.new.up
      assert_equal selections, Person.order(:id).pluck(:id, :passport_category_id)
    end
  end

  test 'the frozen migration snapshot matches the reviewed crosswalk at its original revision' do
    migration = BackfillTravellerPassports
    codes = migration::LEGACY_CODES.values.flatten
    assert_equal 199, codes.uniq.length
    return unless PassportCatalog.revision == migration::REVISION

    expected = PassportCatalog.all(locale: :en).select(&:legacy_code).group_by(&:requirement)
    assert_equal expected.transform_values { |rows| rows.map(&:legacy_code).sort }, migration::LEGACY_CODES
  end

  test 'empty installs migrate before the generated catalog is available' do
    Visit.delete_all
    Visa.delete_all
    Person.delete_all
    PassportCategory.delete_all
    messages = []
    listener = ->(event) { messages << event.payload.fetch(:totals) }
    ActiveSupport::Notifications.subscribed(listener, 'passport_backfill.migration') do
      BackfillTravellerPassports.new.up
    end
    assert_equal 0, messages.sole.values.sum
    assert_empty PassportCategory.all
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
