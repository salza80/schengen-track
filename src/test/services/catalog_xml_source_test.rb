require 'test_helper'

class CatalogXmlSourceTest < ActiveSupport::TestCase
  Source = CountryCatalog::XmlSource

  test 'source schemas reject unknown fields, duplicate codes and invalid data' do
    countries = Rails.root.join('db/data/countries.xml').read
    continent = Rails.root.join('db/data/continent.xml').read
    [
      ['countries', countries.sub('1995-03-26', '1995-02-29')],
      ['countries', countries.sub('>false<', '>no<')],
      ['countries', countries.gsub('additional_visa_waiver', 'unexpected')],
      ['continent', continent.sub('>AS<', '>EU<')],
      ['passport_guidance_links', '<links><wrong/></links>']
    ].each do |name, xml|
      error = assert_raises(RuntimeError) { Source.parse(name, xml) }
      assert_includes error.message, name
    end
  end

  test 'a stale continent in the database cannot hide a missing source reference' do
    xml = Rails.root.join('db/data/continent.xml').read.sub('>AS<', '>ZZ<')
    error = assert_raises(RuntimeError) { Source.destinations(continents: Source.parse('continent', xml)) }
    assert_includes error.message, 'unknown continents AS'
  end
end
