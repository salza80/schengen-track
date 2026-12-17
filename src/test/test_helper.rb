ENV['RAILS_ENV'] ||= 'test'
# OAuth redirect tests must not depend on a developer's local secrets.yml.
# Configure dummy credentials before Devise initializes the provider.
ENV['FACEBOOK_ID'] = 'test-facebook-client-id' if ENV['FACEBOOK_ID'].to_s.empty?
ENV['FACEBOOK_SECRET'] = 'test-facebook-client-secret' if ENV['FACEBOOK_SECRET'].to_s.empty?
require File.expand_path('../../config/environment', __FILE__)
require 'rails/test_help'
require 'capybara/rails'
require_relative 'support/chrome_session_reset'
require 'capybara/minitest'
require 'active_support/testing/time_helpers'

# Configure Capybara for JavaScript testing
Capybara.default_driver = :rack_test
Capybara.javascript_driver = :selenium_headless
Capybara.server = :puma, { silent: true }

# Bind to 127.0.0.1 for both local and CI
Capybara.server_host = '127.0.0.1'
if ENV['CI']
  Capybara.server_port = 3000 + ENV['TEST_ENV_NUMBER'].to_i
end

# Configure Selenium to use headless Chrome
Capybara.register_driver :selenium_headless do |app|
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument('--headless=new')  # Use new headless mode
  options.add_argument('--no-sandbox')
  options.add_argument('--disable-dev-shm-usage')
  options.add_argument('--disable-gpu')
  options.add_argument('--disable-site-isolation-trials')
  options.add_argument('--disable-web-security')
  options.add_argument('--window-size=1400,1000')
  # Headless Linux runners may have no mouse hardware. Start with desktop
  # capabilities; CDP touch emulation still overrides these for mobile tests.
  options.add_argument(
    '--blink-settings=primaryPointerType=4,availablePointerTypes=4,' \
    'primaryHoverType=2,availableHoverTypes=2'
  )
  options.binary = ENV['CHROME_BIN'] if ENV['CHROME_BIN'].present?
  
  # In CI, use container IP address
  if ENV['CI']
    options.add_argument('--disable-setuid-sandbox')
    options.add_argument('--remote-debugging-port=9222')
  end
  
  service_options = {}
  service_options[:path] = ENV['CHROMEDRIVER_PATH'] if ENV['CHROMEDRIVER_PATH'].present?
  service = Selenium::WebDriver::Service.chrome(**service_options)
  
  Capybara::Selenium::Driver.new(app, browser: :chrome, service: service, options: options)
end

class ActiveSupport::TestCase
  include ActiveSupport::Testing::TimeHelpers
  fixtures :all

  # Add more helper methods to be used by all tests here...

  def capture_analytics_events
    events = []
    analytics = Analytics::GoogleMeasurementProtocol
    original_track = analytics.method(:track)
    analytics.define_singleton_method(:track) do |event_name, **options|
      events << [event_name, options]
    end

    yield events
  ensure
    analytics&.define_singleton_method(:track, original_track) if original_track
  end

  # Capture every uncached SQL notification emitted by the block. Public-page
  # tests intentionally include schema queries because those also wake Neon.
  def capture_database_queries(&block)
    queries = []
    subscriber = lambda do |_name, _started, _finished, _unique_id, payload|
      queries << payload[:sql] unless payload[:cached]
    end

    ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record', &block)
    queries
  end

  def login
    @request.env["devise.mapping"] = Devise.mappings[:user]
    sign_in  users(:Sally)
  end

  def loginVR
    @request.env["devise.mapping"] = Devise.mappings[:user]
    sign_in  users(:VisaRequiredUser)
  end
end

class ActionDispatch::IntegrationTest
  # Exercise the explicit one-use import flow when another feature needs a
  # guest calculator. Callers must use the returned private copy's records.
  def import_guest_calculation(guest)
    token = guest.signed_id(purpose: :agent_calculation)
    get calculation_link_path(token)
    assert_response :success
    post claim_calculation_path, params: {
      token: token,
      authenticity_token: Nokogiri::HTML(response.body).at_css('input[name="authenticity_token"]')&.[]('value')
    }
    assert_response :see_other
    User.find(session[:guest_user_id])
  end

  # Rack 3 exposes Set-Cookie as separate values; inspect all cookie lines.
  def response_cookie_headers
    Array(response.headers['Set-Cookie']).join("\n")
  end

  # Make the Capybara DSL available in all integration tests
  include Capybara::DSL
  include ActionDispatch::TestProcess

  setup do
    # Ensure server is running for each test
    if Capybara.current_driver == Capybara.javascript_driver
      Capybara.current_session.driver.browser
    end
  end

  teardown do
    Capybara.reset_sessions!
    Capybara.use_default_driver
  end

  def user_login
    visit new_user_session_path(locale: :en)
    assert_current_path new_user_session_path(locale: :en), ignore_query: true
    fill_in 'Email', with: 'smclean17@gmail.com'
    fill_in 'Password', with: 'password'
    click_button 'Log in'
    assert_current_path private_visits_path(locale: :en), ignore_query: true, wait: 10
    assert_text 'Sally Mclean', wait: 10
  end

  def pick_passport(name, from: 'user_passport_code')
    fill_in "#{from}_search", with: name
    find("##{from}_results [role=option]", exact_text: name).click
  end

  def choose_visit_country(name)
    fill_in 'visit_country_search', with: name
    find('#visit_country_results [role="option"]', text: name, exact_text: true).click
  end

  def visa_user_login
    visit new_user_session_path(locale: :en)
    assert_current_path new_user_session_path(locale: :en), ignore_query: true
    fill_in 'Email', with: 'smclean17@testvr.com'
    fill_in 'Password', with: 'password'
    click_button 'Log in'
    assert_current_path private_visits_path(locale: :en), ignore_query: true, wait: 10
    assert_selector '[data-planner-switch=visas]', wait: 10
  end
end

# Base class for JavaScript-enabled integration tests
class JavascriptIntegrationTest < ActionDispatch::IntegrationTest
  # Capybara also defines assert_select for <select> controls. Keep these
  # wrappers off Rails request tests, whose assert_select checks response HTML.
  include Capybara::Minitest::Assertions

  def setup
    Capybara.current_driver = Capybara.javascript_driver
    # Explicitly set app_host to match the server host
    Capybara.app_host = "http://#{Capybara.server_host}:#{Capybara.server_port}" if Capybara.server_port
    super
  end
  
  def teardown
    Capybara.app_host = nil
    super
  end
end
