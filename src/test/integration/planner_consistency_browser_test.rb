require 'test_helper'

class PlannerConsistencyBrowserTest < JavascriptIntegrationTest
  test 'the desktop heading explains the total and mobile cards label it inline' do
    person = people(:sally_person)
    person.visits.delete_all
    person.visits.create!(country: countries(:Germany), entry_date: '2026-09-01', exit_date: '2026-09-30')
    person.visits.create!(country: countries(:Germany), entry_date: '2026-10-01', exit_date: '2026-10-20')
    travel_to Time.zone.local(2026, 12, 14, 12)
    user_login
    find('.trip-days-help').hover
    assert_selector '.tooltip', text: I18n.t('visits.schengen_days_help')
    assert_no_selector '.trip-days-value', text: 'Schengen days'

    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: 360, height: 800, deviceScaleFactor: 1, mobile: true)
    assert_selector '.trip-days-value', text: %r{50\s*/ 90 Schengen days}
    assert_selector '.trip-dates', text: /20 days/
    assert page.evaluate_script('document.documentElement.scrollWidth <= window.innerWidth')
    assert_selector '.trip-list-actions .trips-export-btn[aria-label="Export CSV"]', exact_text: 'CSV'
    assert_in_delta find('.trips-export-btn').native.rect.y, find('.trip-list-actions button').native.rect.y, 1
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  test 'localized trip controls and tables fit the card at narrow breakpoints' do
    travel_to Time.zone.local(2026, 12, 14, 12)
    person = people(:sally_person)
    person.visits.delete_all
    person.visas.delete_all
    person.update!(passport_category: PassportCategory.resolve('IN'), visa_tracking_enabled: true)
    # Check both the plain status pill and the longer outside-date warning.
    person.visas.create!(visa_type: 'S', no_entries: 0, start_date: '2027-01-01', end_date: '2027-01-31')
    person.visits.create!(country: countries(:Germany), entry_date: '2027-01-02', exit_date: '2027-01-03')
    person.visits.create!(country: countries(:Germany), entry_date: '2026-09-01', exit_date: '2026-09-30')
    user_login
    I18n.available_locales.each do |locale|
      visit private_visits_path(locale: locale)
      assert_selector '.trip-status-pill.is-ok'
      assert_selector '.trip-status-pill.visa-warning'
      [320, 600, 768, 992, 1200].each do |width|
        page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 900, deviceScaleFactor: 1, mobile: false)
        clipped = page.evaluate_script(<<~JS)
          Array.from(document.querySelectorAll('.trips-group-card, .trip-row, .planner-header, .trip-list-actions'))
            .filter(el => el.scrollWidth > el.clientWidth).map(el => el.className)
        JS
        assert_empty clipped, "#{locale} at #{width}px"
        next if width >= 768

        assert page.evaluate_script(<<~JS), "Trips actions must sit beside the title at #{locale}/#{width}px"
          (() => {
            const rect = selector => document.querySelector(selector).getBoundingClientRect();
            const title = rect('.planner-title');
            const actions = rect('.trip-list-actions');
            const tabs = rect('.planner-switch');
            return actions.bottom <= tabs.top && actions.top < title.bottom &&
              title.top < actions.bottom && [...document.querySelectorAll('.trip-list-actions .btn')]
                .every(button => button.getBoundingClientRect().height >= 44);
          })()
        JS
      end
    end

    # Without any saved visa the shorter warning fits on one line on desktop.
    person.visas.delete_all
    visit private_visits_path(locale: :en)
    warning = find('.trip-status-pill.visa-warning', text: 'No visa saved', match: :first)
    assert_operator warning.native.rect.height, :<, 2 * warning.style('line-height')['line-height'].to_f
  ensure
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  test 'the same modal clears the conflict and allows an accurate overstay record' do
    travel_to Time.zone.local(2026, 12, 14, 12)
    person = people(:sally_person)
    person.visits.delete_all
    person.visits.create!(country: countries(:Germany), entry_date: '2026-09-01', exit_date: '2026-10-30')
    user_login
    find('[data-action="add-visit"]', match: :first).click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    assert_equal '2026-10-31', find('#visit_entry_date').value
    choose_visit_country('Germany')
    fill_in 'visit_entry_date', with: Date.new(2026, 10, 10)
    fill_in 'visit_exit_date', with: Date.new(2026, 10, 15)
    assert_selector '[data-visit-conflict]', text: /Germany.*30 Oct 2026/
    assert_no_selector '[data-visit-outcome].is-ok'
    find('#saveVisitButton').click
    assert_selector '[data-visit-errors]', text: /Germany/
    fill_in 'visit_entry_date', with: Date.new(2026, 10, 31)
    fill_in 'visit_exit_date', with: Date.new(2026, 12, 15)
    assert_selector '[data-departure-overstay]', text: /window: 16/
    assert_no_selector '[data-visit-conflict], [data-visit-errors]'
    find('#saveVisitButton').click
    assert_selector '.trips-group-ongoing .trip-days', text: /106\s*\/ 90/
    assert_selector '.calendar-sidebar-status', text: /105.*window: 15/m
    assert_equal 2, person.visits.count
  end

  test 'a long draft distinguishes the window excess from days over during the trip' do
    people(:sally_person).visits.delete_all
    user_login
    find('[data-action="add-visit"]', match: :first).click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    fill_in 'visit_entry_date', with: Date.new(2026, 1, 1)
    fill_in 'visit_exit_date', with: Date.new(2026, 8, 2)
    choose_visit_country('Germany')
    assert_selector '[data-departure-overstay]', text: /window: 90/
    assert_selector '[data-trip-overstay]', text: /124 .*1 Apr 2026/
  end
end
