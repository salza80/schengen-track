require 'test_helper'

class CountryCatalogTest < ActiveSupport::TestCase
  test 'Bulgaria and Romania count toward short stays from 31 March 2024' do
    # Land border checks ended later, on 1 January 2025.
    %w[BG RO].each do |code|
      country = CountryCatalog.find_by_code(code)
      refute country.schengen?(Date.new(2024, 3, 30)), code
      assert country.schengen?(Date.new(2024, 3, 31)), code
    end
  end

  test 'each localized guide option and its canonical URL resolve to exactly one country code' do
    I18n.available_locales.each do |locale|
      options = CountryCatalog.all(locale: locale)
      assert_equal options.size, options.map(&:name).uniq.size, locale.to_s
      options.each do |country|
        [country.country_code, country.guide_slug].each do |slug|
          assert_equal [country.country_code], CountryCatalog.guide_codes(slug, locale: locale), slug
        end
      end
    end
  end

  test 'repeat imports keep trip destinations, selected passports and explicit tracking choices' do
    person = people(:sally_person)
    person.update!(passport_category: PassportCategory.resolve('GB-BOTC'), visa_tracking_enabled: false)
    snapshot = lambda do
      [Visit.order(:id).pluck(:id, :person_id, :country_id, :entry_date, :exit_date),
       Visa.order(:id).pluck(:id, :person_id, :start_date, :end_date),
       Person.order(:id).pluck(:id, :user_id, :passport_category_id, :visa_tracking_enabled)]
    end
    expected_demonyms = CountryCatalog.all(locale: :en).to_h { |entry| [entry.country_code, entry.base_nationality] }
    original = snapshot.call
    2.times do
      CountryCatalog::Importer.call
      assert_equal original, snapshot.call
      waivers = CountryCatalog.all.select(&:additional_visa_waiver).map(&:country_code).sort
      assert_includes waivers, 'MX'
      assert_equal waivers, Country.where(additional_visa_waiver: true).order(:country_code).pluck(:country_code)
      assert_equal false, Country.find_by!(country_code: 'DE').additional_visa_waiver
      assert_equal expected_demonyms, Country.where(country_code: expected_demonyms.keys).pluck(:country_code, :nationality).to_h
      assert_equal 'GB-BOTC', person.reload.passport.code
      assert_equal PassportCatalog.all.map(&:code).sort, PassportCategory.order(:code).pluck(:code).sort
      assert CountryCatalog.find_by_code('DE').EU_member_state
      assert countries(:Germany).reload.EU_member_state
      refute CountryCatalog.find_by_code('AU').EU_member_state
      refute countries(:Australia).reload.EU_member_state
      assert_equal CountryCatalog.find_by_code('DE').schengen_start_date, countries(:Germany).reload.schengen_start_date
    end
  end

  test 'destination payloads do not duplicate passport rules' do
    I18n.available_locales.each do |locale|
      catalog = CountryCatalog.payload(locale)
      assert_empty catalog.fetch('countries').flat_map(&:keys).uniq & %w[visa_required biometric_required]
      refute catalog.fetch('passports').any? { |row| row.key?('legacy_code') }
    end
  end

  test 'generated catalogues contain every source country in every locale' do
    source = Nokogiri::XML(File.read(Rails.root.join('db/data/countries.xml')))
    source_codes = source.xpath('//record/country_code').map(&:text).sort

    I18n.available_locales.each do |locale|
      assert_equal source_codes, CountryCatalog.all(locale: locale).map(&:country_code).sort
    end
  end

  test 'every locale supplies both demonyms even when the two forms are identical' do
    I18n.available_locales.each do |locale|
      CountryCatalog.all(locale: locale).each do |country|
        code = country.country_code
        assert_equal I18n.t!("#{code}_nationality", locale: locale, fallback: false), country.localized_nationality
        assert_equal I18n.t!("#{code}_nationality_plural", locale: locale, fallback: false), country.nationality_plural
      end
    end
  end

  test 'translated labels distinguish commonly confused countries' do
    I18n.available_locales.each do |locale|
      [%w[SD SS], %w[NE NG], %w[GN GW], %w[VG VI], %w[AS WS]].each do |codes|
        pair = codes.map { |code| CountryCatalog.find_by_code(code, locale: locale) }
        %i[name localized_nationality nationality_plural].each do |field|
          assert_equal 2, pair.map(&field).uniq.size, "#{locale} #{codes} #{field}"
        end
      end
    end
  end

  test 'updated English country names retain their existing country codes' do
    assert_equal 'North Macedonia', CountryCatalog.find_by_code('MK', locale: :en).name
    assert_equal 'Eswatini', CountryCatalog.find_by_code('SZ', locale: :en).name
  end

  test 'catalogue lookups execute no SQL' do
    CountryCatalog.reset!
    entry = nil
    queries = capture_database_queries { entry = CountryCatalog.find_by_code('US', locale: :de) }

    assert_empty queries
    assert_equal 'US', entry.country_code
    assert_equal 'Vereinigte Staaten', entry.name
  end

  test 'nationality slugs resolve to the canonical static entry' do
    country = CountryCatalog.find_by_code(CountryCatalog.guide_codes('american', locale: :fr).sole, locale: :fr)

    assert_equal 'US', country.country_code
    assert_equal 'American', country.base_nationality
    assert_equal 'États-Unis', country.name
  end

  test 'unsupported locale paths use the default catalogue' do
    ['../en', 'en/../../Gemfile', 'en\\..\\Gemfile'].each do |locale|
      assert_equal CountryCatalog.all(locale: :en), CountryCatalog.all(locale: locale)
    end
  end

  test 'plural nationality slugs retain their canonical compatibility' do
    country = CountryCatalog.find_by_code(CountryCatalog.guide_codes('Americans').sole)

    assert_equal 'US', country.country_code
    assert_equal 'American', country.base_nationality
  end

  test 'malformed nationality slugs do not match aliases' do
    assert_empty CountryCatalog.guide_codes("\xFF".b)
    assert_empty CountryCatalog.guide_codes("\xFF".dup.force_encoding(Encoding::UTF_8))
  end

  test 'search options include all countries and use localized names without SQL' do
    options = nil
    queries = capture_database_queries { options = CountryCatalog.country_options(locale: :de) }
    assert_empty queries
    assert_equal CountryCatalog.all(locale: :de).map(&:country_code).sort, options.map { |option| option[:country_code] }.sort
    assert_equal({ country_code: 'DE', name: 'Deutschland', schengen: true }, options.find { |option| option[:country_code] == 'DE' })
    assert_equal({ country_code: 'IN', name: 'Indien', schengen: false }, options.find { |option| option[:country_code] == 'IN' })
  end
end
