require 'test_helper'

class PrivateCalculatorBrowserTest < JavascriptIntegrationTest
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

  def resume_guest
    guest = User.create!(guest: true, email: 'returning-guest@example.test', password: 'password123',
                         first_name: 'Returning', last_name: 'Guest', nationality: countries(:USA))
    guest.people.first.visits.create!(country: countries(:Germany),
                                     entry_date: Date.new(2027, 4, 12), exit_date: Date.new(2027, 4, 16))
    visit calculation_link_path(guest.signed_id(purpose: :agent_calculation))
    click_button I18n.t('calculation_claim.confirm', locale: :en)
    assert_current_path private_days_path(locale: :en), ignore_query: true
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

  test 'returning homepage links preserve Add Travel and use direct calendar navigation' do
    user_login
    visit '/en'
    assert_selector '.landing-btn-primary[href="/en/my/visits"]'
    assert_selector 'main a[href="/en/my/visits?open=trip"]'
    assert_selector 'main a[href="/en/my/days"]'
    assert_no_selector 'main a[href^="/en/visits"], main a[href^="/en/days"]'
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
      page.evaluate_async_script(<<~JS)
        const done = arguments[0];
        window.releaseHeader();
        window.headerResponse.then(() => requestAnimationFrame(() => requestAnimationFrame(done)));
      JS
      assert_selector '#calculator_passport_selector_search'
      assert_current_path '/en/visits'
    end
  end

  def with_delayed_header
    script = page.driver.browser.execute_cdp('Page.addScriptToEvaluateOnNewDocument', source: <<~JS).fetch('identifier')
      window.headerRequests = 0;
      const fetchHeader = window.fetch;
      window.fetch = function(url, options) {
        if (!String(url).includes('/session_header')) return fetchHeader(url, options);
        window.headerRequests++;
        window.headerResponse = fetchHeader(url, options);
        return new Promise(resolve => { window.releaseHeader = () => resolve(window.headerResponse); });
      };
    JS
    yield
  ensure
    page.driver.browser.execute_cdp('Page.removeScriptToEvaluateOnNewDocument', identifier: script) if script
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
