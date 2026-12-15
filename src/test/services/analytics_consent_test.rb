require 'test_helper'
require 'minitest/mock'

class AnalyticsConsentTest < ActiveSupport::TestCase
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
