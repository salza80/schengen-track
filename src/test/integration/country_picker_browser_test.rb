require 'test_helper'

class CountryPickerBrowserTest < JavascriptIntegrationTest
  test 'the preview follows the first Schengen day when a trip spans accession' do
    countries(:Germany).update!(name: 'Romania', country_code: 'RO', schengen_start_date: Date.new(2024, 3, 31))
    user_login
    visit '/en/my/days?year=2024&month=3&day=25'
    find('[data-date="2024-03-25"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    choose_visit_country('Romania')
    fill_in 'visit_exit_date', with: Date.new(2024, 3, 30)
    assert_selector '#outside-schengen-note'
    fill_in 'visit_exit_date', with: Date.new(2024, 4, 5)
    assert_selector '[data-entry-heading]', text: 'In Schengen from March 31, 2024'
    assert_selector '[data-departure-days-used]', text: 'Days used: 6/90'
    fill_in 'visit_entry_date', with: Date.new(2024, 4, 1)
    assert_selector '[data-entry-heading]', text: 'Entry date information'
    assert_selector '[data-departure-days-used]', text: 'Days used: 5/90'
  end

  test 'country search filters directly and supports keyboard selection and cancellation' do
    user_login
    visit '/en/my/days?year=2027&month=4&day=12'
    find('[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    fill_in 'visit_country_search', with: 'GERM'
    assert_selector '#visit_country_results [role="option"]', text: 'Germany'
    find('#visit_country_search').send_keys(:arrow_down, :enter)
    assert_equal 'Germany', find('#visit_country_search').value
    assert_equal 'DE', find('#visit_country_code', visible: :all).value
    assert_selector '#visit_country_search[aria-expanded="false"]'
    fill_in 'visit_country_search', with: 'no such country'
    assert_selector '#visit_country_status', text: I18n.t('visits.country_no_matches')
    assert_equal '', find('#visit_country_code', visible: :all).value
    assert page.evaluate_script("document.getElementById('visit_country_search').validity.customError")
    find('#visit_country_search').send_keys(:escape)
    assert_selector '#visit_country_search[aria-expanded="false"]'
    assert_selector '#visitModal.show'
    find('#visit_country_search').send_keys(:escape)
    assert_no_selector '#visitModal.show'
  end

  test 'country search supports Turkish case folding and French accents' do
    user_login
    [['tr', 'ital', 'İtalya', 'IT'], ['fr', 'etats', 'États-Unis', 'US']].each do |locale, query, name, code|
      visit "/#{locale}/my/days?year=2027&month=4&day=12"
      find('[data-date="2027-04-12"]').click
      assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
      fill_in 'visit_country_search', with: query
      find('#visit_country_results [role="option"]', text: name, exact_text: true).click
      assert_equal code, find('#visit_country_code', visible: :all).value
    end
  end

  test 'touch selection releases focus so the mobile keyboard closes, mouse selection keeps it' do
    user_login
    visit '/en/my/days?year=2027&month=4&day=12'
    find('[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'

    fill_in 'visit_country_search', with: 'ger'
    assert_selector '#visit_country_results [role="option"]', text: 'Germany', exact_text: true
    page.execute_script(<<~JS)
      const el = Array.from(document.querySelectorAll('#visit_country_results [role="option"]'))
        .find((node) => node.textContent.trim() === 'Germany');
      el.dispatchEvent(new PointerEvent('pointerdown', { pointerType: 'touch', bubbles: true, cancelable: true }));
      el.click();
    JS
    assert_equal 'DE', find('#visit_country_code', visible: :all).value
    assert_equal false, page.evaluate_script("document.activeElement === document.getElementById('visit_country_search')")

    fill_in 'visit_country_search', with: 'ind'
    find('#visit_country_results [role="option"]', text: 'India', exact_text: true).click
    assert_equal 'IN', find('#visit_country_code', visible: :all).value
    assert_selector '#visit_country_search:focus'
  end

  test 'country search leaves composition Enter to the input method' do
    user_login
    visit '/en/my/days?year=2027&month=4&day=12'
    find('[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    fill_in 'visit_country_search', with: 'ger'
    page.execute_script(<<~JS)
      document.getElementById('visit_country_search').dispatchEvent(new KeyboardEvent('keydown', {
        key: 'Enter', isComposing: true, bubbles: true, cancelable: true
      }));
    JS
    assert_equal 'ger', find('#visit_country_search').value
    assert_equal '', find('#visit_country_code', visible: :all).value
    assert_selector '#visit_country_search[aria-expanded="true"]'

    # Some IMEs finish without another input event after compositionend.
    page.execute_script(<<~JS)
      const field = document.getElementById('visit_country_search');
      field.value = 'Germany';
      field.dispatchEvent(new InputEvent('input', { isComposing: true, bubbles: true }));
    JS
    assert_equal '', find('#visit_country_code', visible: :all).value
    page.execute_script("document.getElementById('visit_country_search').dispatchEvent(new CompositionEvent('compositionend'))")
    assert_equal 'DE', find('#visit_country_code', visible: :all).value
  end


  test 'filtering countries starts the result list at the top' do
    user_login
    visit '/en/my/days?year=2027&month=4&day=12'
    find('[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    fill_in 'visit_country_search', with: 'ger'
    assert_selector '#visit_country_results [role="option"]', text: 'Germany', exact_text: true
    find('[data-picker-clear]').send_keys(:enter)
    assert_selector '#visit_country_search:focus'
    assert_selector '#visit_country_results:not([hidden])'
    # The scrollable list contains the full catalogue, including offscreen rows.
    assert_selector '#visit_country_results [role="option"]', minimum: 100, visible: :all
    page.execute_script("document.getElementById('visit_country_results').scrollTop = 300")
    assert_operator page.evaluate_script("document.getElementById('visit_country_results').scrollTop"), :>, 0
    fill_in 'visit_country_search', with: 'a'
    assert_equal 0, page.evaluate_script("document.getElementById('visit_country_results').scrollTop")
  end

  ['calendar', 'trips'].each do |view|
    test "#{view} creates and edits countries across continents without a dependent select" do
      user_login
      if view == 'calendar'
        visit '/en/my/days?year=2027&month=4&day=12'
        find('[data-date="2027-04-12"]').click
      else
        visit '/en/my/visits'
        find('[data-action="add-visit"]', match: :first).click
      end
      assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
      assert_no_selector '[data-continent-selector]', visible: :all
      fill_in 'visit_entry_date', with: Date.iso8601('2027-04-12')
      fill_in 'visit_exit_date', with: Date.iso8601('2027-04-14')
      choose_visit_country('Germany')
      assert_selector '#visitModal [data-entry-allowance] a[target="_blank"][rel="noopener noreferrer"]',
                      text: I18n.t('planner.manual')
      assert_no_selector '#visitModal a[href^="https://"]:not([target="_blank"])', visible: :all
      choose_visit_country('India')
      assert_equal 'IN', find('#visit_country_code', visible: :all).value
      click_button 'Save'
      assert_no_selector '#visitModal.show', wait: 10
      if view == 'calendar'
        assert_selector '[data-date="2027-04-12"] .day-country', text: 'India', visible: :all, wait: 10
        find('[data-date="2027-04-12"]').click
      else
        assert_selector '.edit-visit-link', wait: 10
        record = visits(:one).person.visits.find_by!(entry_date: Date.new(2027, 4, 12))
        find(".edit-visit-link[data-visit-id='#{record.id}']").click
      end
      assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
      assert_equal 'India', find('#visit_country_search').value
      assert_equal 'IN', find('#visit_country_code', visible: :all).value
      choose_visit_country('Australia')
      click_button 'Save'
      assert_no_selector '#visitModal.show', wait: 10
      if view == 'calendar'
        assert_selector '[data-date="2027-04-12"] .day-country', text: 'Australia', visible: :all, wait: 10
      else
        assert_selector 'tr', text: 'Australia', wait: 10
      end
      record = visits(:one).person.visits.find_by!(entry_date: Date.new(2027, 4, 12))
      assert_equal countries(:Australia), record.country
    end
  end

  test 'opening the Trips dialog preserves country input started during its animation' do
    user_login
    visit '/en/my/visits'
    page.execute_script(<<~JS)
      document.querySelector('#visitModal .modal-dialog').style.transitionDuration = '1s';
      jQuery('#visitModal').one('shown.bs.modal', function() {
        document.body.dataset.countryDialogReady = 'true';
      });
    JS
    find('[data-action="add-visit"]', match: :first).click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    fill_in 'visit_country_search', with: 'India'
    assert_selector 'body[data-country-dialog-ready="true"]', wait: 5
    assert_selector '#visit_country_search:focus'
    assert_equal 'visit_country_search', page.evaluate_script('document.activeElement.id')
    assert_selector '#visit_country_results [role="option"]', text: 'India', exact_text: true
  end

  test 'Enter never commits an unhighlighted country suggestion' do
    user_login
    visit '/en/my/days?year=2027&month=4&day=12'
    find('[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    find('#visit_country_search').click
    find('#visit_country_search').send_keys(:enter)
    assert_equal '', find('#visit_country_search').value
    assert_equal '', find('#visit_country_code', visible: :all).value
    fill_in 'visit_country_search', with: 'ger'
    find('#visit_country_search').send_keys(:enter)
    assert_equal 'ger', find('#visit_country_search').value
    assert_equal '', find('#visit_country_code', visible: :all).value
    find('#visit_country_search').send_keys(:arrow_down, :enter)
    assert_equal 'Germany', find('#visit_country_search').value
    assert_equal 'DE', find('#visit_country_code', visible: :all).value
  end

  test 'country picker lists Schengen countries first with a separator until a search is typed' do
    user_login
    visit '/en/my/days?year=2027&month=4&day=12'
    find('[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    find('#visit_country_search').click

    assert_selector '#visit_country_results .picker-group-header', count: 2
    assert_selector '#visit_country_results .picker-group-separator', text: /\A#{Regexp.escape(I18n.t('visits.country_group_other'))}\z/i
    # First option is Austria (first Schengen country alphabetically), not Afghanistan
    assert_selector '#visit_country_results [role="option"]', text: 'Austria'
    first_option = page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector('#visit_country_results [role="option"]');
        return el && { text: el.textContent, schengen: el.dataset.schengen, badge: el.dataset.schengenBadge };
      })()
    JS
    assert_equal 'Austria', first_option['text']
    assert_equal 'true', first_option['schengen']
    assert_equal I18n.t('visits.country_badge_schengen'), first_option['badge']
    # ArrowDown skips group headers and highlights Austria
    find('#visit_country_search').send_keys(:arrow_down, :enter)
    assert_equal 'Austria', find('#visit_country_search').value
    assert_equal 'AT', find('#visit_country_code', visible: :all).value

    # Typing 1+ characters switches to flat best-match ordering without group headers,
    # while keeping Schengen / Outside indicators on each option
    fill_in 'visit_country_search', with: 'a'
    assert_no_selector '#visit_country_results .picker-group-header'
    assert_selector '#visit_country_results [role="option"]', text: 'Afghanistan'
    first_match = page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector('#visit_country_results [role="option"]');
        return el && { text: el.textContent, schengen: el.dataset.schengen, badge: el.dataset.schengenBadge };
      })()
    JS
    assert_equal 'Afghanistan', first_match['text']
    assert_equal 'false', first_match['schengen']
    assert_equal I18n.t('visits.country_badge_outside'), first_match['badge']
  end

  test 'country search prioritizes name prefixes and exact ISO country codes' do
    user_login
    visit '/en/my/days?year=2027&month=4&day=12'
    find('[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    fill_in 'visit_country_search', with: 'ger'
    assert_selector '#visit_country_results [role="option"]:first-child', exact_text: 'Germany'
    assert_selector '#visit_country_results [role="option"]', text: 'Algeria', exact_text: true
    fill_in 'visit_country_search', with: 'us'
    assert_selector '#visit_country_results [role="option"]:first-child', exact_text: 'United States'
    find('#visit_country_search').send_keys(:arrow_down, :enter)
    assert_equal 'US', find('#visit_country_code', visible: :all).value
    fill_in 'visit_country_search', with: 'india'
    find('#visit_country_search').send_keys(:enter)
    assert_equal 'India', find('#visit_country_search').value
    assert_equal 'IN', find('#visit_country_code', visible: :all).value
  end

  test 'a selected country can be cleared and replaced without submitting the visit' do
    user_login
    visit '/en/my/days?year=2027&month=4&day=12'
    find('[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    choose_visit_country('Germany')
    assert_no_difference('Visit.count') do
      button = find('[data-picker-clear]')
      assert_equal I18n.t('visits.country_clear'), button['aria-label']
      button.send_keys(:enter)
      assert_equal '', find('#visit_country_search').value
      assert_equal '', find('#visit_country_code', visible: :all).value
      assert_selector '#visit_country_search:focus'
      assert_selector '#visit_country_results [role="option"]', minimum: 100
      assert_no_selector '[data-picker-clear]'
    end
    choose_visit_country('India')
    assert_equal 'IN', find('#visit_country_code', visible: :all).value
  end

  test 'allowance hint updates do not move the country control on mobile' do
    original_info = VisitsController.instance_method(:max_stay_info)
    VisitsController.define_method(:max_stay_info) do
      sleep 1
      original_info.bind_call(self)
    end
    page.current_window.resize_to(390, 844)
    user_login
    visit '/en/my/days?year=2027&month=4&day=12'
    find('[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    assert_selector '#max-stay-info .exit-date-link', wait: 10
    top = page.evaluate_script("document.getElementById('visit_country_search').getBoundingClientRect().top")
    choose_visit_country('Germany')
    assert_in_delta top, page.evaluate_script("document.getElementById('visit_country_search').getBoundingClientRect().top"), 1
    assert_selector '#max-stay-info .exit-date-link', wait: 10
    assert_in_delta top, page.evaluate_script("document.getElementById('visit_country_search').getBoundingClientRect().top"), 1
  ensure
    VisitsController.define_method(:max_stay_info, original_info) if original_info
    page.current_window.resize_to(1400, 1000)
  end

  [
    ['en', 'ger', 'Germany', 'DE'],
    ['de', 'oesterreich', 'Österreich', 'AT'],
    ['fr', 'etats‑unis', 'États-Unis', 'US'],
    ['es', 'alem', 'Alemania', 'DE'],
    ['pt-BR', 'alem', 'Alemanha', 'DE'],
    ['tr', 'irlanda', 'İrlanda', 'IE'],
    ['hi', 'जर्म', 'जर्मनी', 'DE'],
    ['ar', 'المانيا', 'ألمانيا', 'DE'],
    ['ru', 'герм', 'Германия', 'DE'],
    ['uk', 'німеч', 'Німеччина', 'DE'],
    ['zh-CN', '德国', '德国', 'DE']
  ].each do |locale, query, name, code|
    [320, 1440].each do |width|
      test "#{locale} country search and clearing work at #{width}px" do
        user_login
        page.current_window.resize_to(width, 844)
        page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 844,
                                        deviceScaleFactor: 1, mobile: width == 320)
        page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled', enabled: width == 320, maxTouchPoints: 1)
        visit "/#{locale}/my/days?year=2027&month=4&day=12"
        find('[data-date="2027-04-12"]').click
        assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
        fill_in 'visit_country_search', with: query
        find('#visit_country_results [role="option"]', text: name, exact_text: true).click
        assert_equal name, find('#visit_country_search').value
        assert_equal code, find('#visit_country_code', visible: :all).value
        # Exercise long localized labels as well as the search-specific sample.
        fill_in 'visit_country_search', with: 'UM'
        find('#visit_country_results-option-UM').click
        assert_equal CountryCatalog.find_by_code('UM', locale: locale).name, find('#visit_country_search').value
        assert_equal width, page.evaluate_script('innerWidth')
        button = find('[data-picker-clear]')
        assert_equal I18n.t('visits.country_clear', locale: locale), button['aria-label']
        assert page.evaluate_script('document.documentElement.scrollWidth <= innerWidth')
        assert page.evaluate_script(<<~JS)
          document.querySelector('#visitModal .modal-content').scrollWidth <=
            document.querySelector('#visitModal .modal-content').clientWidth
        JS
        button.send_keys(:enter)
        assert_equal '', find('#visit_country_code', visible: :all).value
        assert_selector '#visit_country_search:focus'
        fill_in 'visit_country_search', with: 'zzzz-no-country'
        assert_selector '#visit_country_status', text: I18n.t('visits.country_no_matches', locale: locale)
      ensure
        page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
        page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled', enabled: false)
        page.current_window.resize_to(1400, 1000)
      end
    end
  end
end
