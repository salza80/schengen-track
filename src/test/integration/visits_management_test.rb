require 'test_helper'

class VisitsManagementTest < JavascriptIntegrationTest
  test 'user can view visits page with add button' do
    user_login
    
    visit private_visits_path(locale: :en)
    assert_text 'Trips', wait: 5
    
    # Verify Add Travel button is present
    assert has_selector?('button[data-action="add-visit"]', wait: 5)
  end

  test 'mobile trip cards keep dates and touch actions clean across locales' do
    visits(:two).update!(country: countries(:USA))
    user_login

    [320, 390].each do |width|
      emulate_mobile(width)
      I18n.available_locales.each do |locale|
        visit private_visits_path(locale: locale)
        assert_selector '.trips-table .trip-country-name', text: countries(:USA).localized_name(locale)
        all('.trips-table tbody tr', minimum: 3).each do |row|
          assert_equal 1, row.all('.edit-visit-link', visible: :all).length
          assert_equal 1, row.all('.delete-visit-link', visible: :all).length
          assert_selector '.trip-status-pill'

          layout = page.evaluate_script(<<~JS, row)
            (function(row) {
              const card = row.getBoundingClientRect();
              const buttons = Array.from(row.querySelectorAll('.trip-actions a'), a => a.getBoundingClientRect());
              const country = document.createRange();
              country.selectNodeContents(row.querySelector('.trip-country-name'));
              const overlap = Array.from(country.getClientRects()).some(title => buttons.some(button =>
                title.left < button.right && title.right > button.left && title.top < button.bottom && title.bottom > button.top));
              return {
                targets: buttons.every(button => button.width >= 44 && button.height >= 44),
                inCard: buttons.every(button => button.top >= card.top && button.bottom <= card.bottom && button.left >= card.left && button.right <= card.right),
                overlap: overlap,
                fits: row.scrollWidth <= row.clientWidth && row.querySelector('.trip-dates').scrollWidth <= row.querySelector('.trip-dates').clientWidth
              };
            })(arguments[0])
          JS
          assert layout['targets'], "#{locale} at #{width}px: touch targets"
          assert layout['inCard'], "#{locale} at #{width}px: actions stay inside card"
          refute layout['overlap'], "#{locale} at #{width}px: title and actions overlap"
          assert layout['fits'], "#{locale} at #{width}px: card fits"
        end
      end
    end
  ensure
    clear_mobile_emulation
  end

  test 'mobile card actions open their dialogs, show outcome-first preview, and dates open the calendar' do
    emulate_mobile(320)
    user_login
    row = find('.trips-table tbody tr', match: :first)
    edit = row.find('.edit-visit-link')
    edit.click
    assert_selector '#visitModal.show form[data-visit-form]'
    assert_selector '#visitModal .visit-info-outcome', text: I18n.t('visits.status_within_limit', locale: :en)
    assert_no_selector '#visitModal .visit-info-unsaved'
    assert_equal visits(:one).entry_date.iso8601, find('#visit_entry_date').value
    find('#visit_exit_date').set((visits(:one).exit_date + 1.day).iso8601)
    assert_selector '#visitModal .visit-info-unsaved', text: I18n.t('visits.not_saved', locale: :en)
    within('#visitModal') { find('button.btn-close').click }
    assert_no_selector '#visitModal.show'
    assert_selector '.edit-visit-link:focus'
    assert_equal edit, page.active_element
    assert_current_path private_visits_path(locale: :en)

    delete = row.find('.delete-visit-link')
    delete.find('i').click
    assert_selector '#deleteModal.show'
    within('#deleteModal') { click_button 'Cancel' }
    assert_no_selector '#deleteModal.show'
    assert_selector '.delete-visit-link:focus'
    assert_equal delete, page.active_element

    row.find('.trip-dates').click
    assert_current_path private_days_path(locale: :en), ignore_query: true
    assert_equal({ 'year' => '2014', 'month' => '3', 'day' => '10' }, Rack::Utils.parse_query(URI.parse(page.current_url).query))
  ensure
    clear_mobile_emulation
  end

  test 'desktop trips retain grouped cards, plain-language status, and a single action column' do
    user_login
    [768, 1400].each do |width|
      page.current_window.resize_to(width, 1000)
      assert_selector '.trips-group-card'
      row = find('.trips-table tbody tr', match: :first)
      assert row.has_text?('Germany')
      assert_equal 'table-cell', row.find('.trip-actions').style('display')['display']
      assert_equal 1, row.all('.edit-visit-link', visible: :all).length
      assert_equal 1, row.all('.delete-visit-link', visible: :all).length
      destination = row.find('.trip-destination').native.rect
      assert_operator row.find('.trip-actions').native.rect.x, :>, destination.x + destination.width
    end
  ensure
    page.current_window.resize_to(1400, 1000)
  end

  test 'the visa section anchor stays below the fixed navigation' do
    visa_user_login
    [320, 1400].each do |width|
      emulate_mobile(width)
      visit private_visas_path(locale: :en, anchor: 'visas')
      assert_selector '#visas'
      assert page.evaluate_script(<<~JS)
        document.getElementById('visas').getBoundingClientRect().top >=
          document.querySelector('nav.navbar').getBoundingClientRect().bottom
      JS
    end
  ensure
    clear_mobile_emulation
  end

  test 'visas tab layout, links, and mobile responsiveness work for visa-required travelers' do
    visa_user_login
    # Desktop: Visas tab visible, aligned inside col-lg-9, sidebar Go to Visas points to /my/visas
    visit private_visits_path(locale: :en)
    within('.planner-switch') do
      assert_selector 'a[data-planner-switch="trips"].is-active'
      assert_selector 'a[data-planner-switch="calendar"]'
      assert_selector "a[data-planner-switch='visas'][href='#{private_visas_path(locale: :en)}']"
    end
    assert_selector ".calendar-sidebar a[href='#{private_visas_path(locale: :en)}']"
    assert_no_selector '#visas'

    trips_switch_x = find('.planner-switch').native.rect.x
    cta_rect = find('.planner-header-cta button').native.rect
    sidebar_rect = find('.calendar-sidebar').native.rect
    assert_operator cta_rect.x + cta_rect.width, :<=, sidebar_rect.x

    # Navigate to Visas tab
    find('a[data-planner-switch="visas"]').click
    assert_current_path private_visas_path(locale: :en)
    assert_selector 'a[data-planner-switch="visas"].is-active'
    assert_selector 'nav.navbar li.nav-item.active', text: I18n.t('common.planner', locale: :en)
    assert_selector '#visas.trips-group-card table.visas-modern-table'
    assert_selector '.planner-header-cta button[data-action="add-visa"]'
    assert_no_selector ".calendar-sidebar a[href='#{private_visas_path(locale: :en)}']"
    assert_in_delta trips_switch_x, find('.planner-switch').native.rect.x, 2

    # Mobile view (320px and 390px): no horizontal overflow across Trips, Visas, and Calendar
    [320, 390].each do |width|
      emulate_mobile(width)
      [private_visits_path(locale: :en), private_visas_path(locale: :en), private_days_path(locale: :en)].each do |path|
        visit path
        assert_selector '.planner-header .planner-switch'
        overflow = page.evaluate_script('document.documentElement.scrollWidth - document.documentElement.clientWidth')
        assert_operator overflow, :<=, 1, "Expected no horizontal overflow on #{path} at #{width}px, got #{overflow}px"
      end
    end
  ensure
    clear_mobile_emulation
  end

  test 'switching from trips to calendar stays at the top while jump to today scrolls' do
    user_login
    visit private_visits_path(locale: :en)
    assert_no_selector 'a[data-planner-switch="visas"]'

    find('a[data-planner-switch="calendar"]').click
    assert_current_path private_days_path(locale: :en)
    assert_selector '.calendar-month', minimum: 1
    # Wait past calendar.js 500ms scroll timer
    sleep 0.7
    assert_operator page.evaluate_script('window.scrollY'), :<=, 5, 'Switching from Trips to Calendar should not scroll down to today'

    # Calendar header Add Travel button opens #visitModal
    find('.planner-header-cta button[data-action="add-visit"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]', wait: 10
    within('#visitModal') { click_button I18n.t('common.cancel', locale: :en) }
    assert_no_selector '.modal-backdrop'
  end

  private

  def emulate_mobile(width)
    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 844, deviceScaleFactor: 1, mobile: true)
    page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled', enabled: true, maxTouchPoints: 1)
  end

  def clear_mobile_emulation
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
    page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled', enabled: false)
    page.current_window.resize_to(1400, 1000)
  end
end
