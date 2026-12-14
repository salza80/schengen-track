require 'test_helper'
require 'minitest/mock'

class AnalyticsConsentTest < ActiveSupport::TestCase
  test 'web analytics require an explicit choice even before configuration is read' do
    tracker = Analytics::GoogleMeasurementProtocol.new
    checked = 0
    tracker.stub(:configured?, -> { checked += 1; false }) do
      tracker.track('signup')
      [nil, 'ads', 'none', 'unexpected', 'analytics', 'both'].each do |choice|
        request = Struct.new(:cookies, :path).new({ 'planner_services' => choice }, '/en/visits')
        tracker.track('add', request: request)
      end
    end
    assert_equal 2, checked
  end
end
