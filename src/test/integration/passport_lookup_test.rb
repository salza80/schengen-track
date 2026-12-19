require 'test_helper'

class PassportLookupTest < ActionDispatch::IntegrationTest
  test 'the public fragment shares the localized Guide answer without SQL or cookies' do
    I18n.available_locales.each do |locale|
      assert_empty capture_database_queries { get "/#{locale}/about/answers/NZ" }
      assert_response :success
      assert_nil response.headers['Set-Cookie']
      assert_equal 'noindex', response.headers['X-Robots-Tag']
      assert_includes response.headers['Cache-Control'], 'public'
      assert_select ".passport-result-card[data-passport=NZ][data-locale='#{locale}']"
      assert_select '[data-guidance-category=bilateral] a', minimum: 1
      refute_includes response.body, '<html'
      answer = css_select('.passport-result-card').text.squish
      get passport_guide_path(locale: locale, passport: PassportCatalog.find_by_code('NZ').guide_slug)
      assert_equal answer, css_select('.passport-result-card').text.squish
    end
  end

  test 'only canonical passport codes return answers and temporary guidance expires' do
    %w[GU XX nz Ukrainian].each do |code|
      get "/about/answers/#{code}"
      assert_response :not_found
    end
    travel_to Time.zone.local(2027, 2, 28, 23, 45) do
      get '/about/answers/GE'
      assert_includes response.headers['Cache-Control'], 's-maxage=900'
      assert_select '.passport-conditions li', count: 2
    end
    travel_to Time.zone.local(2027, 3, 1) do
      get '/about/answers/GE'
      assert_select '.passport-conditions li', count: 1
    end
  end

  test 'default locale fallback submits to the Guide without JavaScript' do
    get '/'
    assert_select '#nationality form[action="/passport-lookup"][method=get]' do
      assert_select 'select[name=code] option[value=GB-BOTC][data-guide="/about/GB-BOTC"]'
      assert_select 'option[value=GU]', count: 0
    end
    get '/passport-lookup', params: { code: 'UA' }
    assert_redirected_to '/about/Ukrainian'
  end
end

class PassportLookupBrowserTest < JavascriptIntegrationTest
  test 'homepage selection is explicit, inline and separate from planner preferences' do
    visit '/en'
    url = page.current_url
    history = page.evaluate_script('history.length')
    fill_in 'user_passport_code_search', with: 'New Zealand'
    assert_no_selector '.passport-result-card, [data-full-guide]'
    input = find('#user_passport_code_search')
    input.send_keys(:down)
    assert_no_selector '#user_passport_code_results [data-schengen]'
    input.send_keys(:enter)
    assert_selector '.passport-result-card[data-passport=NZ] [data-guidance-category=bilateral] a'
    assert_selector '.passport-result-card a[target="_blank"][rel="noopener noreferrer"]', text: /SafeTravel/
    assert_no_selector '.passport-result-card a[href^="https://"]:not([target="_blank"])'
    assert_equal url, page.current_url
    assert_equal history, page.evaluate_script('history.length')
    assert_selector "[data-full-guide][href='/en/about/#{PassportCatalog.find_by_code('NZ').guide_slug}']"
    find('#nationality .picker-clear').click
    assert_no_selector '.passport-result-card, [data-full-guide]'
    fill_in 'user_passport_code_search', with: 'Guam'
    assert_button 'Guam Passport help'
    assert_no_selector '#user_passport_code_results [role=option]'
    pick_passport 'China'
    assert_selector '.passport-result-card[data-passport=CN]'
    visit '/en/visits'
    assert_field 'calculator_passport_selector_search', with: ''
  end

  test 'territory help is compact and keyboard reachable without becoming a passport' do
    visit '/en/visits'
    input = find('#calculator_passport_selector_search')
    input.set('Bermuda')
    assert_button 'Bermuda Passport help'
    assert_no_text 'Bermuda alone does not identify a passport'
    assert_no_selector '#calculator_passport_selector_results [role=option]'
    input.send_keys(:enter)
    assert_equal '', find('#calculator_passport_selector', visible: :all).value
    assert_current_path '/en/visits'
    input.send_keys(:tab, :tab)
    help = find_button('Bermuda Passport help')
    assert_equal help['aria-controls'], page.evaluate_script("document.activeElement.getAttribute('aria-controls')")
    help.send_keys(:enter)
    assert_selector '[data-passport-help] button[aria-expanded=true]'
    assert_text 'Bermuda alone does not identify a passport'
    assert_selector '[data-passport-help] a[href="/en/about/Bermudian"]'
    help.send_keys(:tab)
    assert_selector '[data-passport-help] a:focus'
    assert_equal '', find('#calculator_passport_selector', visible: :all).value
    find('[data-passport-help] a').send_keys(:escape)
    assert_no_selector '[data-passport-help] button'
    assert_equal 'calculator_passport_selector_search', page.evaluate_script('document.activeElement.id')

    { 'Aland' => /Åland/, 'Curacao' => /Curaçao/, 'Virgin' => /Virgin Islands/ }.each do |query, label|
      fill_in 'calculator_passport_selector_search', with: query
      assert_selector '[data-passport-help] button', text: label, count: (query == 'Virgin' ? 2 : 1)
      assert_no_selector '#calculator_passport_selector_results [role=option]', text: 'New Zealand'
    end
    input.set('island')
    assert_selector '#calculator_passport_selector_results [role=option]', exact_text: 'Marshall Islands'
    assert_selector '#calculator_passport_selector_results [role=option]', exact_text: 'Solomon Islands'
    assert_no_selector '[data-passport-help] button'
    input.set('New Zealand')
    assert_selector '#calculator_passport_selector_results [role=option]', exact_text: 'New Zealand'
    assert_no_selector '[data-passport-help] button'
  end

  test 'the Guide shares territory help and does not link to itself' do
    visit '/en/about/Bermudian'
    fill_in 'user_passport_code_search', with: 'Bermuda'
    click_button 'Bermuda Passport help'
    assert_selector '.picker-place-details', text: 'Bermuda alone does not identify a passport'
    assert_no_selector '.picker-place-details a'

    visit '/'
    fill_in 'user_passport_code_search', with: 'Bermuda'
    click_button 'Bermuda Passport help'
    assert_selector '[data-passport-help] a[href="/about/Bermudian"]'
  end

  test 'leaving passport help restores the committed quick selection' do
    user_login
    find('#personDropdown').click
    input = find('#header_passport_code_search')
    assert_equal 'Australia', input.value
    input.set('Bermuda')
    click_button 'Bermuda Passport help'
    assert_selector '.picker-place-details', text: 'Bermuda alone does not identify a passport'
    find_button('Bermuda Passport help').send_keys(:escape)
    assert_no_selector '.picker-place-details'
    find('#personDropdown').click unless page.has_css?('#header_passport_code_search')
    assert_field 'header_passport_code_search', with: 'Australia'
    input = find('#header_passport_code_search')
    input.set('Bermuda')
    click_button 'Bermuda Passport help'
    assert_selector '.picker-place-details', text: 'Bermuda alone does not identify a passport'
    find('main h1', match: :first).click
    find('#personDropdown').click
    assert_field 'header_passport_code_search', with: 'Australia'
    assert_equal 'AU', people(:sally_person).reload.passport.code
  end

  test 'clearing a visible freedom-of-movement answer clears its label and Guide link' do
    visit '/en'
    pick_passport 'Ireland'
    assert_selector '.passport-result-card[data-passport=IE]', text: 'Freedom of movement'
    find('#nationality .picker-clear').click
    assert_no_selector '.passport-result-card, [data-full-guide]'
    assert_equal '', find('#user_passport_code', visible: :all).value
  end

  test 'Arabic search on a narrow screen waits for commitment and respects IME composition' do
    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: 360, height: 800, deviceScaleFactor: 1, mobile: true)
    visit '/ar'
    name = I18n.with_locale(:ar) { PassportCatalog.find_by_code('UA').name }
    fill_in 'user_passport_code_search', with: name
    input = find('#user_passport_code_search')
    page.execute_script(<<~JS, input)
      arguments[0].dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', isComposing: true, bubbles: true }));
    JS
    assert_no_selector '.passport-result-card, [data-full-guide]'
    assert_equal 'rtl', input.style('direction')['direction']
    input.send_keys(:enter)
    assert_selector '.passport-result-card[data-passport=UA][data-locale=ar] .passport-conditions'
    assert_selector '[data-full-guide][href="/ar/about/Ukrainian"]'
    assert page.evaluate_script("document.querySelector('#nationality').scrollWidth <= innerWidth")
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  test 'a hydrated header saves only its own choice while the public lookup stays read-only' do
    user_login
    visit '/en'
    pick_passport 'China'
    assert_selector '.passport-result-card[data-passport=CN]'
    assert_equal 'AU', people(:sally_person).reload.passport.code
    find('#personDropdown').click
    assert_field 'header_passport_code_search', with: 'Australia'
    pick_passport 'India', from: 'header_passport_code'
    # The save reloads the same URL. Wait for the new document before reading the menu.
    assert_selector '#public-notices #success', text: 'Passport: India'
    assert_selector '#personDropdown .person-passport', text: 'India'
    assert_equal 'IN', people(:sally_person).reload.passport.code
  end

  test 'clearing a passport keeps the traveller menu open until a replacement is chosen' do
    user_login
    person = people(:sally_person)
    # Exercise both the planner header and the menu inserted on cached pages.
    [['Australia', 'Germany', 'DE'], ['Germany', 'India', 'IN']].each_with_index do |(saved, replacement, code), index|
      visit '/en/about' if index == 1
      find('#personDropdown').click
      assert_field 'header_passport_code_search', with: saved
      find('.account-passport-quick [data-picker-clear]').click
      assert_selector '#personDropdown[aria-expanded=true]'
      assert_field 'header_passport_code_search', with: ''
      assert_selector '#header_passport_code_results [role=option]', minimum: 1
      assert_equal saved, person.reload.passport.name
      find('#header_passport_code_search').send_keys(replacement)
      find('#header_passport_code_results [role=option]', exact_text: replacement).click
      assert_selector '#success', text: "Passport: #{replacement}"
      assert_selector '#personDropdown .person-passport', text: replacement
      assert_equal code, person.reload.passport.code
    end
  end

  test 'dragging to select the passport can finish beyond the input without closing the menu' do
    user_login
    find('#personDropdown').click
    input = find('#header_passport_code_search')
    assert_equal 'Australia', input.value
    browser = page.driver.browser
    # Drag from after the text to the left, overshooting the input and the menu.
    browser.action.move_to(input.native).click_and_hold.move_by(-input.native.size.width / 2 - 60, 0).release.perform
    assert_selector '#personDropdown[aria-expanded=true]'
    assert_equal 'Australia', page.evaluate_script('document.activeElement.value.slice(document.activeElement.selectionStart, document.activeElement.selectionEnd)')
    browser.action.send_keys(:backspace).perform
    assert_field 'header_passport_code_search', with: ''
    assert_selector '#header_passport_code_results [role=option]', minimum: 1
    assert_equal 'AU', people(:sally_person).reload.passport.code
  end

  test 'abandoning a quick passport search restores the saved selection without submitting' do
    user_login
    find('#personDropdown').click
    input = find('#header_passport_code_search')
    assert_equal 'Australia', input.value
    page.execute_script(<<~JS, input)
      window.submits = 0;
      arguments[0].form.addEventListener('submit', event => {
        event.preventDefault();
        window.submits++;
      });
    JS
    find('.account-passport-quick [data-picker-clear]').click
    find('main h1', match: :first).click
    assert_selector '#personDropdown[aria-expanded=false]'
    find('#personDropdown').click
    assert_field 'header_passport_code_search', with: 'Australia'
    assert_equal 0, page.evaluate_script('window.submits')

    fill_in 'header_passport_code_search', with: 'Germany'
    input.send_keys(:tab, :tab)
    assert_equal 'Australia', input.value
    assert_equal 'AU', find('#header_passport_code', visible: :all).value
    assert_equal 0, page.evaluate_script('window.submits')
  end

  test 'cancelling a Guide search restores the current passport and its guidance' do
    visit '/en/about/Ukrainian'
    fill_in 'user_passport_code_search', with: 'Germany'
    assert_no_selector '.passport-result-card'
    find('#user_passport_code_search').send_keys(:escape)
    assert_field 'user_passport_code_search', with: 'Ukraine'
    assert_selector '.passport-result-card[data-passport=UA] .passport-conditions'
    fill_in 'user_passport_code_search', with: 'unknown'
    find('#user_passport_code_search').send_keys(:tab, :tab)
    assert_selector '.passport-result-card[data-passport=UA] #additional'
    assert_current_path '/en/about/Ukrainian'
  end

  test 'restored answers drop only expired temporary notes' do
    travel_to Time.zone.local(2027, 2, 28, 12) do
      clock = page.driver.browser.execute_cdp('Page.addScriptToEvaluateOnNewDocument',
                                              source: "Date.now = () => #{Time.current.to_i * 1000}").fetch('identifier')
      ['/en', '/en/about/Georgian'].each do |path|
        visit path
        pick_passport 'Georgia' if path == '/en'
        assert_selector '.passport-conditions li', count: 2
        page.execute_script(<<~JS, Time.zone.local(2027, 3, 1).to_i * 1000)
          Date.now = () => arguments[0];
          window.dispatchEvent(new PageTransitionEvent('pageshow', { persisted: true }));
        JS
        assert_selector '.passport-conditions li', count: 1
        assert_selector '.passport-conditions li', text: I18n.t('passports.notes.biometric')
      end
    ensure
      page.driver.browser.execute_cdp('Page.removeScriptToEvaluateOnNewDocument', identifier: clock) if clock
    end
  end

  test 'an incomplete answer never appears as guidance' do
    visit '/en'
    page.execute_script(<<~JS)
      const original = window.fetch;
      window.fetch = function(url, options) {
        if (String(url).endsWith('/answers/CN')) {
          return Promise.resolve(new Response('<div class="passport-result-card" data-passport="CN" data-locale="en">Partial answer</div>'));
        }
        return original(url, options);
      };
    JS
    pick_passport 'China'
    assert_selector '[data-lookup-status]', text: 'Could not load'
    assert_no_selector '.passport-result-card'
    assert_selector '[data-full-guide][href="/en/about/Chinese"]'
  end

  test 'the same homepage passport can be retried after a network failure' do
    visit '/en'
    page.execute_script(<<~JS)
      const original = window.fetch;
      window.fetch = function(url, options) {
        if (String(url).endsWith('/answers/CN')) {
          window.fetch = original;
          return Promise.reject(new Error());
        }
        return original(url, options);
      };
    JS
    pick_passport 'China'
    assert_selector '[data-lookup-status]', text: 'Could not load'
    find('#user_passport_code_search').click
    find('#user_passport_code_results [role=option]', exact_text: 'China').click
    assert_selector '.passport-result-card[data-passport=CN]'
  end

  test 'stale responses cannot overwrite a newer answer and failures retain the Guide link' do
    visit '/'
    page.execute_script(<<~JS)
      const original = window.fetch;
      window.fetch = function(url, options) {
        if (String(url).endsWith('/answers/UA')) return new Promise(resolve => {
          window.finishUkraine = () => original(url).then(resolve);
        });
        if (String(url).endsWith('/answers/CN')) return Promise.reject(new Error());
        return original(url, options);
      };
    JS
    pick_passport 'Ukraine'
    assert_selector '[data-lookup-status]', text: 'Loading'
    pick_passport 'Germany'
    assert_selector '.passport-result-card[data-passport=DE]'
    page.evaluate_async_script('window.finishUkraine().then(arguments[0])')
    assert_selector '.passport-result-card[data-passport=DE]'
    pick_passport 'China'
    assert_selector '[data-lookup-status]', text: 'Could not load'
    assert_no_selector '.passport-result-card'
    find('[data-full-guide]').click
    assert_current_path '/about/Chinese'
  end

  test 'clearing a required passport in edit traveller shows visible validation text on save' do
    user_login
    visit edit_person_path(people(:sally_person), locale: :en)
    assert_selector '[data-passport-settings] [role=combobox]'
    find('[data-passport-settings] [data-picker-clear]').click
    click_button 'Save'
    assert_selector '#person_passport_code_search.is-invalid'
    assert_selector '#person_passport_code_status.text-danger', text: I18n.t('common.choose_passport', locale: :en)
  end
end
