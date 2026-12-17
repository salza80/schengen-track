require 'test_helper'

# Only anonymous HTML may be shared. Private data and form tokens must bypass the edge cache.
class PublicPageCalculatorCacheTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActiveSupport::Testing::TimeHelpers

  PUBLIC_PATHS = ['/en/visits', '/en/days?year=2027'].freeze

  test 'cookie-free calculator indexes are public session-free HTML' do
    PUBLIC_PATHS.each do |path|
      reset!
      database_queries = nil
      assert_no_difference(['User.count', 'Person.count', 'Visit.count', 'Visa.count']) do
        database_queries = capture_database_queries do
          get path
        end
      end

      assert_response :success
      assert_empty calculator_record_queries(database_queries),
                   "expected #{path} not to load calculator or country records"
      assert_includes response.headers['Cache-Control'], 'public'
      assert_includes response.headers['Cache-Control'], 's-maxage=2592000'
      assert_includes response.headers['Cache-Control'], 'stale-while-revalidate=604800'
      assert_calculator_vary_headers(public: true)
      assert_nil response.headers['Set-Cookie']
      assert_select 'body[data-public-calculator-page="true"]', count: 1
      assert_select 'meta[name="csrf-token"], input[name="authenticity_token"]', count: 0
      assert_select 'meta[name="robots"][content*="noindex"]', count: 0
      assert_select 'noscript input[type="submit"]', count: 0
      assert_select '#public-user-menu', count: 1
      assert_select '#personDropdown', count: 0
      assert_select '.calendar-current-date', minimum: 1
      assert_select '.calendar-jump-today', minimum: 1
      assert css_select('.calendar-current-date').all? { |node| node.text.strip.empty? },
             'expected public HTML to leave the current date for the browser to populate'
      assert_select '.calendar-jump-today[href="/en/days"]', minimum: 1
      assert_select '.day-cell.current-day', count: 0 if path.start_with?('/en/days')

      canonical_path = path.start_with?('/en/days') ? '/days' : '/visits'
      assert_select "link[rel=\"canonical\"][href=\"https://www.example.com#{canonical_path}\"]", count: 1
    end
  end

  test 'unrelated browser cookies do not disable the shared public response' do
    PUBLIC_PATHS.each do |path|
      reset!
      get path, headers: { 'Cookie' => '_ga=analytics-only; cookie_consent=accepted' }

      assert_response :success
      assert_includes response.headers['Cache-Control'], 'public'
      assert_select 'body[data-public-calculator-page="true"]', count: 1
      assert_nil response.headers['Set-Cookie']
    end
  end

  test 'yearless calendar cache freshness and stale delivery end before the new year' do
    travel_to Time.zone.local(2026, 12, 20, 12, 0, 0) do
      get days_path(locale: :en)

      assert_response :success
      cache_control = response.headers['Cache-Control']
      fresh_ttl = cache_control[/s-maxage=(\d+)/, 1].to_i
      stale_ttl = cache_control[/stale-while-revalidate=(\d+)/, 1].to_i
      seconds_until_new_year = (Time.zone.local(2027, 1, 1) - Time.zone.now).to_i

      assert_operator fresh_ttl, :>, 0
      assert_operator fresh_ttl + stale_ttl, :<=, seconds_until_new_year
      assert_includes cache_control, "stale-if-error=#{stale_ttl}"
    end
  end

  test 'unvalidated cookies cannot change the public calculator response' do
    PUBLIC_PATHS.each do |path|
      ['_schengen_track_session=invalid', 'has_calculator_session=', 'has_calculator_session=attacker-value'].each do |cookie|
        reset!
        get path, headers: { 'Cookie' => cookie }

        assert_response :success
        assert_includes response.headers['Cache-Control'], 'public'
        assert_nil response.headers['Set-Cookie']
        assert_calculator_vary_headers(public: true)
        assert_select 'body[data-public-calculator-page]', count: 1
      end
    end
  end

  test 'public calculator indexes expose accurate search metadata and structured data' do
    get visits_path(locale: :en)

    assert_response :success
    assert_select 'main h1', text: I18n.t('common.travel_planner', locale: :en), count: 1
    assert_select '.planner-lead', text: I18n.t('planner.trip_prompt', locale: :en), count: 1
    visits_schema = json_ld_objects.find { |item| item['@type'] == 'WebPage' }
    assert visits_schema
    assert_equal I18n.t('planner.trip_prompt', locale: :en), visits_schema.dig('mainEntity', 'description')
    assert_equal 'UtilitiesApplication', visits_schema.dig('mainEntity', 'applicationCategory')
    assert_equal ['https://www.example.com/', 'https://www.example.com/visits'],
                 visits_schema.dig('breadcrumb', 'itemListElement').map { |item| item['item'] }

    get days_path(locale: :en, year: 2027, month: 4, day: 12)

    assert_response :success
    assert_select '.calendar-public-intro h1', text: I18n.t('common.travel_planner', locale: :en), count: 1
    assert_select '.calendar-public-intro .planner-lead', text: I18n.t('planner.trip_prompt', locale: :en), count: 1
    schema_types = json_ld_objects.map { |item| item['@type'] }
    assert_includes schema_types, 'WebApplication'
    assert_includes schema_types, 'BreadcrumbList'
    assert_not_includes schema_types, 'FAQPage'
    application_schema = json_ld_objects.find { |item| item['@type'] == 'WebApplication' }
    assert_equal 'UtilitiesApplication', application_schema['applicationCategory']
    breadcrumb_schema = json_ld_objects.find { |item| item['@type'] == 'BreadcrumbList' }
    assert_equal ['https://www.example.com/', 'https://www.example.com/days'],
                 breadcrumb_schema['itemListElement'].map { |item| item['item'] }
  end

  test 'localized calculator breadcrumbs stay within the selected locale' do
    get visits_path(locale: :'pt-BR')

    visits_schema = json_ld_objects.find { |item| item['@type'] == 'WebPage' }
    assert_equal ['https://www.example.com/pt-BR', 'https://www.example.com/pt-BR/visits'],
                 visits_schema.dig('breadcrumb', 'itemListElement').map { |item| item['item'] }

    get days_path(locale: :'pt-BR', year: 2027)

    breadcrumb_schema = json_ld_objects.find { |item| item['@type'] == 'BreadcrumbList' }
    assert_equal ['https://www.example.com/pt-BR', 'https://www.example.com/pt-BR/days'],
                 breadcrumb_schema['itemListElement'].map { |item| item['item'] }
  end

  test 'passport guest and registered sessions receive private calculator pages' do
    patch calculator_preferences_path(locale: :en), params: {
      passport_code: 'IN',
      destination: 'trips'
    }
    assert_includes response_cookie_headers, 'has_calculator_session=1;'
    get private_visits_path(locale: :en)
    assert_private_response

    reset!
    guest = User.create!(
      guest: true,
      email: "cache-guest-#{SecureRandom.hex(6)}@example.com",
      password: 'password',
      first_name: 'Cache',
      last_name: 'Guest',
      initial_passport: passport_categories(:passport_IN)
    )
    guest.people.create!(first_name: 'Cache', last_name: 'Guest', passport_category: passport_categories(:passport_IN), is_primary: true)
    import_guest_calculation(guest)
    follow_redirect!
    assert_private_response

    reset!
    sign_in users(:Sally)
    get private_days_path(locale: :en, year: 2027), headers: { 'Cookie' => 'has_calculator_session=1' }
    assert_private_response
    assert_includes response.body, users(:Sally).first_name
  end

  test 'anonymous passport guest and registered states render the expected data on both calculator pages' do
    get visits_path(locale: :en)
    assert_calculator_data(visit_rows: 0, travel_days: nil, passport_step: true)
    get days_path(locale: :en, year: 2027)
    assert_calculator_data(visit_rows: nil, travel_days: 0, passport_step: true)

    patch calculator_preferences_path(locale: :en), params: {
      passport_code: 'IN',
      destination: 'trips'
    }
    get private_visits_path(locale: :en)
    assert_calculator_data(visit_rows: 0, travel_days: nil, passport_step: false)
    get private_days_path(locale: :en, year: 2027)
    assert_calculator_data(visit_rows: nil, travel_days: 0, passport_step: false)

    reset!
    guest = User.create!(
      guest: true,
      email: "cache-render-guest-#{SecureRandom.hex(6)}@example.com",
      password: 'password',
      first_name: 'Cache',
      last_name: 'Guest',
      initial_passport: passport_categories(:passport_AU)
    )
    guest_person = guest.people.create!(
      first_name: 'Cache',
      last_name: 'Guest',
      passport_category: passport_categories(:passport_AU),
      is_primary: true
    )
    guest_person.visits.create!(
      entry_date: Date.new(2027, 2, 3),
      exit_date: Date.new(2027, 2, 5),
      country: countries(:Germany)
    )
    import_guest_calculation(guest)
    follow_redirect!
    get private_visits_path(locale: :en)
    assert_calculator_data(visit_rows: 1, travel_days: nil, passport_step: false)
    get private_days_path(locale: :en, year: 2027)
    assert_calculator_data(visit_rows: nil, travel_days: 3, passport_step: false)

    reset!
    post user_session_path(locale: :en), params: {
      user: { email: users(:Sally).email, password: 'password' }
    }
    assert_response :redirect
    assert_includes response_cookie_headers, 'has_calculator_session=1;'
    get private_visits_path(locale: :en)
    assert_calculator_data(visit_rows: 3, travel_days: nil, passport_step: false)
    get private_days_path(locale: :en, year: 2014)
    assert_calculator_data(visit_rows: nil, travel_days: 19, passport_step: false)
  end

  test 'csrf bootstrap creates only a private session token' do
    assert_no_difference(['User.count', 'Person.count', 'Visit.count', 'Visa.count']) do
      get csrf_token_path(locale: :en), as: :json
    end

    assert_response :success
    assert_includes response.headers['Cache-Control'], 'private'
    assert_includes response.headers['Cache-Control'], 'no-store'
    assert_calculator_vary_headers
    assert response.parsed_body['token'].present?
    assert_equal 'authenticity_token', response.parsed_body['param']
    assert_includes response_cookie_headers, '_schengen_track_session='
    assert_nil session[:guest_user_id]
    assert_nil session[:calculator_passport_code]
  end

  private

  def assert_calculator_vary_headers(public: false)
    # Public HTML has no cookie variation; Rails still adds content negotiation.
    expected = public ? %w[Accept X-Requested-With] : %w[Accept Cookie X-Requested-With]
    assert_equal expected, response.headers.fetch('Vary').split(/,\s*/).sort
  end

  def json_ld_objects
    css_select('script[type="application/ld+json"]').filter_map do |script|
      JSON.parse(script.text)
    rescue JSON::ParserError
      nil
    end
  end

  def assert_private_response
    assert_response :success
    assert_includes response.headers['Cache-Control'], 'private'
    assert_includes response.headers['Cache-Control'], 'no-store'
    assert_calculator_vary_headers
    assert_select 'body[data-public-calculator-page]', count: 0
  end

  def assert_calculator_data(visit_rows:, travel_days:, passport_step:)
    assert_response :success

    if passport_step
      assert_select '#visitModal[data-passport-required]', count: 1
      assert_select '.passport-step-form', count: 1
    else
      assert_private_response
      assert_select '#visitModal[data-passport-required]', count: 0
      assert_select '.passport-step-form', count: 0
    end

    assert_select '.clickable-visit-row', count: visit_rows unless visit_rows.nil?
    assert_select '.day-cell.has-travel', count: travel_days unless travel_days.nil?
  end

  def calculator_record_queries(queries)
    queries.grep(/\b(?:FROM|JOIN)\s+"(?:users|people|visits|visas|countries|continents)"/i)
  end
end
