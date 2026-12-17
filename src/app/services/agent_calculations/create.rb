require 'securerandom'

module AgentCalculations
  class Create
    class InvalidDestination < StandardError; end

    MAX_TRIPS = 50
    MAX_VISAS = 20

    Result = Struct.new(:success?, :payload, :errors, keyword_init: true)

    def initialize(params:, url_helpers:, base_url:)
      @params = params
      @url_helpers = url_helpers
      @base_url = base_url
      @errors = []
    end

    def call
      validate_required_params
      return failure if @errors.any?

      user = nil
      person = nil

      ActiveRecord::Base.transaction do
        user = create_guest_user!
        person = user.people.where(is_primary: true).first || user.people.first
        # API claims must retain an explicit opt-out even for visa-required passports.
        person.update!(visa_tracking_enabled: tracking_preference && person.passport.tracking_available?)
        create_visits!(person)
        create_visas!(person)
      end

      success(payload_for(user, person))
    rescue InvalidDestination
      failure
    rescue ActiveRecord::RecordInvalid => e
      @errors << {
        code: 'record_invalid',
        field: e.record.class.name.underscore,
        message: e.record.errors.full_messages.to_sentence
      }
      failure
    rescue ArgumentError => e
      @errors << { code: 'invalid_input', field: 'base', message: e.message }
      failure
    end

    private

    attr_reader :params, :url_helpers, :base_url

    def tracking_preference
      user_params.fetch('visa_tracking_enabled', false)
    end

    def validate_required_params
      if user_params['passport'].blank?
        add_error(code: 'missing_passport', field: 'user.passport',
                  message: 'A passport code is required. Ask the traveller and use list_supported_passports.')
      elsif !PassportCatalog.find_by_code(user_params['passport'])
        add_error(code: 'invalid_input', field: 'user.passport',
                  message: 'Unknown passport code. Choose a passport from list_supported_passports.')
      end

      unless [true, false].include?(tracking_preference)
        add_error(code: 'invalid_input', field: 'user.visa_tracking_enabled', message: 'Use true or false, or omit this setting.')
      end

      validate_collection_shape(
        key: 'trips',
        required: true,
        missing_code: 'missing_trips',
        invalid_code: 'invalid_trips',
        too_many_code: 'too_many_trips',
        max: MAX_TRIPS
      )
      validate_collection_shape(
        key: 'visas',
        required: false,
        invalid_code: 'invalid_visas',
        too_many_code: 'too_many_visas',
        max: MAX_VISAS
      )
      return if @errors.any?

      visas.each_with_index do |visa, index|
        limit = visa['no_entries']
        next if limit.is_a?(Integer) && limit.between?(0, Visa::MAX_ENTRIES)

        add_error(code: 'invalid_input', field: "visas[#{index}].no_entries",
                  message: "Provide an integer from 0 to #{Visa::MAX_ENTRIES}. Use 0 only for unlimited entries. Omit the visa if unknown.")
      end
    end

    def create_guest_user!
      passport = PassportCategory.resolve(user_params['passport'])
      first_name = user_params['first_name'].presence || 'Guest'
      last_name = user_params['last_name'].presence || 'Traveler'

      User.create!(
        guest: true,
        email: guest_email,
        password: Devise.friendly_token[0, 20],
        first_name: first_name,
        last_name: last_name,
        initial_passport: passport
      )
    end

    def create_visits!(person)
      trips.each_with_index do |trip, index|
        country = find_country!(trip['country_code'], "trips[#{index}].country_code")
        person.visits.create!(
          country: country,
          entry_date: parse_date!(trip['entry_date'], "trips[#{index}].entry_date"),
          exit_date: parse_date!(trip['exit_date'], "trips[#{index}].exit_date")
        )
      end
    end

    def create_visas!(person)
      visas.each_with_index do |visa, index|
        person.visas.create!(
          visa_type: visa['visa_type'].presence || 'S',
          start_date: parse_date!(visa['start_date'], "visas[#{index}].start_date"),
          end_date: parse_date!(visa['end_date'], "visas[#{index}].end_date"),
          no_entries: visa.fetch('no_entries')
        )
      end
    end

    def payload_for(user, person)
      calc = Schengen::Days::Calculator.new(person)
      days = calc.calculated_days
      final_day = final_calculated_day(days, person)
      reference_date = final_day&.the_date&.iso8601
      token = user.signed_id(purpose: :agent_calculation, expires_in: 30.days)
      view_url = "#{base_url}#{calendar_path_for(person, token)}"

      passport = PassportCatalog.find_by_code(person.passport.code, locale: :en)
      guidance = guidance_for(passport)
      if passport.freedom_of_movement
        status = 'not_applicable'
        summary = 'The standard Schengen 90/180-day limit does not apply to this passport.'
      else
        days_used = final_day&.schengen_days_count || 0
        # The exit balance differs from a future stay as earlier days expire.
        days_remaining = [90 - days_used, 0].max
        overstay = calc.schengen_overstay?
        overstay_days = calc.total_overstay_days
        peak_window_excess_days = calc.peak_window_excess_days
        next_entry_on = calc.next_entry_days.first&.the_date
        if next_entry_on && calc.recent_schengen_overstay?(before: next_entry_on)
          reentry_caution = I18n.t('days.reentry_caution', locale: :en)
        end
        status = status_for(calc, days_used)
        summary = summary_for(days_used, days_remaining, overstay_days, peak_window_excess_days)
      end

      trips = person.visits.to_a
      gibraltar_guidance = gibraltar_guidance_for(trips)
      {
        calculation_id: token,
        status: status,
        passport_guidance: guidance,
        gibraltar_guidance: gibraltar_guidance,
        reference_date: reference_date,
        days_used: days_used,
        days_remaining: days_remaining,
        overstay: overstay,
        overstay_days: overstay_days,
        peak_window_excess_days: peak_window_excess_days,
        next_entry_date: next_entry_on&.iso8601,
        reentry_caution: reentry_caution,
        summary: summary,
        user_message: user_message_for(summary, view_url, reference_date:, reentry_caution:, guidance:, gibraltar_guidance:),
        web_url: view_url,
        claim_url: view_url,
        person: {
          first_name: person.first_name,
          last_name: person.last_name,
          passport: person.passport.code,
          visa_tracking_enabled: person.visa_tracking?
        },
        trips: trips.map { |visit| visit_payload(visit) }
      }
    end

    def guidance_for(passport)
      I18n.with_locale(:en) do
        {
          requirement: passport.requirement,
          freedom_of_movement: passport.freedom_of_movement,
          message: passport.guidance_message,
          conditions: passport.active_conditions.map { |note| note.slice('id', 'text', 'url') },
          verify: I18n.t('passports.verify'),
          official_url: PassportCatalog.official_guidance_url,
          guide_url: base_url + url_helpers.passport_guide_path(locale: :en, passport: passport.guide_slug)
        }
      end
    end

    def final_calculated_day(days, person)
      last_exit_date = person.visits.maximum(:exit_date)
      days.find { |day| day.the_date == last_exit_date } || days.max_by(&:the_date)
    end

    def calendar_path_for(_person, token)
      url_helpers.calculation_link_path(token)
    end

    def status_for(calc, days_used)
      return 'overstay' if calc.schengen_overstay?
      return 'warning' if days_used >= 80

      'safe'
    end

    def summary_for(days_used, days_remaining, overstay_days, peak)
      if overstay_days.positive?
        "The recorded trips include #{overstay_days} #{'day'.pluralize(overstay_days)} over the limit in total. " \
          "The largest excess was #{peak} #{'day'.pluralize(peak)} in a single 180-day window. " \
          "At final departure, #{days_used} #{'day'.pluralize(days_used)} used, #{days_remaining} #{'day'.pluralize(days_remaining)} remaining."
      elsif days_remaining.zero?
        'The recorded trips use all 90 Schengen days.'
      else
        "The recorded trips use #{days_used} Schengen #{'day'.pluralize(days_used)}, with #{days_remaining} #{'day'.pluralize(days_remaining)} remaining."
      end
    end

    def gibraltar_guidance_for(trips)
      return unless trips.any? { |trip| Schengen::ShortStayRule.gibraltar_guidance?(trip.country, trip.exit_date) }

      { message: I18n.t('visits.gibraltar_scope', locale: :en), official_url: Schengen::ShortStayRule::GIBRALTAR_GUIDANCE_URL }
    end

    def user_message_for(summary, view_url, reference_date:, reentry_caution:, guidance:, gibraltar_guidance:)
      reference = "Totals as of #{reference_date} (end of the last recorded trip)." if reference_date
      link_message = "You can view, review, edit, or save a private copy by opening and confirming this one-use link: #{view_url}"
      [reference, summary, reentry_caution, guidance[:message], guidance[:verify],
       guidance[:guide_url], gibraltar_guidance&.dig(:message), gibraltar_guidance&.dig(:official_url),
       'Check visa and other entry requirements separately.', link_message].compact.join(' ')
    end

    def visit_payload(visit)
      {
        country_code: visit.country.country_code,
        country_name: visit.country.name,
        entry_date: visit.entry_date.iso8601,
        exit_date: visit.exit_date.iso8601,
        schengen: visit.schengen_membership_entry_date.present?,
        counts_toward_90_180: !visit.person.freedom_of_movement? && visit.schengen?,
        days: visit.no_days
      }
    end

    def user_params
      params['user'].is_a?(Hash) ? params['user'] : {}
    end

    def trips
      normalized_collection('trips')
    end

    def visas
      normalized_collection('visas')
    end

    def validate_collection_shape(key:, invalid_code:, too_many_code:, max:, required: false, missing_code: nil)
      value = params[key]
      if value.nil?
        add_error(code: missing_code, field: key, message: "At least one #{key.singularize} is required.") if required
        return
      end

      unless value.is_a?(Array)
        add_error(
          code: invalid_code,
          field: key,
          message: "#{key.humanize} must be an array of objects."
        )
        return
      end

      if value.empty?
        add_error(code: missing_code, field: key, message: "At least one #{key.singularize} is required.") if required
        return
      end

      invalid_index = value.find_index { |item| !collection_item_hash?(item) }
      if invalid_index
        add_error(
          code: invalid_code,
          field: "#{key}[#{invalid_index}]",
          message: "Each #{key.singularize} must be an object."
        )
        return
      end

      return unless value.length > max

      add_error(
        code: too_many_code,
        field: key,
        message: "Too many #{key}. Maximum is #{max}.",
        limit: max,
        received: value.length
      )
    end

    def normalized_collection(key)
      value = params[key]
      return [] unless value.is_a?(Array)

      value.map { |item| item.is_a?(ActionController::Parameters) ? item.to_h : item }
    end

    def collection_item_hash?(item)
      item.is_a?(Hash) || item.is_a?(ActionController::Parameters)
    end

    def find_country!(code, field)
      country = Country.find_by(country_code: code.to_s.upcase)
      return country if country

      add_error(code: 'invalid_input', field: field, message: "Invalid #{field}. Use list_supported_countries for destinations.")
      raise InvalidDestination
    end

    def parse_date!(value, field)
      raise ArgumentError, "#{field} is required" if value.blank?

      Date.iso8601(value.to_s)
    rescue Date::Error
      raise ArgumentError, "#{field} must be an ISO 8601 date"
    end

    def guest_email
      "agent_guest_#{Time.now.to_i}_#{SecureRandom.hex(6)}@example.com"
    end

    def add_error(error = nil, **attributes)
      error ||= attributes
      @errors << error
    end

    def success(payload)
      Result.new(success?: true, payload: payload, errors: [])
    end

    def failure
      Result.new(success?: false, payload: nil, errors: @errors)
    end
  end
end
