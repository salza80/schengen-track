require 'nokogiri'

class PassportCatalog
  class GuidanceLinks
    FIELDS = %w[id passport_code group label publisher reviewed_on url].freeze
    GROUPS = %w[passport_authority eu_guidance destination_guidance].freeze

    def self.parse(xml, passports:, countries:, sources:)
      doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
      raise 'Expected <links>' unless doc.root.name == 'links'

      seen = {}
      doc.root.element_children.map do |node|
        row = node.attributes.transform_values(&:value)
        id = row['id']
        group = row['group']
        fields = group == 'destination_guidance' ? FIELDS + ['destination_country_code'] : FIELDS
        unless node.name == 'link' && node.children.empty? && GROUPS.include?(group) &&
               row.keys.sort == fields.sort && row.values.none?(&:blank?)
          raise "Invalid guidance link #{id}"
        end

        raise "Duplicate guidance link #{id}" if seen.key?(id)

        seen[id] = true
        passports.fetch(row['passport_code'])
        countries.fetch(row['destination_country_code']) if group == 'destination_guidance'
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
