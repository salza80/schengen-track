require 'test_helper'
require 'minitest/mock'

class AnalyticsConsentTest < ActiveSupport::TestCase
  test 'web and API events require an enabled deployment before sending' do
    request = ActionDispatch::TestRequest.create
    request.headers['X-Analytics-Allowed'] = '1'
    sent = []
    transport = Net::HTTP.new('example.invalid')
    transport.define_singleton_method(:post) { |*args| sent << args }
    Net::HTTP.stub(:new, transport) do
      AppConfig.stub(:google_analytics_api_secret, 'dummy') do
        [nil, 'G-TEST'].each do |id|
          AppConfig.stub(:google_analytics_measurement_id, id) do
            %w[/en/visits /api/v1/calculations].each do |path|
              request.path_info = path
              Analytics::GoogleMeasurementProtocol.track('test', request: request)
            end
          end
          assert_equal(id ? 2 : 0, sent.length)
        end
      end
    end
  end

  test 'only an affirmative signal on the current web request enables measurement' do
    tracker = Analytics::GoogleMeasurementProtocol.new
    checked = 0
    request = ActionDispatch::TestRequest.create
    request.path_info = '/en/visits'
    tracker.stub(:configured?, -> { checked += 1; false }) do
      tracker.track('signup')
      tracker.track('add', request: request)
      request.headers['X-Analytics-Allowed'] = '0'
      tracker.track('add', request: request)
      assert_equal 0, checked
      request.headers['X-Analytics-Allowed'] = '1'
      tracker.track('add', request: request)
      assert_equal 1, checked
      request.delete_header('HTTP_X_ANALYTICS_ALLOWED')
      tracker.track('add', request: request)
      assert_equal 1, checked
      request.path_info = '/api/v1/calculations'
      tracker.track('calculation', request: request)
      assert_equal 2, checked
    end
  end
end
