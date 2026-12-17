class PassportCatalog
  class GuidanceLinks
    CATEGORIES = %w[general bilateral additional].freeze

    def self.parse(xml, passports:, countries:, sources:)
      doc = CountryCatalog::XmlSource.parse('passport_guidance_links', xml)
      doc.root.element_children.map do |node|
        row = node.attributes.transform_values(&:value)
        id = row['id']
        group = row['group']
        category = row['category']
        destination = row['destination_country_code']
        needs_destination = group == 'destination_guidance' || category == 'bilateral'
        raise "Missing destination #{id}" if needs_destination && !destination
        raise "General guidance cannot target a destination #{id}" if category == 'general' && destination

        passports.fetch(row['passport_code'])
        countries.fetch(destination) if destination
        url = URI.parse(row['url'])
        raise "Invalid guidance URL #{id}" unless url.is_a?(URI::HTTPS) && url.host.present? && !url.userinfo
        eu_host = url.host == 'europa.eu' || url.host.end_with?('.europa.eu')
        raise "Incorrect EU source group #{id}" unless eu_host == (group == 'eu_guidance')

        raise "Duplicate condition source #{id}" if sources.include?(row['url'])

        row
      end
    end
  end
end
