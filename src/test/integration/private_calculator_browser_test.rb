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

  test 'the public Trips tab resumes a returning guest calculation' do
    guest = User.create!(guest: true, email: 'returning-guest@example.test', password: 'password123',
                         first_name: 'Returning', last_name: 'Guest', nationality: countries(:USA))
    guest.people.first.visits.create!(country: countries(:Germany),
                                     entry_date: Date.new(2027, 4, 12), exit_date: Date.new(2027, 4, 16))
    visit calculation_link_path(guest.signed_id(purpose: :agent_calculation))
    click_button I18n.t('calculation_claim.confirm', locale: :en)
    assert_current_path private_days_path(locale: :en), ignore_query: true

    visit about_path(locale: :en)
    within('nav .nav-tabs') do
      find_link('Planner', href: visits_path(locale: :en), exact: true).click
    end

    assert_current_path private_visits_path(locale: :en)
    assert_selector '#personDropdown', text: 'Returning Guest'
    assert_selector '.trips-table', text: 'Germany'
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
