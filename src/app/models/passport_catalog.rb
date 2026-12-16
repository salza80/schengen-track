# The passport namespace is independent of trip destinations, even for shared codes.
class PassportCatalog
  OFFICIAL_GUIDANCE_URL = 'https://home-affairs.ec.europa.eu/policies/schengen/schengen-visas/eu-visa-policy_en'.freeze

  Entry = Data.define(:code, :name, :requirement, :freedom_of_movement, :conditions,
                      :legacy_code, :source, :reviewed_on, :guide_slug) do
    alias localized_name name

    def guide_nationality_plural
      CountryCatalog.find_by_code(code)&.guide_nationality_plural || name
    end

    def active_conditions(on: Date.current)
      conditions.reject { |note| note['review_by'] && Date.iso8601(note['review_by']) <= on }
    end

    def guidance_message
      case requirement
      when 'conditional' then I18n.t('passports.conditional')
      when 'not_applicable' then I18n.t('passports.movement')
      when 'visa_required' then I18n.t('passports.required')
      when 'visa_free' then I18n.t('passports.exempt')
      else raise ArgumentError, "Unknown passport requirement #{requirement}"
      end
    end

    def tracking_available?
      !freedom_of_movement && (visa_required? || conditional?)
    end

    def classification
      return I18n.t('passports.movement_label') if freedom_of_movement
      return I18n.t('passports.required_label') if visa_required?
      return I18n.t('passports.conditional_label') if conditional?

      I18n.t('passports.exempt_label')
    end

    def visa_required?
      requirement == 'visa_required'
    end

    def conditional?
      requirement == 'conditional'
    end
  end

  class << self
    def all(locale: I18n.locale)
      catalog(locale).fetch(:all)
    end

    def revision
      catalog(:en).fetch(:revision)
    end

    def find_by_code(code, locale: I18n.locale)
      catalog(locale).fetch(:codes)[code.to_s.upcase]
    end

    def from_legacy(code, locale: I18n.locale)
      catalog(locale).fetch(:legacy)[code.to_s.upcase]
    end

    def reset!
      @catalogs = {}
    end

    private

    def catalog(locale)
      locale = locale.to_s

      @catalogs ||= {}
      @catalogs[locale] ||= begin
        payload = CountryCatalog.payload(locale)
        entries = payload.fetch('passports').map { |row| Entry.new(**row.symbolize_keys) }.sort_by { |p| p.name.downcase }
        { all: entries.freeze, codes: entries.index_by(&:code).freeze,
          legacy: entries.select(&:legacy_code).index_by(&:legacy_code).freeze,
          revision: payload.fetch('passport_revision') }.freeze
      end
    end
  end
end
