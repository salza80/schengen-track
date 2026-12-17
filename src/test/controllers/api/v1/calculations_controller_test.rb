require 'test_helper'
require 'minitest/mock'
require 'securerandom'

module Api
  module V1
    class CalculationsControllerTest < ActionDispatch::IntegrationTest
      test 'tracking requires an actual boolean when supplied' do
        assert_no_difference 'User.count' do
          [nil, 'false', 1].each do |value|
            payload = calculation_payload.merge(user: { passport: 'IN', visa_tracking_enabled: value })
            post api_v1_calculations_path, params: payload, as: :json
            assert_response 422
            assert_equal 'user.visa_tracking_enabled', response.parsed_body.dig('errors', 0, 'field')
          end
        end
      end

      test 'tracking opt-in respects the selected passport' do
        { 'UA' => true, 'US' => false, 'DE' => false }.each do |code, enabled|
          payload = calculation_payload.merge(user: { passport: code, visa_tracking_enabled: true })
          post api_v1_calculations_path, params: payload, as: :json
          assert_response :created
          assert_equal enabled, response.parsed_body.dig('person', 'visa_tracking_enabled')
          source = AgentCalculations::Claim.find_available_source!(response.parsed_body.fetch('calculation_id'))
          assert_equal enabled, source.people.sole.visa_tracking_enabled
        end
      end

      test 'a missing visa limit is not silently saved as unlimited' do
        visas = [
          { start_date: '2026-07-01', end_date: '2026-07-10', no_entries: 1 },
          { start_date: '2026-07-11', end_date: '2026-07-20' }
        ]
        assert_no_difference %w[User.count Person.count Visit.count Visa.count] do
          post api_v1_calculations_path, params: calculation_payload.merge(visas: visas), as: :json
        end
        assert_response 422
        assert_equal 'visas[1].no_entries', response.parsed_body.dig('errors', 0, 'field')
      end

      test 'explicit visa entry limits persist without changing the day calculation' do
        [0, 1, 2_147_483_647].each do |limit|
          visa = { start_date: '2026-07-01', end_date: '2026-07-31', no_entries: limit }
          post api_v1_calculations_path, params: calculation_payload.merge(visas: [visa]), as: :json
          assert_response :created
          body = response.parsed_body
          assert_equal [20, 70], body.values_at('days_used', 'days_remaining')
          source = AgentCalculations::Claim.find_available_source!(body.fetch('calculation_id'))
          assert_equal limit, source.people.sole.visas.sole.entry_limit
        end
      end

      test 'creates a guest calculation and returns structured results with a web URL' do
        assert_difference('User.count', 1) do
          assert_difference('Visit.count', 1) do
            post api_v1_calculations_path,
                 params: calculation_payload,
                 as: :json
          end
        end

        assert_response :created

        body = JSON.parse(response.body)
        assert_equal 'safe', body['status']
        assert_equal 20, body['days_used']
        assert_equal 70, body['days_remaining']
        assert_equal false, body['overstay']
        assert_match %r{\Ahttp://www.example.com/calculations/[^/?]+\z}, body['web_url']
        refute_includes body['web_url'], 'year='
        refute_includes body['web_url'], 'month='
        refute_includes body['web_url'], 'day='
        refute_includes body['web_url'], 'guest_calculation='
        assert_equal body['web_url'], body['claim_url']
        assert_includes body['user_message'], body['web_url']
        assert_includes body['user_message'], 'view, review, edit, or save'
        assert_equal 'US', body.dig('person', 'passport')
        refute body.fetch('person').key?('nationality')
        assert_equal 'DE', body.dig('trips', 0, 'country_code')

        user = User.order(:created_at).last
        guest_token = URI.parse(body['web_url']).path.split('/').last
        assert_equal guest_token, body['calculation_id']
        refute_equal "guest_#{user.id}", body['calculation_id']
        assert user.is_guest?
        assert_match(/\Aagent_guest_/, user.email)
      end

      test 'counts Gibraltar for ordinary short stays across passports without marking it a member' do
        Country.create!(country_code: 'GI', name: 'Gibraltar', continent: countries(:Germany).continent,
                        EU_member_state: false)
        trips = [
          { country_code: 'DE', entry_date: '2026-08-01', exit_date: '2026-10-29' },
          { country_code: 'GI', entry_date: '2026-10-30', exit_date: '2026-10-30' }
        ]
        %w[GB CA IN DE].each do |passport|
          params = calculation_payload.merge(user: { passport: passport }, trips: trips)
          post api_v1_calculations_path, params: params, as: :json
          assert_response :created
          body = response.parsed_body
          if passport == 'DE'
            assert_equal 'not_applicable', body.fetch('status')
            assert_nil body['days_used']
          else
            assert_equal [91, 0, 1, 1], body.values_at('days_used', 'days_remaining', 'overstay_days', 'peak_window_excess_days')
          end
          assert_equal [false, passport != 'DE'], body.fetch('trips').last.values_at('schengen', 'counts_toward_90_180')
          assert_includes body.fetch('user_message'), Country::GIBRALTAR_GUIDANCE_URL
        end
      end

      test 'dates historical totals by the final trip and dates re-entry by the last Schengen stay' do
        params = calculation_payload.merge(trips: [
          { country_code: 'DE', entry_date: '2026-01-01', exit_date: '2026-01-10' },
          { country_code: 'AU', entry_date: '2026-01-11', exit_date: '2026-01-20' }
        ])
        travel_to Time.zone.local(2026, 12, 1) do
          post api_v1_calculations_path, params: params, as: :json
        end

        assert_response :created
        body = response.parsed_body
        assert_equal '2026-01-20', body['reference_date']
        assert_equal 10, body['days_used']
        assert_equal 80, body['days_remaining']
        assert_equal '2026-01-11', body['next_entry_date']
        assert_equal 'The recorded trips use 10 Schengen days, with 80 days remaining.', body['summary']
        assert_includes body['user_message'], 'Totals as of 2026-01-20 (end of the last recorded trip).'
      end

      test 'returns a re-entry caution when the recent overstay follows an older one' do
        params = calculation_payload.merge(trips: [
          { country_code: 'DE', entry_date: '2025-01-01', exit_date: '2025-04-01' },
          { country_code: 'DE', entry_date: '2026-01-01', exit_date: '2026-04-01' }
        ])
        post api_v1_calculations_path, params: params, as: :json

        assert_response :created
        body = response.parsed_body
        assert_equal 'overstay', body['status']
        assert_equal 2, body['overstay_days']
        assert_equal 1, body['peak_window_excess_days']
        assert_equal '2026-07-01', body['next_entry_date']
        assert_equal I18n.t('days.reentry_caution', locale: :en), body['reentry_caution']
        assert_includes body['user_message'], body['reentry_caution']
      end

      test 'keeps historical overstays without a re-entry caution after one year' do
        params = calculation_payload.merge(trips: [
          { country_code: 'DE', entry_date: '2026-01-01', exit_date: '2026-04-01' },
          { country_code: 'DE', entry_date: '2027-04-03', exit_date: '2027-04-04' }
        ])
        post api_v1_calculations_path, params: params, as: :json

        assert_response :created
        body = response.parsed_body
        assert_equal 'overstay', body['status']
        assert_equal '2027-04-05', body['next_entry_date']
        assert_equal [1, 1, 2, 88], body.values_at('overstay_days', 'peak_window_excess_days', 'days_used', 'days_remaining')
        assert_includes body['summary'], '88 days remaining'
        assert_nil body['reentry_caution']
      end

      test 'tracks successful agent api calculation event' do
        tracked = []

        with_analytics_tracking_stub(tracked) do
          post api_v1_calculations_path,
               params: calculation_payload,
               as: :json
        end

        assert_response :created
        assert_equal 'agent_api_calculation_created', tracked.dig(0, 0)
        assert_equal 'safe', tracked.dig(0, 1, :status)
        assert_equal 1, tracked.dig(0, 1, :trip_count)
        assert_equal 'api', tracked.dig(0, 1, :source)
      end

      test 'tracks mcp source when calculation came from mcp lambda' do
        tracked = []

        with_agent_auth_secret('agent-secret') do
          with_analytics_tracking_stub(tracked) do
            post api_v1_calculations_path,
                 params: calculation_payload,
                 headers: mcp_headers(secret: 'agent-secret'),
                 as: :json
          end
        end

        assert_response :created
        assert_equal 'agent_api_calculation_created', tracked.dig(0, 0)
        assert_equal 'mcp', tracked.dig(0, 1, :source)
      end

      test 'does not trust cloudfront origin auth as mcp agent auth' do
        tracked = []

        with_temporary_env('SCHENGEN_AGENT_AUTH_HEADER', nil) do
          with_temporary_env('CLOUDFRONT_ORIGIN_AUTH_HEADER', 'origin-secret') do
            with_analytics_tracking_stub(tracked) do
              post api_v1_calculations_path,
                   params: calculation_payload,
                   headers: mcp_headers(secret: 'origin-secret'),
                   as: :json
            end
          end
        end

        assert_response :created
        assert_equal 'agent_api_calculation_created', tracked.dig(0, 0)
        assert_equal 'api', tracked.dig(0, 1, :source)
      end

      test 'does not trust spoofed mcp source header without agent auth' do
        tracked = []

        with_agent_auth_secret('agent-secret') do
          with_analytics_tracking_stub(tracked) do
            post api_v1_calculations_path,
                 params: calculation_payload,
                 headers: {
                   'X-Schengen-Agent-Source' => 'mcp',
                   'X-Schengen-Agent-Client-Id' => 'spoofed-client'
                 },
                 as: :json
          end
        end

        assert_response :created
        assert_equal 'agent_api_calculation_created', tracked.dig(0, 0)
        assert_equal 'api', tracked.dig(0, 1, :source)
      end

      test 'does not compare mismatched agent auth lengths' do
        tracked = []

        with_agent_auth_secret('agent-secret') do
          ActiveSupport::SecurityUtils.stub(:secure_compare, ->(_provided, _expected) { raise 'secure_compare should not be called' }) do
            with_analytics_tracking_stub(tracked) do
              post api_v1_calculations_path,
                   params: calculation_payload,
                   headers: mcp_headers(secret: 'short'),
                   as: :json
            end
          end
        end

        assert_response :created
        assert_equal 'agent_api_calculation_created', tracked.dig(0, 0)
        assert_equal 'api', tracked.dig(0, 1, :source)
      end

      test 'tracks rejected agent api calculation event' do
        tracked = []

        with_analytics_tracking_stub(tracked) do
          post api_v1_calculations_path,
               params: calculation_payload.deep_merge(trips: [{ country_code: 'XX' }]),
               as: :json
        end

        assert_response :unprocessable_entity
        assert_equal 'agent_api_calculation_rejected', tracked.dig(0, 0)
        assert_equal 1, tracked.dig(0, 1, :error_count)
        assert_equal 'api', tracked.dig(0, 1, :source)
      end

      test 'returned web URL restores the guest calculation in the website' do
        post api_v1_calculations_path,
             params: calculation_payload,
             as: :json

        body = JSON.parse(response.body)
        uri = URI.parse(body['web_url'])

        get uri.request_uri

        assert_response :success
        assert_nil session[:guest_user_id]
        post claim_calculation_path, params: { token: body['calculation_id'] }
        assert_response :see_other
        assert_equal User.order(:created_at).last.id, session[:guest_user_id]
        refute_includes response.location, 'guest_calculation='
        assert_includes response.location, 'year=2026'
        assert_includes response.location, 'month=7'
        assert_includes response.location, 'day=1'

        follow_redirect!

        assert_response :success
        assert_equal User.order(:created_at).last.id, session[:guest_user_id]
      end

      test 'guest calculation link without date params redirects to first entry date' do
        post api_v1_calculations_path,
             params: calculation_payload,
             as: :json

        guest_token = JSON.parse(response.body).fetch('calculation_id')

        get days_path(locale: I18n.default_locale, guest_calculation: guest_token)

        assert_response :redirect
        assert_redirected_to calculation_link_path(guest_token)
        assert_nil session[:guest_user_id]
        follow_redirect!
        assert_response :success
        post claim_calculation_path, params: { token: guest_token }
        assert_response :see_other
        refute_includes response.location, 'guest_calculation='
        assert_includes response.location, 'year=2026'
        assert_includes response.location, 'month=7'
        assert_includes response.location, 'day=1'

        follow_redirect!

        assert_response :success
        assert_select '#calendar-scroll-target[data-month="7"][data-day="1"]', 1
        assert_select '.calendar-year-nav', /2026/
      end

      test 'short calculation link redirects to first entry date' do
        post api_v1_calculations_path,
             params: calculation_payload,
             as: :json

        user = User.order(:created_at).last
        token = user.signed_id(purpose: :agent_calculation)

        get calculation_link_path(token)

        assert_response :success
        assert_nil session[:guest_user_id]
        post claim_calculation_path, params: { token: token }
        assert_response :see_other
        refute_equal user.id, session[:guest_user_id]
        assert_includes response.location, 'year=2026'
        assert_includes response.location, 'month=7'
        assert_includes response.location, 'day=1'
      end

      test 'short calculation link rejects non-guest tokens' do
        user = users(:Sally)
        token = user.signed_id(purpose: :agent_calculation)

        get calculation_link_path(token)

        assert_redirected_to root_path(locale: I18n.default_locale)
        assert_equal I18n.t('calculation_claim.invalid'), flash[:alert]
        refute_equal user.id, session[:guest_user_id]
        refute_equal user.people.first.id, session[:current_person_id]
      end

      test 'guest calculation param does not restore session on non-get requests' do
        current_guest = User.create!(
          guest: true,
          email: "current_guest_#{SecureRandom.hex(8)}@example.com",
          password: Devise.friendly_token[0, 20],
          first_name: 'Current',
          last_name: 'Guest',
          initial_passport: passport_categories(:passport_US)
        )
        current_guest = import_guest_calculation(current_guest)
        current_guest_id = current_guest.id
        current_person = current_guest.people.first
        assert_response :redirect
        agent_guest = User.create!(
          guest: true,
          email: "agent_guest_#{SecureRandom.hex(8)}@example.com",
          password: Devise.friendly_token[0, 20],
          first_name: 'Agent',
          last_name: 'Guest',
          initial_passport: passport_categories(:passport_US)
        )
        token = agent_guest.signed_id(purpose: :agent_calculation)

        post set_current_person_path(
          current_person,
          locale: I18n.default_locale,
          guest_calculation: token
        )

        assert_response :redirect
        assert_equal current_guest_id, session[:guest_user_id]
        assert_equal current_person.id, session[:current_person_id]
      end

      test 'invalid guest calculation param remains anonymous' do
        assert_no_difference(['User.count', 'Person.count']) do
          get days_path(locale: I18n.default_locale, guest_calculation: 'invalid-token')
        end

        assert_redirected_to calculation_link_path('invalid-token')
        assert_nil session[:guest_user_id]
        assert_nil session[:current_person_id]
      end

      test 'creates a public guest calculation without accepting user email or bearer token' do
        post api_v1_calculations_path,
             params: calculation_payload.deep_merge(user: { email: 'traveler@example.com' }),
             as: :json

        assert_response :created

        body = JSON.parse(response.body)
        assert_equal 'safe', body['status']
        assert_match %r{\Ahttp://www.example.com/calculations/[^/?]+\z}, body['web_url']
        assert_match(/\Aagent_guest_/, User.order(:created_at).last.email)
      end

      test 'returns machine readable validation errors' do
        assert_no_difference('User.count') do
          post api_v1_calculations_path,
               params: calculation_payload.deep_merge(trips: [{ country_code: 'XX' }]),
               as: :json
        end

        assert_response :unprocessable_entity

        error = JSON.parse(response.body).fetch('errors').first
        assert_equal 'invalid_input', error['code']
        assert_equal 'trips[0].country_code', error['field']
        assert_match(/country_code/, error['message'])
      end

      test 'rejects arrays in place of a traveller object' do
        [[], [{ passport: 'US' }]].each do |user|
          post api_v1_calculations_path, params: calculation_payload.merge(user: user), as: :json
          assert_response :unprocessable_entity
          error = response.parsed_body.fetch('errors').first
          assert_equal 'user.passport', error.fetch('field')
          assert_includes error.fetch('message'), 'list_supported_passports'
        end
      end

      test 'an old nationality field cannot select a passport' do
        assert_no_difference('User.count') do
          post api_v1_calculations_path, params: calculation_payload.merge(user: { nationality: 'US' }), as: :json
        end
        assert_response :unprocessable_entity
        assert_equal 'missing_passport', response.parsed_body.dig('errors', 0, 'code')
        assert_equal 'user.passport', response.parsed_body.dig('errors', 0, 'field')
      end

      test 'returns structured validation error for missing passport' do
        assert_no_difference('User.count') do
          post api_v1_calculations_path,
               params: calculation_payload.deep_merge(user: { passport: nil }),
               as: :json
        end

        assert_response :unprocessable_entity

        error = JSON.parse(response.body).fetch('errors').first
        assert_equal 'missing_passport', error['code']
        assert_equal 'user.passport', error['field']
        assert_match(/list_supported_passports/, error['message'])
      end

      test 'rejects object-shaped trips without creating a guest account' do
        tracked = []

        assert_no_difference('User.count') do
          with_analytics_tracking_stub(tracked) do
            post api_v1_calculations_path,
                 params: calculation_payload.merge(
                   trips: {
                     country_code: 'DE',
                     entry_date: '2026-07-01',
                     exit_date: '2026-07-20'
                   }
                 ),
                 as: :json
          end
        end

        assert_response :unprocessable_entity

        error = JSON.parse(response.body).dig('errors', 0)
        assert_equal 'invalid_trips', error['code']
        assert_equal 'trips', error['field']
        assert_match(/array of objects/, error['message'])
        assert_nil tracked.dig(0, 1, :trip_count)
      end

      test 'rejects object-shaped visas without creating a guest account' do
        assert_no_difference('User.count') do
          post api_v1_calculations_path,
               params: calculation_payload.merge(
                 visas: {
                   visa_type: 'S',
                   start_date: '2026-01-01',
                   end_date: '2026-12-31',
                   no_entries: 0
                 }
               ),
               as: :json
        end

        assert_response :unprocessable_entity

        error = JSON.parse(response.body).dig('errors', 0)
        assert_equal 'invalid_visas', error['code']
        assert_equal 'visas', error['field']
        assert_match(/array of objects/, error['message'])
      end

      test 'rejects too many trips before creating a guest account' do
        too_many_trips = Array.new(AgentCalculations::Create::MAX_TRIPS + 1) do
          {
            country_code: 'DE',
            entry_date: '2026-07-01',
            exit_date: '2026-07-01'
          }
        end

        assert_no_difference('User.count') do
          post api_v1_calculations_path,
               params: calculation_payload.merge(trips: too_many_trips),
               as: :json
        end

        assert_response :unprocessable_entity

        error = JSON.parse(response.body).dig('errors', 0)
        assert_equal 'too_many_trips', error['code']
        assert_equal AgentCalculations::Create::MAX_TRIPS, error['limit']
        assert_equal AgentCalculations::Create::MAX_TRIPS + 1, error['received']
        assert_match(/Too many trips/, error['message'])
      end

      test 'rejects too many visas before creating a guest account' do
        too_many_visas = Array.new(AgentCalculations::Create::MAX_VISAS + 1) do
          {
            visa_type: 'S',
            start_date: '2026-01-01',
            end_date: '2026-12-31',
            no_entries: 0
          }
        end

        assert_no_difference('User.count') do
          post api_v1_calculations_path,
               params: calculation_payload.merge(visas: too_many_visas),
               as: :json
        end

        assert_response :unprocessable_entity

        error = JSON.parse(response.body).dig('errors', 0)
        assert_equal 'too_many_visas', error['code']
        assert_equal AgentCalculations::Create::MAX_VISAS, error['limit']
        assert_equal AgentCalculations::Create::MAX_VISAS + 1, error['received']
        assert_match(/Too many visas/, error['message'])
      end

      test 'rejects oversized request bodies' do
        post api_v1_calculations_path,
             params: { padding: 'x' * (Api::V1::CalculationsController::MAX_REQUEST_BYTES + 1) }.to_json,
             headers: { 'CONTENT_TYPE' => 'application/json' }

        assert_response :content_too_large

        error = JSON.parse(response.body).dig('errors', 0)
        assert_equal 'payload_too_large', error['code']
        assert_equal Api::V1::CalculationsController::MAX_REQUEST_BYTES, error['limit']
        assert_operator error['received'], :>, Api::V1::CalculationsController::MAX_REQUEST_BYTES
        assert_match(/Request body is too large/, error['message'])
      end

      test 'rejects oversized malformed json without parsing request params' do
        tracked = []
        body = '{"padding":"' + ('x' * (Api::V1::CalculationsController::MAX_REQUEST_BYTES + 1))

        with_analytics_tracking_stub(tracked) do
          post api_v1_calculations_path,
               params: body,
               headers: { 'CONTENT_TYPE' => 'application/json' }
        end

        assert_response :content_too_large

        error = JSON.parse(response.body).dig('errors', 0)
        assert_equal 'payload_too_large', error['code']
        assert_equal 'agent_api_payload_too_large', tracked.dig(0, 0)
        assert_equal 1, tracked.dig(0, 1, :error_count)
        assert_equal 'payload_too_large', tracked.dig(0, 1, :first_error_code)
        assert_nil tracked.dig(0, 1, :trip_count)
        assert_equal 'api', tracked.dig(0, 1, :source)
      end

      [PG::UndefinedTable, PG::ConnectionBad].each do |error_class|
        test "returns 503 without persisting records when the limiter raises #{error_class}" do
          fake_connection = Object.new
          fake_connection.define_singleton_method(:exec_params) { |*| raise error_class, 'sensitive database details' }
          assert_no_difference(['User.count', 'Person.count', 'Visit.count', 'Visa.count']) do
            ActiveRecord::Base.connection.stub(:raw_connection, fake_connection) do
              post api_v1_calculations_path, params: calculation_payload, as: :json
            end
          end
          assert_response :service_unavailable
          assert_equal 'service_unavailable', response.parsed_body.dig('errors', 0, 'code')
          assert_equal '60', response.headers['Retry-After']
          assert_includes response.headers['Cache-Control'], 'no-store'
          assert_nil response.headers['RateLimit-Remaining']
          refute_includes response.body, 'sensitive database details'
        end
      end

      test 'an actually missing rate-limit table returns 503 before calculation creation' do
        assert_no_difference(['User.count', 'Person.count', 'Visit.count', 'Visa.count']) do
          ActiveRecord::Base.transaction(requires_new: true) do
            ActiveRecord::Base.connection.execute('ALTER TABLE api_rate_limits RENAME TO unavailable_api_rate_limits')
            post api_v1_calculations_path, params: calculation_payload, as: :json
            assert_response :service_unavailable
            assert_equal 'service_unavailable', response.parsed_body.dig('errors', 0, 'code')
            # Roll back the renamed table and the failed PostgreSQL statement.
            raise ActiveRecord::Rollback
          end
        end
      end

      test 'rate limits calculation requests by ip' do
        tracked = []

        with_calculation_rate_limit(2) do
          with_analytics_tracking_stub(tracked) do
            2.times do
              post api_v1_calculations_path,
                   params: calculation_payload,
                   as: :json

              assert_response :created
            end

            assert_no_difference('User.count') do
              post api_v1_calculations_path,
                   params: calculation_payload,
                   as: :json
            end
          end
        end

        assert_response :too_many_requests

        error = JSON.parse(response.body).dig('errors', 0)
        assert_equal 'rate_limited', error['code']
        assert_equal 2, error['limit']
        assert_equal Api::V1::CalculationsController::RATE_LIMIT_PERIOD.to_i, error['period_seconds']
        assert_equal '0', response.headers['RateLimit-Remaining']
        assert_equal '2', response.headers['RateLimit-Limit']

        event_name, event_params = tracked.last
        assert_equal 'agent_api_rate_limited', event_name
        assert_equal 'rate_limited', event_params[:first_error_code]
        assert_equal 2, event_params[:limit]
        assert_equal 0, event_params[:remaining]
        assert_equal Api::V1::CalculationsController::RATE_LIMIT_PERIOD.to_i, event_params[:period_seconds]
        assert_equal 1, event_params[:trip_count]
        assert_equal 'api', event_params[:source]
      end

      test 'rate limits trusted mcp requests by original caller id' do
        tracked = []
        client_a = "client-a-#{SecureRandom.hex(4)}"
        client_b = "client-b-#{SecureRandom.hex(4)}"

        with_calculation_rate_limit(1) do
          with_agent_auth_secret('agent-secret') do
            with_analytics_tracking_stub(tracked) do
              post api_v1_calculations_path,
                   params: calculation_payload,
                   headers: mcp_headers(client_id: client_a, secret: 'agent-secret'),
                   as: :json

              assert_response :created

              post api_v1_calculations_path,
                   params: calculation_payload,
                   headers: mcp_headers(client_id: client_b, secret: 'agent-secret'),
                   as: :json

              assert_response :created

              assert_no_difference('User.count') do
                post api_v1_calculations_path,
                     params: calculation_payload,
                     headers: mcp_headers(client_id: client_a, secret: 'agent-secret'),
                     as: :json
              end
            end
          end
        end

        assert_response :too_many_requests

        error = JSON.parse(response.body).dig('errors', 0)
        assert_equal 'rate_limited', error['code']
        assert_equal 1, error['limit']

        event_name, event_params = tracked.last
        assert_equal 'agent_api_rate_limited', event_name
        assert_equal 'mcp', event_params[:source]
      end

      test 'documents the API for agents' do
        get api_docs_path

        assert_response :success

        body = JSON.parse(response.body)
        assert_equal 'Schengen Calculator API', body['name']
        assert_includes body['agent_instruction'], 'show the returned web_url or claim_url to the user'
        assert_equal 'POST', body.dig('endpoints', 0, 'method')
        assert_includes body.dig('endpoints', 0, 'purpose'), 'show the user'
      end

      test 'serves openapi json through rails routing' do
        get '/openapi.json'

        assert_response :success
        assert_equal 'application/json', response.media_type
        schema = JSON.parse(response.body)
        error_properties = schema.dig('components', 'schemas', 'ErrorResponse', 'properties', 'errors', 'items', 'properties')

        schemas = schema.fetch('components').fetch('schemas')
        visa = schemas.dig('CalculationRequest', 'properties', 'visas', 'items')
        assert_includes visa.fetch('required'), 'no_entries'
        assert_equal [0, Visa::MAX_ENTRIES], visa.dig('properties', 'no_entries').values_at('minimum', 'maximum')
        user = schemas.dig('CalculationRequest', 'properties', 'user')
        person = schemas.dig('CalculationResponse', 'properties', 'person')
        assert_equal false, user.dig('properties', 'visa_tracking_enabled', 'default')
        refute_includes user.fetch('required'), 'visa_tracking_enabled'
        [user, person].each do |traveller|
          assert_equal 'boolean', traveller.dig('properties', 'visa_tracking_enabled', 'type')
          assert_includes traveller.fetch('required'), 'passport'
          assert_equal 'string', traveller.dig('properties', 'passport', 'type')
          refute traveller.fetch('properties').key?('nationality')
        end
        assert_equal '3.1.0', schema['openapi']
        assert_equal '/', schema.dig('servers', 0, 'url')
        assert_equal 'integer', error_properties.dig('period_seconds', 'type')
        assert_equal 'date-time', error_properties.dig('reset_at', 'format')
        assert_includes error_properties.dig('code', 'examples'), 'invalid_input'
        assert_includes error_properties.dig('code', 'examples'), 'record_invalid'
      end

      private

      def with_analytics_tracking_stub(tracked)
        original = Analytics::GoogleMeasurementProtocol.method(:track)
        Analytics::GoogleMeasurementProtocol.define_singleton_method(:track) do |event_name, request:, params:|
          tracked << [event_name, params]
        end
        yield
      ensure
        Analytics::GoogleMeasurementProtocol.define_singleton_method(:track, original)
      end

      def with_calculation_rate_limit(limit)
        original_limit = Api::V1::CalculationsController::RATE_LIMIT
        Api::V1::CalculationsController.send(:remove_const, :RATE_LIMIT)
        Api::V1::CalculationsController.const_set(:RATE_LIMIT, limit)
        yield
      ensure
        Api::V1::CalculationsController.send(:remove_const, :RATE_LIMIT)
        Api::V1::CalculationsController.const_set(:RATE_LIMIT, original_limit)
      end

      def with_agent_auth_secret(secret)
        with_temporary_env('SCHENGEN_AGENT_AUTH_HEADER', secret) { yield }
      end

      def with_temporary_env(key, value)
        original_value = ENV[key]
        value.nil? ? ENV.delete(key) : ENV[key] = value
        yield
      ensure
        original_value.nil? ? ENV.delete(key) : ENV[key] = original_value
      end

      def mcp_headers(client_id: 'mcp-test-client', secret: 'agent-secret')
        {
          'X-Schengen-Agent-Source' => 'mcp',
          'X-Schengen-Agent-Auth' => secret,
          'X-Schengen-Agent-Client-Id' => client_id
        }
      end

      def calculation_payload
        {
          user: {
            first_name: 'Sam',
            last_name: 'Traveler',
            passport: 'US'
          },
          trips: [
            {
              country_code: 'DE',
              entry_date: '2026-07-01',
              exit_date: '2026-07-20'
            }
          ]
        }
      end
    end
  end
end
