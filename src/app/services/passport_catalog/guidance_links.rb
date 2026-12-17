require 'nokogiri'

class PassportCatalog
  class GuidanceLinks
    CATEGORIES = %w[general bilateral additional].freeze
    FIELDS = %w[id passport_code category group label publisher reviewed_on url].freeze
    GROUPS = %w[passport_authority eu_guidance destination_guidance].freeze

    def self.parse(xml, passports:, countries:, sources:)
      doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
      raise 'Expected <links>' unless doc.root.name == 'links'

      seen = {}
      doc.root.element_children.map do |node|
        row = node.attributes.transform_values(&:value)
        id = row['id']
        group = row['group']
        category = row['category']
        destination = row['destination_country_code']
        needs_destination = group == 'destination_guidance' || category == 'bilateral'
        raise "Invalid guidance category #{id}" unless CATEGORIES.include?(category)
        raise "Missing destination #{id}" if needs_destination && !destination
        raise "General guidance cannot target a destination #{id}" if category == 'general' && destination

        fields = destination ? FIELDS + ['destination_country_code'] : FIELDS
        unless node.name == 'link' && node.children.empty? && GROUPS.include?(group) &&
               row.keys.sort == fields.sort && row.values.none?(&:blank?)
          raise "Invalid guidance link #{id}"
        end

        raise "Duplicate guidance link #{id}" if seen.key?(id)

        seen[id] = true
        passports.fetch(row['passport_code'])
        countries.fetch(destination) if destination
        Date.iso8601(row['reviewed_on'])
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
