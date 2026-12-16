require 'test_helper'

class CalculatorPreferencesControllerTest < ActionController::TestCase
  include Devise::Test::ControllerHelpers

  test 'changing an anonymous passport clears both obsolete session preferences' do
    session[:calculator_nationality_code] = 'US'
    session[:calculator_nationality_id] = countries(:USA).id
    patch :update, params: { locale: 'en', passport_code: 'GB-BOTC' }, format: :json
    assert_response :success
    assert_equal 'GB-BOTC', session[:calculator_passport_code]
    assert_nil session[:calculator_nationality_code]
    assert_nil session[:calculator_nationality_id]
  end
end
