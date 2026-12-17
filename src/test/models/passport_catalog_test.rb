require 'test_helper'

class PassportCatalogTest < ActiveSupport::TestCase
  test 'the passport catalog excludes all place-only selections and has distinct localized choices' do
    excluded = %w[BL GF GP MF MQ NC PF PM RE TF WF YT GU MP PR UM VI AW BQ CW SX CC CX HM NF
                  CK NU TK GG IM JE AQ AX BV SJ AI BM FK GI GS IO KY MS PN SH TC VG AS EH FO GL]
    assert_equal excluded.sort, CountryCatalog.all.map(&:country_code).reject { |code| PassportCatalog.find_by_code(code) }.sort
    assert_nil PassportCatalog.find_by_code('GU')
    assert_nil CountryCatalog.find_by_code('GB-BOTC')
    assert_equal 'United Kingdom — British Overseas Territories Citizen (BOTC)', PassportCatalog.find_by_code('gb-botc').name
    assert_equal %w[AL BA GE MD ME MK RS UA XK], PassportCatalog.all.select { |p| p.conditions.pluck('id').include?('biometric') }.map(&:code).sort
    assert_equal %w[DK-FO DK-GL GB-BNO GB-BOC GB-BOTC GB-BPP GB-BS], PassportCatalog.all.select { |p| p.code.include?('-') }.map(&:code).sort
    assert_equal 'BS', PassportCatalog.find_by_code('BS').code
    I18n.available_locales.each do |locale|
      names = PassportCatalog.all(locale: locale).map(&:name)
      assert_equal names.size, names.uniq.size, locale.to_s
      refute names.any?(&:blank?)
    end
  end

  test 'localized public catalog and ordered source notes load without SQL' do
    PassportCatalog.reset!
    queries = capture_database_queries do
      notes = PassportCatalog.find_by_code('GE').conditions
      assert_equal %w[biometric georgia_official], notes.map { |note| note.fetch('id') }
      assert_equal 2, notes.pluck('url').uniq.size
      assert_equal PassportCatalog.find_by_code('UA').conditions.first, notes.first
      assert_equal '2027-03-01', notes.last.fetch('review_by')
      assert PassportCatalog.find_by_code('DK-FO').conditional?
      assert_empty PassportCatalog.find_by_code('DK-FO').conditions
    end
    assert_empty queries
  end

  test 'builds are repeatable and changed or deleted input changes the output' do
    csv = File.read(Rails.root.join('db/data/passports.csv'))
    original = build(csv)
    assert_equal original, build(csv)
    edited = build(csv.sub('US,false,visa_free', 'US,false,visa_required'))
    assert_equal 'visa_required', edited.find { |p| p[:code] == 'US' }[:requirement]
    refute build(csv.lines.reject { |line| line.start_with?('US,') }.join).any? { |p| p[:code] == 'US' }
    [csv + csv.lines.last, csv.sub('GE,false,conditional', 'GE,true,conditional'),
     csv.sub('UA,false,conditional', 'UA,false,visa_free')].each do |bad|
      assert_raises(RuntimeError) { build(bad) }
    end
    assert_raises(Date::Error) { build(csv.sub('2026-12-15', '2026-02-31')) }
    assert_raises(KeyError) { build(csv.sub('biometric', 'absent_note')) }
  end

  test 'invalid sources, duplicate condition IDs and untranslated notes stop the build' do
    rules = YAML.safe_load_file(Rails.root.join('db/data/passport_conditions.yml'))
    countries = CountryCatalog.all.map { |c| { country_code: c.country_code, guide_slug: c.guide_slug } }
    assert_equal rules.fetch('sources').fetch('eu_visa_policy'), PassportCatalog.official_guidance_url
    bad = rules.deep_dup
    bad['sources'].delete('eu_visa_policy')
    assert_raises(KeyError) { PassportCatalog::Builder.new(countries, rules: bad) }
    bad['sources']['eu_visa_policy'] = 'http://example.org'
    assert_raises(RuntimeError) { PassportCatalog::Builder.new(countries, rules: bad) }
    bad = rules.deep_dup
    bad['conditions'] << bad['conditions'].first
    assert_raises(RuntimeError) { PassportCatalog::Builder.new(countries, rules: bad) }
    bad = rules.deep_dup
    bad['sources'].delete('annex')
    assert_raises(KeyError) { PassportCatalog::Builder.new(countries, rules: bad) }
    assert_equal rules.fetch('sources').fetch('eu_visa_policy'), PassportCatalog.official_guidance_url
    bad = rules.deep_dup
    bad['sources'].delete('eu_visa_policy')
    assert_raises(KeyError) { PassportCatalog::Builder.new(countries, rules: bad) }
    bad['sources']['eu_visa_policy'] = 'http://example.org'
    assert_raises(RuntimeError) { PassportCatalog::Builder.new(countries, rules: bad) }
    bad = rules.deep_dup
    bad['conditions'] << bad['conditions'].first.merge('id' => 'untranslated')
    assert_raises(I18n::MissingTranslationData) { PassportCatalog::Builder.new(countries, rules: bad).build }
  end

  test 'reference imports preserve foreign keys and do not duplicate or delete data' do
    category = PassportCategory.resolve('GB-BOTC')
    person = people(:sally_person)
    person.update!(passport_category: category)
    assert_no_difference('PassportCategory.count') { 2.times { PassportCategory.import! } }
    assert_equal category, person.reload.passport_category
    assert_equal PassportCatalog.revision, category.reload.revision
  end

  private

  def build(csv)
    countries = CountryCatalog.all.map { |c| { country_code: c.country_code, guide_slug: c.guide_slug } }
    PassportCatalog::Builder.new(countries, csv: csv, guidance: '<links/>').build
  end
end
