# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'nokogiri'

class CountryCatalog
  # Build-time generator kept separate from the runtime catalogue reader. It
  # turns the authoritative XML and locale files into immutable JSON shipped in
  # the Lambda image; serving a request never invokes this class.
  class Generator
    COUNTRIES_SOURCE = Rails.root.join('db', 'data', 'countries.xml').freeze

    class << self
      def generate!
        FileUtils.mkdir_p(CountryCatalog::CATALOG_DIRECTORY)
        source_countries = parse_country_source
        passports = PassportCatalog::Builder.new(source_countries)

        I18n.available_locales.each do |locale|
          payload = I18n.with_locale(locale) do
            {
              version: 5,
              eu_visa_policy: passports.official_guidance_url,
              passport_revision: passports.revision,
              passports: passports.build,
              locale: locale.to_s,
              countries: source_countries.map { |country| localized_country_payload(country) }
            }
          end
          write_catalog(locale, payload)
        end

        CountryCatalog.reset!
      end

      private

      def write_catalog(locale, payload)
        path = CountryCatalog::CATALOG_DIRECTORY.join("#{locale}.json")
        File.write(path, JSON.pretty_generate(payload) + "\n")
      end

      def parse_country_source
        countries = Nokogiri::XML(File.read(COUNTRIES_SOURCE)).xpath('//record').map do |record|
          {
            country_code: record.at_xpath('country_code').text,
            base_name: record.at_xpath('name').text,
            base_nationality: record.at_xpath('nationality').text,
            schengen_start_date: record.at_xpath('schengen_start_date').text.presence,
            EU_member_state: boolean_value(record, 'EU_memeber_state'),
            visa_required: record.at_xpath('visa_required').text,
            biometric_required: record.at_xpath('biometric_required')&.text == 'true',
            additional_visa_waiver: boolean_value(record, 'additional_visa_waiver')
          }
        end

        codes = countries.pluck(:country_code)
        raise 'Invalid or duplicate country codes' unless codes.uniq == codes && codes.all? { |code| code.match?(/\A[A-Z]{2}\z/) }

        countries.each do |country|
          flag = country.fetch(:visa_required)
          raise "Invalid visa classification for #{country[:country_code]}" unless %w[A F P V].include?(flag)
          if country[:biometric_required] && flag != 'A'
            raise "Biometric exemption requires an exempt country: #{country[:country_code]}"
          end
        end

        # Keep established URLs unless the demonym is missing or shared.
        counts = countries.pluck(:base_nationality).tally
        countries.each do |country|
          name = country.fetch(:base_nationality)
          code = country.fetch(:country_code)
          shared = SHARED_GUIDE_NAMES.values.any? { |codes| codes.include?(code) }
          country[:guide_slug] = name.present? && counts[name] == 1 && !shared ? name.tr(' ', '_') : code
        end
      end

      def boolean_value(record, field)
        ActiveModel::Type::Boolean.new.cast(record.at_xpath(field).text)
      end

      def localized_country_payload(country)
        code = country.fetch(:country_code)
        country.merge(
          name: I18n.t("#{code}_name", default: country.fetch(:base_name)),
          localized_nationality: I18n.t("#{code}_nationality", default: country.fetch(:base_nationality)),
          nationality_plural: I18n.t("#{code}_nationality_plural", default: country.fetch(:base_nationality))
        )
      end
    end
  end
end
