require 'test_helper'

class VisaTrackingBrowserTest < JavascriptIntegrationTest
  test 'a traveller can store a visa and reach the disabled setting from the Visas tab' do
    person = people(:sally_person)
    person.update!(passport_category: PassportCategory.resolve('CN'), visa_tracking_enabled: false)
    person.visas.delete_all
    user_login
    visit private_visits_path(locale: :en)
    find('[data-planner-switch=visas]').click
    assert_selector '.visa-tracking-status .badge', exact_text: 'Off'
    assert_selector '.visa-guidance.d-none.d-lg-block', text: 'Visa guidance'
    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: 375, height: 844,
                                   deviceScaleFactor: 1, mobile: true)
    assert_selector '.visa-list-section + .visa-guidance.d-lg-none', text: 'Visa guidance'
    assert_no_selector '.visa-guidance.d-none.d-lg-block'
    find('[data-action=add-visa]').click
    assert_selector '#visaModal.show #visa_start_date'
    fill_in 'visa_start_date', with: Date.new(2027, 1, 1)
    fill_in 'visa_end_date', with: Date.new(2027, 3, 31)
    fill_in 'visa_no_entries', with: '2'
    find('#saveVisaButton').click
    assert_selector '.visa-row'
    refute person.reload.visa_tracking?
    find('.visa-tracking-status a[href*="person_visa_tracking_enabled"]').click
    assert_selector '[data-passport-settings] [role=combobox]'
    assert_unchecked_field 'Enable visa tracking'
    check 'Enable visa tracking'
    click_button 'Save'
    assert_selector '.visa-tracking-status .badge', exact_text: 'On'
    assert_selector '.visa-list-section + .visa-guidance.d-lg-none', text: 'Visa guidance'
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  test 'passport and tracking use the traveller form columns and fit on mobile' do
    person = people(:sally_person)
    person.update!(passport_category: PassportCategory.resolve('CN'))
    user_login
    [edit_person_path(person, locale: :en), my_details_path(locale: :en)].each do |path|
      visit path
      assert_selector '[data-passport-settings] label.col-form-label', exact_text: 'Passport'
      assert_selector '[data-tracking-control] label.col-form-label', exact_text: 'Enable visa tracking'
      [1400, 390].each do |width|
        page.current_window.resize_to(width, 900)
        assert page.evaluate_script(<<~JS), "#{path} at #{width}px"
          (() => {
            const row = document.querySelector('[data-tracking-control]');
            const label = row.querySelector('label').getBoundingClientRect();
            const box = row.querySelector('[type=checkbox]').getBoundingClientRect();
            const passport = document.querySelector('[data-passport-settings] [role=combobox]').getBoundingClientRect();
            return box.left >= label.right && box.right <= innerWidth &&
              box.top >= label.top && box.bottom <= label.bottom &&
              (innerWidth < 576 || Math.abs(box.left - passport.left) < 1);
          })()
        JS
      end
      find('[data-tracking-control] label').click
      assert_unchecked_field 'Enable visa tracking'
    end
  ensure
    page.current_window.resize_to(1400, 900)
  end

  test 'the passport changes defaults and shows the Guide only for conditional passports' do
    person = people(:sally_person)
    user_login
    visit edit_person_path(person, locale: :en)
    choose_code('IN')
    assert_checked_field 'Enable visa tracking'
    assert_no_selector '[data-condition-link]'
    choose_code('HK')
    assert_unchecked_field 'Enable visa tracking'
    assert_selector '[data-condition-link][href]'
    assert_selector '[data-guidance-passport] a', text: 'Hong Kong Immigration Department'
    choose_code('UA')
    assert_selector '[data-guidance-group=eu_guidance] a', text: 'European Commission'
    assert_no_selector '[data-guidance-group=passport_authority]'
    choose_code('DK-FO')
    assert_no_selector '[data-guidance-group=eu_guidance]'
    assert_selector '[data-guidance-passport] a', text: 'Føroya Politi'
    assert_no_selector '[data-guidance-passport] a', text: 'Hong Kong Immigration Department'
    choose_code('GE')
    assert_selector '[data-guidance-passport] a', text: 'Ministry of Foreign Affairs of Georgia'
    choose_code('HK')
    assert_no_selector '[data-guidance-passport] a', text: 'Ministry of Foreign Affairs of Georgia'
    choose_code('IN')
    assert_no_selector '[data-guidance-passport]'
    choose_code('HK')
    assert_text 'Visa-free if conditions are met'
    click_button 'Save'
    assert_current_path '/en/people'
    assert_nil person.reload.visa_tracking_enabled
    visit edit_person_path(person, locale: :en)
    check 'Enable visa tracking'
    %w[US DE].each do |code|
      choose_code(code)
      assert_no_selector '[data-guidance-passport], [data-condition-link], [data-tracking-control]'
      assert_selector '#person_visa_tracking_enabled:disabled:not(:checked)', visible: :all
    end
    choose_code('HK')
    assert_checked_field 'Enable visa tracking'
    fill_in 'person_first_name', with: ' '
    click_button 'Save'
    assert_selector '#error_explanation'
    fill_in 'person_first_name', with: 'Sally'
    click_button 'Save'
    assert_current_path '/en/people'
    assert person.reload.visa_tracking?
    visit my_details_path(locale: :en)
    uncheck 'Enable visa tracking'
    assert_selector '[data-guidance-passport] a', text: 'Hong Kong Immigration Department'
    click_button 'Save'
    assert_current_path '/en/my/visits'
    assert_equal false, person.reload.visa_tracking_enabled
  end

  test 'a gap later in a saved trip is labeled and prefilled with only the missing dates' do
    person = people(:sally_person)
    person.update!(passport_category: PassportCategory.resolve('IN'))
    person.visits.delete_all
    person.visas.delete_all
    first = Date.new(2026, 9, 1)
    person.visits.create!(country: countries(:Germany), entry_date: first, exit_date: first + 59)
    [[0, 29], [31, 59]].each do |start, finish|
      person.visas.create!(visa_type: 'S', no_entries: 0, start_date: first + start, end_date: first + finish)
    end
    user_login
    find('.edit-visit-link').click
    assert_selector '[data-entry-visa-status]', text: "Outside saved visa dates · #{I18n.l(first + 30, format: :travel, locale: :en)}"
    find('[data-visit-add-visa]').click
    assert_equal '2026-10-01', find('#visa_start_date').value
    assert_equal '2026-10-01', find('#visa_end_date').value
  end

  test 'day and visa warnings fit together at narrow widths in every locale' do
    person = people(:sally_person)
    person.update!(passport_category: PassportCategory.resolve('IN'))
    person.visits.delete_all
    person.visas.delete_all
    person.visits.create!(country: countries(:Germany), entry_date: Date.current - 90, exit_date: Date.current)
    user_login
    [320, 375].each do |width|
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 844,
                                     deviceScaleFactor: 1, mobile: true)
      I18n.available_locales.each do |locale|
        visit private_visits_path(locale: locale)
        assert_selector '.trip-row .visa-warning'
        assert_selector '.trip-row .is-overstay'
        pill_colors = status_colors('.trip-status-pill')
        assert page.evaluate_script(<<~JS), "#{locale} at #{width}px"
          (() => {
            const tags = [...document.querySelectorAll('.trip-status-pill, .mobile-status-title .badge')];
            const rects = tags.map(tag => tag.getBoundingClientRect());
            return document.documentElement.scrollWidth <= innerWidth &&
              tags.every(tag => tag.scrollWidth <= tag.clientWidth + 1) &&
              rects.every((a, i) => a.left >= 0 && a.right <= innerWidth &&
                rects.slice(i + 1).every(b => a.right <= b.left || b.right <= a.left ||
                  a.bottom <= b.top || b.bottom <= a.top));
          })()
        JS
        visit private_days_path(locale: locale)
        find('.calendar-legend-mobile-summary').click
        assert_selector '.calendar-legend-item.visa-warning a', count: 1
        assert_equal pill_colors, status_colors('.calendar-legend-item')
        assert page.evaluate_script(<<~JS), "Calendar legend in #{locale} at #{width}px"
          (() => {
            const item = document.querySelector('.calendar-legend-item.visa-warning');
            return item.scrollWidth <= item.clientWidth + 1 && document.documentElement.scrollWidth <= innerWidth;
          })()
        JS
      end
    end
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  private

  def status_colors(base)
    %w[visa-warning overstay].map do |state|
      suffix = state == 'overstay' && base == '.trip-status-pill' ? 'is-overstay' : state
      find("#{base}.#{suffix}").style('background-color', 'color')
    end
  end

  def choose_code(code)
    pick_passport PassportCatalog.find_by_code(code).name, from: 'person_passport_code'
  end
end
