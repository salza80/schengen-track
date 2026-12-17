class CountryCatalog
  class Importer
    def self.call
      ApplicationRecord.transaction do
        records('continent').each do |row|
          continent = Continent.find_or_initialize_by(continent_code: row.at_xpath('continent_code').text)
          continent.update!(name: row.at_xpath('name').text)
        end
        continents = Continent.all.index_by(&:continent_code)
        records('countries').each do |row|
          country = Country.find_or_initialize_by(country_code: row.at_xpath('country_code').text)
          country.update!(
            name: row.at_xpath('name').text,
            schengen_start_date: row.at_xpath('schengen_start_date').text,
            EU_member_state: row.at_xpath('EU_memeber_state').text,
            affiliate_booking_html: row.xpath('affiliate_booking_html').text,
            continent: continents.fetch(row.at_xpath('continent_code').text)
          )
        end
        PassportCategory.import!
      end
    end

    def self.records(name)
      Nokogiri::XML(File.read(Rails.root.join("db/data/#{name}.xml"))) { |config| config.strict }.xpath('//record')
    end
    private_class_method :records
  end
end
