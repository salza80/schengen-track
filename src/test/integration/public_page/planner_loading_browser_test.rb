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

  test 'finishing the opening animation keeps a chosen passport closed and Continue in place' do
    visit '/en/visits'
    # Hold the Bootstrap focus handoff until after selection, then finish it explicitly.
    page.execute_script(<<~JS)
      const dialog = document.querySelector('#visitModal .modal-dialog');
      dialog.style.transitionDuration = '10s';
      dialog.style.transform = 'none';
      jQuery('#visitModal').one('shown.bs.modal', () => document.body.dataset.dialogReady = 'true');
    JS
    find('.empty-state [data-action="add-visit"]').click
    pick_passport 'India', from: 'calculator_passport_step'
    assert_no_selector 'body[data-dialog-ready]'
    assert_equal 'IN', find('#calculator_passport_step', visible: :all).value
    page.execute_script(<<~JS)
      const dialog = document.querySelector('#visitModal .modal-dialog');
      dialog.style.transitionDuration = '';
      dialog.dispatchEvent(new Event('transitionend', { bubbles: true }));
    JS
    assert_selector 'body[data-dialog-ready]'
    assert_selector '#calculator_passport_step_search:focus[aria-expanded="false"]'
    assert_no_selector '#calculator_passport_step_results'
    click_button I18n.t('common.continue', locale: :en)
    assert_current_path private_visits_path(locale: :en), ignore_query: true
    assert_selector '#visitModal.show form[data-visit-form]'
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
