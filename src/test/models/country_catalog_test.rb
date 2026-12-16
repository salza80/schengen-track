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
      options = CountryCatalog.outside_schengen(locale: locale)
      assert_equal options.size, options.map(&:name).uniq.size, locale.to_s
      options.each do |country|
        [country.country_code, country.guide_slug].each do |slug|
          assert_equal [country.country_code], CountryCatalog.guide_codes(slug, locale: locale), slug
        end
      end
    end
  end

  test 'short-stay exemptions reflect active waivers and passport restrictions' do
    exempt = CountryCatalog.visa_exempt
    assert_equal %w[AD AE AG AL AR AU BA BB BN BR BS CA CL CO CR DM FM GB GD GE GT HK HN IL JP KI KN KR LC
                    MC MD ME MH MK MO MU MX MY NI NZ PA PE PW PY RS SB SC SG SM SV TL TO TT TV TW UA US UY
                    VA VC VE WS XK], exempt.map(&:country_code).sort
    assert_equal %w[AL BA GE MD ME MK RS UA XK], exempt.select(&:biometric_required).map(&:country_code).sort
    %w[NR VU DO].each { |code| assert_equal 'V', CountryCatalog.find_by_code(code).visa_required }
  end

  test 'generated catalogues contain every source country in every locale' do
    source = Nokogiri::XML(File.read(Rails.root.join('db/data/countries.xml')))
    source_codes = source.xpath('//record/country_code').map(&:text).sort

    I18n.available_locales.each do |locale|
      assert_equal source_codes, CountryCatalog.all(locale: locale).map(&:country_code).sort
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
    country = CountryCatalog.find_by_nationality_slug('american', locale: :fr)

    assert_equal 'US', country.country_code
    assert_equal 'American', country.nationality_english
    assert_equal 'États-Unis', country.name
  end

  test 'unsupported locale paths use the default catalogue' do
    ['../en', 'en/../../Gemfile', 'en\\..\\Gemfile'].each do |locale|
      assert_equal CountryCatalog.all(locale: :en), CountryCatalog.all(locale: locale)
    end
  end

  test 'plural nationality slugs retain their canonical compatibility' do
    country = CountryCatalog.find_by_nationality_slug('Americans')

    assert_equal 'US', country.country_code
    assert_equal 'American', country.nationality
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
