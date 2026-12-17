class CountryCatalog
  class Importer
    def self.call
      continent_rows, country_rows = XmlSource.destinations
      ApplicationRecord.transaction do
        continent_rows.each do |row|
          continent = Continent.find_or_initialize_by(continent_code: row.at_xpath('continent_code').text)
          continent.update!(name: row.at_xpath('name').text)
        end
        continents = Continent.all.index_by(&:continent_code)
        country_rows.each do |row|
          country = Country.find_or_initialize_by(country_code: row.at_xpath('country_code').text)
          country.update!(
            name: row.at_xpath('name').text,
            nationality: row.at_xpath('nationality').text,
            schengen_start_date: row.at_xpath('schengen_start_date').text,
            additional_visa_waiver: row.at_xpath('additional_visa_waiver').text,
            EU_member_state: row.at_xpath('EU_memeber_state').text,
            continent: continents.fetch(row.at_xpath('continent_code').text)
          )
        end
        PassportCategory.import!
      end
    end
  end
end
