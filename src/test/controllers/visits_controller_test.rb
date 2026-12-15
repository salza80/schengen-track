require 'test_helper'

class VisitsControllerTest < ActionController::TestCase
  include Devise::Test::ControllerHelpers
  
  setup do
    @request.cookies['has_calculator_session'] = '1'
    login
    @visit = visits(:one)
  end

  test 'should get index' do
    get :index
    assert_response :success
    assert_not_nil assigns(:visits)
  end

  test 'new trip defaults ignore retained visits outside the calculator window' do
    person = people(:sally_person)
    last_supported_visit = person.visits.last
    future_visit = person.visits.new(country: countries(:Germany), entry_date: Date.today + 21.years,
                                     exit_date: Date.today + 21.years + 5.days)
    future_visit.save!(validate: false)

    get :new, params: { locale: :en }, format: :json

    assert_response :success
    assert_equal last_supported_visit.exit_date.next_day, assigns(:visit).entry_date
    assert Visit.exists?(future_visit.id)
  end

  test 'should create visit' do
    capture_analytics_events do |events|
      assert_difference('Visit.count') do
        @newVisit = post :create, params: { visit: { entry_date: (@visit.entry_date - 1.year), country_id: @visit.country_id, exit_date: (@visit.exit_date - 1.year) }}
      end

      assert_equal 1, events.length
      event_name, options = events.fetch(0)
      assert_equal 'user_add_visit', event_name
      assert_equal 'add_visit', options.dig(:params, :action)
    end
    assert_redirected_to private_visits_path
  end

  test 'JSON create acknowledges a persisted visit' do
    assert_difference('Visit.count') do
      post :create, params: { visit: { entry_date: @visit.entry_date - 1.year,
                                       exit_date: @visit.exit_date - 1.year, country_id: @visit.country_id } }, format: :json
    end

    assert_response :created
    assert_equal({ 'saved' => true }, response.parsed_body)
    assert_equal visit_url(assigns(:visit)), response.location
  end

  test 'unsupported formats cannot update or delete a visit' do
    original_exit = @visit.exit_date
    patch :update, params: { id: @visit, visit: { exit_date: original_exit - 1.day } }, format: :xml
    assert_response :not_acceptable
    assert_equal original_exit, @visit.reload.exit_date

    assert_no_difference('Visit.count') do
      delete :destroy, params: { id: @visit }, format: :xml
    end
    assert_response :not_acceptable
  end

  test 'should track CSV export' do
    capture_analytics_events do |events|
      get :index, format: :csv

      assert_response :success
      assert_equal 1, events.length
      event_name, options = events.fetch(0)
      assert_equal 'user_csv_export', event_name
      assert_equal 'csv_export', options.dig(:params, :action)
    end
  end

  test 'should not track an invalid visit' do
    capture_analytics_events do |events|
      assert_no_difference('Visit.count') do
        post :create, params: { visit: { entry_date: '', exit_date: '', country_id: '' } }, format: :json
      end

      assert_response :unprocessable_entity
      assert_empty events
    end
  end

  test 'should show visit' do
    get :show, params: { id: @visit }
    assert_response :success
  end

  test 'should update visit' do
    patch :update, params: { id: @visit, visit: { entry_date: @visit.entry_date, country_id: @visit.country_id, exit_date: @visit.exit_date }}
    assert_redirected_to private_visits_path
  end

  test 'should destroy visit' do
    assert_difference('Visit.count', -1) do
      delete :destroy, params: { id: @visit }
    end

    assert_redirected_to private_visits_path
  end

  test 'blank country code rejects the update and preserves the saved trip' do
    original_attributes = @visit.attributes
    patch :update, params: { id: @visit, visit: { country_code: '', exit_date: @visit.exit_date - 1.day } }, format: :json

    assert_response :unprocessable_entity
    assert assigns(:visit).errors.of_kind?(:country, :blank)
    assert response.parsed_body.key?('country')
    assert_equal original_attributes, @visit.reload.attributes
  end

  test 'omitted country code preserves the country during a partial update' do
    country_id = @visit.country_id
    patch :update, params: { id: @visit, visit: { exit_date: @visit.exit_date - 1.day } }

    assert_redirected_to private_visits_path
    assert_equal country_id, @visit.reload.country_id
  end

  test 'country code updates resolve the selected country' do
    patch :update, params: { id: @visit, visit: { country_code: 'AU' } }

    assert_redirected_to private_visits_path
    assert_equal countries(:Australia), @visit.reload.country
  end

  # Test safe_redirect_path? security validation
  test 'safe_redirect_path? allows valid calendar paths with query params' do
    controller = VisitsController.new
    assert controller.send(:safe_redirect_path?, '/days?year=2025&month=1&day=15')
    assert controller.send(:safe_redirect_path?, '/en/days/2025/12')
    assert controller.send(:safe_redirect_path?, '/ar/days')
  end

  test 'safe_redirect_path? allows valid visits paths' do
    controller = VisitsController.new
    assert controller.send(:safe_redirect_path?, '/visits')
    assert controller.send(:safe_redirect_path?, '/de/visits/123/edit')
    assert controller.send(:safe_redirect_path?, '/visits?page=2')
  end

  test 'safe_redirect_path? rejects external URLs with http scheme' do
    controller = VisitsController.new
    refute controller.send(:safe_redirect_path?, 'http://evil.com/days')
    refute controller.send(:safe_redirect_path?, 'https://evil.com/days')
  end

  test 'safe_redirect_path? rejects protocol-relative URLs' do
    controller = VisitsController.new
    refute controller.send(:safe_redirect_path?, '//evil.com/days')
    refute controller.send(:safe_redirect_path?, '//evil.com')
  end

  test 'safe_redirect_path? rejects javascript scheme' do
    controller = VisitsController.new
    refute controller.send(:safe_redirect_path?, 'javascript:alert(1)')
    refute controller.send(:safe_redirect_path?, 'javascript:alert(document.cookie)')
  end

  test 'safe_redirect_path? rejects data URLs' do
    controller = VisitsController.new
    refute controller.send(:safe_redirect_path?, 'data:text/html,<script>alert(1)</script>')
  end

  test 'safe_redirect_path? rejects blank or nil paths' do
    controller = VisitsController.new
    refute controller.send(:safe_redirect_path?, nil)
    refute controller.send(:safe_redirect_path?, '')
    refute controller.send(:safe_redirect_path?, '   ')
  end

  test 'safe_redirect_path? rejects paths not starting with slash' do
    controller = VisitsController.new
    refute controller.send(:safe_redirect_path?, 'days/2025/12')
    refute controller.send(:safe_redirect_path?, 'visits')
  end

  test 'safe_redirect_path? rejects non-whitelisted paths' do
    controller = VisitsController.new
    refute controller.send(:safe_redirect_path?, '/admin')
    refute controller.send(:safe_redirect_path?, '/api/secret')
    refute controller.send(:safe_redirect_path?, '/en/admin')
    refute controller.send(:safe_redirect_path?, '/blog/posts')
  end

  test 'safe_redirect_path? handles invalid URI gracefully' do
    controller = VisitsController.new
    refute controller.send(:safe_redirect_path?, 'ht!tp://invalid')
  end

  # Test destroy redirect with referer header
  test 'destroy redirects to calendar when referer is calendar page' do
    @request.headers['HTTP_REFERER'] = 'http://test.host/en/days?year=2025&month=1'
    delete :destroy, params: { id: @visit }
    assert_redirected_to '/en/days?year=2025&month=1'
  end

  test 'destroy ignores malicious referer' do
    @request.headers['HTTP_REFERER'] = 'http://evil.com/days'
    delete :destroy, params: { id: @visit }
    # Should fall back to default redirect
    assert_redirected_to private_visits_path
  end

  test 'destroy ignores referer to non-whitelisted path' do
    @request.headers['HTTP_REFERER'] = 'http://test.host/admin'
    delete :destroy, params: { id: @visit }
    # Should fall back to default redirect
    assert_redirected_to private_visits_path
  end

  test 'destroy respects referer header for calendar redirect' do
    @request.env['HTTP_REFERER'] = days_path(locale: :en, year: 2025, month: 12)
    delete :destroy, params: { id: @visit }
    # Should redirect to calendar with year/month from deleted visit
    assert_response :redirect
    assert_match /\/days/, @response.location
  end
end
