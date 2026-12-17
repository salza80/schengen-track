require 'test_helper'
require_relative 'planner_browser_helpers'

# Never flash the passport prompt while checking a returning session. Failure
# must release the form without a late response discarding the visitor's edits.
class PublicPagePlannerLoadingBrowserTest < JavascriptIntegrationTest
  include PlannerBrowserHelpers

  %w[guest signed_in].each do |account|
    test "direct #{account} planner visits hide the empty planner until validation" do
      account == 'guest' ? resume_guest : user_login
      with_delayed_header do
        %w[visits days].each do |route|
          visit "/fr/#{route}?year=2027&month=4#today"
          assert_selector '#planner-loading', text: I18n.t('days.loading', locale: :fr)
          assert_no_selector '#main-content, .planner-passport-card'
          assert_equal 1, page.evaluate_script('window.headerRequests')
          page.execute_script('window.releaseHeader()')
          assert_current_path "/fr/my/#{route}?year=2027&month=4", wait: 10
          assert_equal 'today', URI(page.current_url).fragment
          assert_selector '#main-content'
          assert_no_selector '#planner-loading'
        end
      end
    end
  end

  test 'expired sessions reveal the public form and keep public navigation' do
    visit '/en/about'
    page.execute_script("document.cookie = 'has_calculator_session=1; path=/'")
    visit '/en/visits'
    assert_selector '#calculator_passport_selector_search'
    assert_no_selector '#planner-loading'
    assert_selector 'nav .nav-tabs a[href="/en/visits"]'
  end

  test 'a stalled session check cannot hide the form indefinitely or redirect after timeout' do
    user_login
    with_delayed_header do
      visit '/en/visits'
      assert_selector '#planner-loading'
      assert_selector '#calculator_passport_selector_search', wait: 12
      fill_in 'calculator_passport_selector_search', with: 'Germany'
      page.evaluate_async_script(<<~JS)
        const done = arguments[0];
        window.releaseHeader();
        window.headerResponse.then(() => requestAnimationFrame(() => requestAnimationFrame(done)));
      JS
      assert_field 'calculator_passport_selector_search', with: 'Germany'
      assert_current_path '/en/visits'
    end
  end
end
