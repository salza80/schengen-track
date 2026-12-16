# frozen_string_literal: true

require 'json'

# Immutable, file-backed presentation data for rendering public pages without
# touching Active Record. Entries intentionally resemble the read-only parts of
# Country, but they must never be assigned to an Active Record association.
# Resolve their stable country_code to Country only at a persistence boundary.
class CountryCatalog
  CATALOG_DIRECTORY = Rails.root.join('config', 'country_catalog').freeze
  FORMER_GUIDE_NAMES = { 'MK' => 'Macedonia', 'SZ' => 'Swaziland' }.freeze

  # Previously shared demonyms must not silently select one passport when
  # translated labels become more specific. These pages keep code-based URLs.
  SHARED_GUIDE_NAMES = {
    'Samoan' => %w[AS WS], 'Guinean' => %w[GN GW], 'Sudanese' => %w[SD SS],
    'Virgin Islander' => %w[VG VI]
  }.freeze

  # Read-only Country-compatible value object. Its translated fields belong to
  # the locale of the catalogue from which it was loaded.
  Entry = Struct.new(
    :country_code,
    :base_name,
    :name,
    :base_nationality,
    :guide_slug,
    :biometric_required,
    :localized_nationality,
    :nationality_plural,
    :schengen_start_date,
    :EU_member_state,
    :visa_required,
    :additional_visa_waiver,
    keyword_init: true
  ) do
    def localized_name(_locale = I18n.locale)
      name
    end

    def nationality
      base_nationality
    end

    def nationality_english
      base_nationality
    end

    def guide_nationality_plural
      return nationality_plural unless guide_slug == country_code

      nationality_plural.present? ? "#{nationality_plural} (#{name})" : name
    end

    def nationality_translated
      localized_nationality
    end

    def schengen?(use_date = Time.zone.now)
      schengen_start_date.present? && schengen_start_date <= use_date.to_date
    end
  end

  class << self
    def all(locale: I18n.locale)
      catalog(locale)[:countries]
    end

    def outside_schengen(locale: I18n.locale)
      all(locale: locale).reject { |country| country.visa_required == 'F' }
    end

    def visa_exempt(locale: I18n.locale)
      all(locale: locale).select { |country| country.visa_required == 'A' }
    end

    def find_by_code(code, locale: I18n.locale)
      return if code.blank?

      catalog(locale)[:countries_by_code][code.to_s.upcase]
    end

    # Names are accepted only as URL aliases. Never guess which country a shared alias means.
    def guide_codes(slug, locale: I18n.locale)
      key = normalize_slug(slug)
      return [] if key.blank?
      return [key.upcase] if key.match?(/\A[a-z]{2}\z/)

      aliases = catalog(locale)[:guide_aliases]
      aliases[key] || aliases[key.singularize] || []
    end

    def find_by_nationality_slug(slug, locale: I18n.locale)
      codes = guide_codes(slug, locale: locale)
      find_by_code(codes.first, locale: locale) if codes.one?
    end

    def country_options(locale: I18n.locale)
      all(locale: locale).map do |country|
        {
          country_code: country.country_code,
          name: country.name,
          schengen: country.schengen?
        }
      end
    end

    def reset!
      @catalogs = {}
      @payloads = {}
      PassportCatalog.reset!
    end

    def payload(locale)
      raise ArgumentError, 'Unsupported locale' unless I18n.available_locales.map(&:to_s).include?(locale.to_s)

      @payloads ||= {}
      @payloads[locale.to_s] ||= JSON.parse(File.read(CATALOG_DIRECTORY.join("#{locale}.json")), freeze: true)
    end

    private

    def catalog(locale)
      available_locales = I18n.available_locales.map(&:to_s)
      normalized_locale = available_locales.include?(locale.to_s) ? locale.to_s : I18n.default_locale.to_s
      @catalogs ||= {}
      @catalogs[normalized_locale] ||= load_catalog(normalized_locale)
    end

    def load_catalog(locale)
      payload = self.payload(locale)
      countries = payload.fetch('countries').map do |country|
        Entry.new(
          country_code: country.fetch('country_code'),
          base_name: country.fetch('base_name'),
          name: country.fetch('name'),
          base_nationality: country.fetch('base_nationality'),
          guide_slug: country.fetch('guide_slug'),
          biometric_required: country.fetch('biometric_required'),
          localized_nationality: country.fetch('localized_nationality'),
          nationality_plural: country.fetch('nationality_plural'),
          schengen_start_date: country['schengen_start_date'].present? ? Date.iso8601(country['schengen_start_date']) : nil,
          EU_member_state: country.fetch('EU_member_state'),
          visa_required: country.fetch('visa_required'),
          additional_visa_waiver: country.fetch('additional_visa_waiver')
        ).freeze
      end.sort_by { |country| country.name.downcase }

      {
        guide_aliases: guide_aliases(countries),
        countries: countries.freeze,
        countries_by_code: countries.index_by(&:country_code).freeze
      }.freeze
    end

    def guide_aliases(countries)
      aliases = SHARED_GUIDE_NAMES.to_h { |name, codes| [normalize_slug(name), codes.dup] }
      countries.each do |country|
        code = country.country_code
        [country.base_nationality, country.base_name, FORMER_GUIDE_NAMES[code]].compact_blank.each do |name|
          (aliases[normalize_slug(name)] ||= []) << code
        end
      end
      aliases.transform_values { |codes| codes.uniq.freeze }.freeze
    end

    def normalize_slug(value)
      value.to_s.downcase.tr(' ', '_')
    end
  end
end
