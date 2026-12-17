require 'csv'
require 'digest'

class PassportCatalog
  class Builder
    DIRECTORY = Rails.root.join('db/data')
    REQUIREMENTS = %w[visa_free visa_required conditional not_applicable].freeze
    attr_reader :revision, :official_guidance_url

    def initialize(countries, csv: File.read(DIRECTORY.join('passports.csv')),
                   guidance: File.read(DIRECTORY.join('passport_guidance_links.xml')),
                   rules: YAML.safe_load_file(DIRECTORY.join('passport_conditions.yml')))
      @countries = countries.index_by { |row| row.fetch(:country_code) }
      @sources = rules.fetch('sources')
      @official_guidance_url = @sources.fetch('eu_visa_policy')
      @sources.each_value do |url|
        uri = URI.parse(url)
        raise "Invalid official source #{url}" unless uri.is_a?(URI::HTTPS) && uri.host.present? && !uri.userinfo
      end
      @conditions = unique(rules.fetch('conditions'), 'id')
      @conditions.each_value { |note| validate_source!(note) }
      rows = CSV.parse(csv, headers: true).map(&:to_h)
      @passports = unique(rows, 'code')
      links = GuidanceLinks.parse(guidance, passports: @passports, countries: @countries, sources: @sources.values)
      @guidance = links.group_by { |link| link.fetch('passport_code') }
      @revision = Digest::SHA256.hexdigest(JSON.generate([countries, rows, rules, links]))
      legacy = rows.filter_map { |row| row['legacy_code'] }
      raise 'Duplicate legacy passport mapping' unless legacy.uniq == legacy
    end

    def build
      notes = @conditions.transform_values do |note|
        note.merge('text' => translate("passports.notes.#{note.fetch('id')}"),
                   'url' => @sources.fetch(note.fetch('source')))
      end

      @passports.map do |code, row|
        validate_source!(row)
        requirement = row.fetch('requirement')
        movement = { 'true' => true, 'false' => false }.fetch(row.fetch('freedom_of_movement'))
        ids = row.fetch('conditions').to_s.split
        legacy = row.fetch('legacy_code')
        raise "Invalid passport code #{code}" unless code.match?(/\A[A-Z]{2}(?:-[A-Z]{2,4})?\z/)
        raise "Invalid legacy code #{legacy}" if legacy && (code != legacy || !@countries.key?(legacy))
        raise "Invalid requirement for #{code}" unless REQUIREMENTS.include?(requirement)
        raise "Conflicting movement for #{code}" if movement != (requirement == 'not_applicable')
        raise "Invalid conditions for #{code}" if ids.uniq != ids || (ids.any? && requirement != 'conditional')

        raise "Unknown passport issuer #{code}" unless @countries.key?(code.first(2))

        name = label(code)
        if I18n.locale == :en && name != row.fetch('name')
          raise "MCP and Guide passport labels differ for #{code}"
        end

        { code: code, name: name, legacy_code: legacy,
          guide_slug: @countries.dig(code, :guide_slug) || code,
          freedom_of_movement: movement, requirement: requirement,
          guidance: @guidance.fetch(code, []).group_by { |link| link.fetch('category') },
          conditions: ids.map { |id| notes.fetch(id) },
          source_id: row.fetch('source'), source: @sources.fetch(row.fetch('source')),
          reviewed_on: row.fetch('reviewed_on') }
      end
    end

    private

    def unique(rows, key)
      raise "Empty #{key} list" if rows.empty?

      rows.each_with_object({}) do |row, index|
        id = row.fetch(key)
        raise "Missing or duplicate #{key} #{id}" if id.blank? || index.key?(id)

        index[id] = row
      end
    end

    def validate_source!(row)
      @sources.fetch(row.fetch('source'))
      reviewed = Date.iso8601(row.fetch('reviewed_on'))
      return unless row.key?('review_by')

      raise 'Invalid review deadline' unless Date.iso8601(row.fetch('review_by')) > reviewed
    end

    def translate(key)
      text = I18n.t!(key, fallback: false)
      raise "Missing translation #{key}" if text.blank? || text.include?('[TRANSLATE]')

      text
    end

    def label(code)
      case code
      when 'DK-FO', 'DK-GL'
        "#{translate('DK_name')} (#{translate("#{code.last(2)}_name")})"
      when 'GB', 'GB-BOTC', 'GB-BOC', 'GB-BNO', 'GB-BPP', 'GB-BS'
        key = code == 'GB-BS' ? 'GBSUB' : code.delete_prefix('GB-')
        "#{translate('GB_name')} — #{translate("passports.labels.#{key}")}"
      when 'HK', 'MO'
        "#{translate("#{code}_name")} (SAR)"
      else
        translate("#{code}_name")
      end
    end
  end
end
