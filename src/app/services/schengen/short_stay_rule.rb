# frozen_string_literal: true

module Schengen
  module ShortStayRule
    GIBRALTAR_START_DATE = Date.new(2026, 7, 15).freeze
    GIBRALTAR_GUIDANCE_URL = 'https://www.gov.uk/foreign-travel-advice/gibraltar/entry-requirements#visa-requirements'

    # Scope: an ordinary short stay on a full British citizen passport.
    # Passport selection is not evidence of Gibraltar residence or any
    # other entitlement. Keep this separate from membership and visa checks.
    def self.start_date(country, traveller: nil)
      return unless country
      return GIBRALTAR_START_DATE if country.country_code == 'GI' && traveller&.passport&.code == 'GB'

      country.schengen_start_date
    end

    def self.counts_on?(country, date, traveller: nil)
      start = start_date(country, traveller: traveller)
      start && date >= start
    end

    def self.gibraltar_guidance?(country, last_date)
      country&.country_code == 'GI' && last_date && last_date >= GIBRALTAR_START_DATE
    end
  end
end
