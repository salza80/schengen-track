# The passport namespace is independent of trip destinations, even for shared codes.
class PassportCatalog
  Entry = Data.define(:code, :name, :requirement, :freedom_of_movement, :conditions,
                      :legacy_code, :source, :reviewed_on, :guide_slug) do
    alias country_code code
    alias localized_name name

    def guide_nationality_plural
      CountryCatalog.find_by_code(code)&.guide_nationality_plural || name
    end

    def biometric_required
      conditions.any? { |note| note.fetch('id') == 'biometric' }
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
