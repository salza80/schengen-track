require 'nokogiri'

class CountryCatalog
  class XmlSource
    DIRECTORY = Rails.root.join('db/data')

    def self.parse(name, xml = DIRECTORY.join("#{name}.xml").read)
      doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
      raise "#{name}.xml must not contain a DTD" if doc.internal_subset

      schema = Nokogiri::XML::Schema(DIRECTORY.join("#{name}.xsd").read)
      error = schema.validate(doc).first
      raise "#{name}.xml: #{error.message}" if error

      doc
    rescue Nokogiri::XML::SyntaxError => e
      raise "#{name}: #{e.message}"
    end

    def self.destinations(continents: parse('continent'), countries: parse('countries'))
      continents = continents.xpath('/data-set/record')
      countries = countries.xpath('/data-set/record')
      known = continents.xpath('continent_code').map(&:text)
      unknown = countries.xpath('continent_code').map(&:text) - known
      raise "countries.xml: unknown continents #{unknown.uniq.join(', ')}" if unknown.any?

      [continents, countries]
    end
  end
end
