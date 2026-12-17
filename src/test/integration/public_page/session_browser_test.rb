require 'test_helper'

# First-time visitors must stay anonymous until they save a trip. A saved guest
# should then see their existing menu without creating a second account.
class PublicPageSessionBrowserTest < JavascriptIntegrationTest
  test 'anonymous public pages do not request session headers or create accounts' do
    header_script = page.driver.browser.execute_cdp('Page.addScriptToEvaluateOnNewDocument', source: <<~JS).fetch('identifier')
      window.sessionHeaderRequests = [];
      const originalFetch = window.fetch;
      window.fetch = function(input, options) {
        const url = new URL(input instanceof Request ? input.url : input, window.location.href);
        if (url.pathname.endsWith('/session_header')) window.sessionHeaderRequests.push(url.pathname);
        return originalFetch.call(this, input, options);
      };
    JS

    assert_no_difference(['User.count', 'Person.count']) do
      ['/', '/en/about', '/fr/blog/extended-schengen-stay'].each do |path|
        visit path
        assert_selector '#public-user-menu'
        assert_no_selector '#personDropdown'
        page.evaluate_async_script('const done = arguments[0]; requestAnimationFrame(() => requestAnimationFrame(done));')
        assert_empty page.evaluate_script('window.sessionHeaderRequests')
      end
    end
  ensure
    page.driver.browser.execute_cdp('Page.removeScriptToEvaluateOnNewDocument', identifier: header_script) if header_script
  end

  test 'invalid calculation links show their alert on the public page' do
    visit '/calculations/invalid-token'
    assert_selector '#public-notices', text: I18n.t('calculation_claim.invalid', locale: :en)
    assert_includes page.text, I18n.t('calculation_claim.invalid', locale: :en)
  end

  test 'anonymous calculator navigation keeps the generic header' do
    visit '/en/about'
    assert_selector '#public-user-menu'
    assert_no_selector '#personDropdown'

    find("nav a[href='/en/visits']", match: :first).click
    assert_equal '/en/visits', page.current_path
    assert_no_selector '#personDropdown'
    assert_selector '.planner-passport-card .fa-globe'
    assert_equal I18n.t('common.select_passport', locale: :en), find('#calculator_passport_selector_search')[:placeholder]
    assert_selector 'a', text: I18n.t('common.login', locale: :en)
    assert_selector "a.btn-add[href='/en/visits?open=trip']", text: I18n.t('visits.add_travel', locale: :en)

    visit '/en/about'
    assert_selector '#public-user-menu'
    assert_no_selector '#personDropdown'
  end

  test 'first trip save replaces anonymous passport selector with person menu' do
    visit '/en/visits'
    assert_no_selector '.calculator-passport-form input[name="authenticity_token"]', visible: :all
    pick_passport 'India', from: 'calculator_passport_selector'
    assert_current_path private_visits_path(locale: :en), ignore_query: true
    assert_field 'calculator_passport_selector_search', with: 'India'

    find('[data-action="add-visit"]', match: :first).click
    assert_selector '#visitModal.show', text: I18n.t('visits.add_record', locale: :en)
    assert_no_selector '#visitModal .passport-step-form'
    fill_in 'visit_entry_date', with: Date.iso8601('2027-01-10')
    fill_in 'visit_exit_date', with: Date.iso8601('2027-01-15')
    choose_visit_country('Germany')
    find('#saveVisitButton').click

    assert_selector '#personDropdown', text: 'Guest User', wait: 10
    assert_equal 'Guest User', find('#personDropdown .person-name').text
    assert_no_selector '#calculator_passport_selector_search'

    assert_no_difference(['User.count', 'Person.count']) do
      visit '/fr/blog/extended-schengen-stay'
      assert_selector '#public-user-menu #personDropdown', text: 'Guest User'
    end
  end
end
