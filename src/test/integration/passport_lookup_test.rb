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
    assert_selector '.passport-result-card a', text: /SafeTravel/
    assert_equal url, page.current_url
    assert_equal history, page.evaluate_script('history.length')
    assert_selector "[data-full-guide][href='/en/about/#{PassportCatalog.find_by_code('NZ').guide_slug}']"
    find('#nationality .picker-clear').click
    assert_no_selector '.passport-result-card, [data-full-guide]'
    fill_in 'user_passport_code_search', with: 'Guam'
    assert_selector '#user_passport_code_status', text: 'No matching passports'
    pick_passport 'China'
    assert_selector '.passport-result-card[data-passport=CN]'
    visit '/en/visits'
    assert_field 'calculator_passport_selector_search', with: ''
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
end
