require 'test_helper'

class CalculatorPreferencesControllerTest < ActionController::TestCase
  include Devise::Test::ControllerHelpers

  test 'changing an anonymous passport stores the new passport code' do
    session[:calculator_passport_code] = 'US'
    patch :update, params: { locale: 'en', passport_code: 'GB-BOTC' }, format: :json
    assert_response :success
    assert_equal 'GB-BOTC', session[:calculator_passport_code]
  end
end
