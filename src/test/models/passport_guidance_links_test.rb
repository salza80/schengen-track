require 'test_helper'

class PassportGuidanceLinksTest < ActiveSupport::TestCase
  LINK = '<link id="example" passport_code="GB-BOTC" category="general" group="passport_authority" label="Travel" publisher="Office" reviewed_on="2026-12-01" url="https://example.org/"/>'.freeze

  test 'a shared destination list stays distinct from passport authority advice' do
    passports = PassportCatalog.all
    links = passports.flat_map { |passport| passport.guidance.values.flatten }
    assert_equal links.size, links.pluck('id').uniq.size
    passports.each do |passport|
      urls = passport.guidance.values.flatten.pluck('url')
      assert_equal urls.uniq, urls, passport.code
    end
    denmark = links.select { |link| link['destination_country_code'] == 'DK' }
    assert_equal %w[AU CA CL IL JP KR MY NZ SG US], denmark.pluck('passport_code').sort
    assert denmark.all? { |link| link.fetch('url').end_with?('/Visa-free-visits') }
    british = PassportCatalog.find_by_code('GB-BOTC')
    assert_equal ['additional'], british.guidance.keys
    assert_includes british.guidance.fetch('additional').pluck('destination_country_code'), 'CH'
    assert_equal %w[DK PL], PassportCatalog.find_by_code('CL').guidance.fetch('bilateral').pluck('destination_country_code').sort
  end

  test 'the same revision supplies each localized release and the import' do
    builder = PassportCatalog::Builder.new(CountryCatalog::Generator.send(:parse_country_source))
    I18n.available_locales.each do |locale|
      assert_equal builder.revision, CountryCatalog.payload(locale).fetch('passport_revision')
    end
    assert_equal builder.revision, PassportCatalog.revision
  end

  test 'independent passport and destination lookups, stable builds, edits and deletion' do
    destination = LINK.sub('general', 'bilateral').sub('passport_authority', 'destination_guidance" destination_country_code="DK')
    records = LINK + LINK.sub('example"', 'second"') + destination.sub('example"', 'third"') + destination.sub('example"', 'fourth"')
    assert_equal compile(records), compile(records)
    assert_equal [2, 2], compile(records).last.values.map(&:size)
    refute_equal compile(records).first, compile(records.sub('Travel', 'Entry')).first
    assert_equal 'Entry', compile(LINK.sub('Travel', 'Entry')).last.fetch('general').first.fetch('label')
    assert_empty compile('').last
    eu = LINK.sub('passport_authority', 'eu_guidance')
    assert compile(eu.sub('example.org', 'eur-lex.europa.eu')).last.fetch('general').first['group'] == 'eu_guidance'
    [eu, eu.sub('example.org', 'europa.eu.example.org'), LINK.sub('example.org', 'europa.eu'),
     LINK + LINK, LINK.sub('GB-BOTC', 'GU'), destination.sub('DK', 'GB-BOTC'),
     LINK.sub('passport_authority', 'destination_guidance'), LINK.sub('passport_authority', 'other'),
     destination.sub('bilateral', 'general'), LINK.sub('Travel', ' '),
     LINK.sub('general', 'bilateral'), LINK.sub('general', 'unknown'), LINK.sub('category="general"', ''),
     LINK.sub('https', 'http'), LINK.sub('12-01', '02-30')].each do |bad|
      assert_raises(RuntimeError, KeyError, Date::Error) { compile(bad) }
    end
  end

  private

  def compile(records)
    countries = CountryCatalog.all.map { |c| { country_code: c.country_code, guide_slug: c.guide_slug } }
    builder = PassportCatalog::Builder.new(countries, guidance: "<links>#{records}</links>")
    [builder.revision, builder.build.find { |row| row[:code] == 'GB-BOTC' }.fetch(:guidance)]
  end
end
