require 'test_helper'
require_relative 'planner_browser_helpers'

# Validated visitors should skip the empty public planner and keep their chosen dates.
class PublicPageNavigationBrowserTest < JavascriptIntegrationTest
  include PlannerBrowserHelpers

  test 'saved trip rows open the private calendar directly' do
    user_login
    find('tr[data-clickable-row="true"]', match: :first).click
    assert_current_path private_days_path(locale: :en), ignore_query: true, wait: 10
    assert_equal '/en/my/days', URI(page.current_url).path
  end

  test 'validated header continuation opens saved data with its calendar presentation' do
    user_login
    visit days_path(locale: :fr, year: 2014, month: 2)
    assert_current_path private_days_path(locale: :fr), ignore_query: true, wait: 10
    assert_equal({ 'year' => '2014', 'month' => '2' }, URI.decode_www_form(URI(page.current_url).query).to_h)
    assert_selector '#personDropdown', text: 'Sally Mclean'
    assert_no_selector 'body[data-public-calculator-page="true"]'
    assert_equal '/fr/my/days', URI(page.current_url).path
  end

  %w[guest signed_in].each do |account|
    test "Guide links go directly to the validated #{account} planner" do
      account == 'guest' ? resume_guest : user_login
      with_delayed_header do
        visit '/en/about'
        assert_selector 'nav .nav-tabs a[href="/en/visits"]'
        page.execute_script('window.releaseHeader()')
        assert_selector 'a.btn-calendar-start[href="/en/my/days"]'
        assert_equal 1, page.evaluate_script('window.headerRequests')
        find('nav .nav-tabs a[href="/en/my/visits"]').click
        assert_current_path '/en/my/visits'
        assert_equal 0, page.evaluate_script('window.headerRequests')
        assert_selector '.trips-table', text: 'Germany' if account == 'guest'
      end
    end
  end

  test 'returning homepage links preserve Add Travel and use direct calendar navigation' do
    user_login
    visit '/en'
    assert_selector '.landing-btn-primary[href="/en/my/visits"]'
    assert_selector 'main a[href="/en/my/visits?open=trip"]'
    assert_selector 'main a[href="/en/my/days"]'
    assert_no_selector 'main a[href^="/en/visits"], main a[href^="/en/days"]'
  end

  test 'native login and navigation between saved Trips and Calendar work without JavaScript' do
    original_forgery_protection = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    page.driver.browser.execute_cdp('Emulation.setScriptExecutionDisabled', value: true)
    user_login
    assert_selector 'a[href="/en/my/days"]'
    find('a[href="/en/my/days"]', match: :first).click
    assert_current_path private_days_path(locale: :en), wait: 10
    assert_selector '#personDropdown', text: 'Sally Mclean'

    find('nav .nav-tabs a[href="/en/my/visits"]').click
    assert_current_path private_visits_path(locale: :en), wait: 10
    assert_selector '#personDropdown', text: 'Sally Mclean'

    visit visits_path(locale: :en)
    assert_selector 'body[data-public-calculator-page="true"]'
    find('nav a.header-auth-button', exact_text: 'Log in').click
    assert_current_path private_visits_path(locale: :en), wait: 10
    assert_selector '#personDropdown', text: 'Sally Mclean'
  ensure
    page.driver.browser.execute_cdp('Emulation.setScriptExecutionDisabled', value: false)
    ActionController::Base.allow_forgery_protection = original_forgery_protection
  end
end
