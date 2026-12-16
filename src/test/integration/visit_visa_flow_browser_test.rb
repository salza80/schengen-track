require 'test_helper'

class VisitVisaFlowBrowserTest < JavascriptIntegrationTest
  test 'an exempt traveler can edit stored visas but cannot open Add Visa by URL' do
    visa = people(:sally_person).visas.create!(visa_type: 'S', no_entries: 1,
                                             start_date: '2024-01-01', end_date: '2024-02-01')
    user_login
    visit '/en/my/visas?open=visa'
    assert_current_path '/en/my/visas'
    assert_no_selector '#visaModal.show'
    find(".edit-visa-link[data-visa-id='#{visa.id}']").click
    assert_selector '#visaModal.show #visa_start_date'
  end

  test 'visa-required travelers can open Add Visa by URL' do
    visa_user_login
    visit '/en/my/visas?open=visa'
    assert_selector '#visaModal.show #visa_start_date'
  end

  test 'a draft second entry warns without a valid visa or within-limit message' do
    person = people(:visa_required_person)
    person.visas.create!(visa_type: 'S', no_entries: 1, start_date: '2027-04-01', end_date: '2027-04-30')
    person.visits.create!(country: countries(:Germany), entry_date: '2027-04-01', exit_date: '2027-04-05')
    visa_user_login
    visit '/en/my/days?year=2027&month=4&day=12'
    find('[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    fill_in 'visit_exit_date', with: Date.new(2027, 4, 16)
    choose_visit_country('Germany')
    assert_selector '[data-entry-visa-entries]', text: I18n.t('days.tooltip.entries_exceeded', count: 2, total: 1)
    assert_no_selector '[data-entry-visa-status]', text: I18n.t('days.tooltip.valid_visa')
    assert_no_selector '[data-visit-outcome].is-ok'
  end

  test 'inline visa dates start at accession and reset when the draft changes' do
    countries(:Germany).update!(name: 'Romania', country_code: 'RO', schengen_start_date: Date.new(2024, 3, 31))
    visa_user_login
    visit '/en/my/days?year=2024&month=3&day=25'
    find('[data-date="2024-03-25"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    fill_in 'visit_exit_date', with: Date.new(2024, 4, 5)
    choose_visit_country('Romania')
    find('[data-visit-add-visa]').click
    assert_equal '2024-03-31', find('#visa_start_date').value
    click_button 'Back'
    assert_equal '2024-03-25', find('#visit_entry_date').value
    fill_in 'visit_entry_date', with: Date.new(2024, 4, 1)
    assert_selector '[data-entry-heading]', text: 'Entry date information'
    find('[data-visit-add-visa]').click
    assert_equal '2024-04-01', find('#visa_start_date').value
  end

  ['calendar', 'trips'].product([390, 1400]).each do |view, width|
    test "#{view} at #{width}px adds a visa and preserves the unsaved visit through validation and Back" do
      page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 844, deviceScaleFactor: 1, mobile: width == 390)
      page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled', enabled: width == 390, maxTouchPoints: 1)
      visa_user_login
      if view == 'calendar'
        visit '/en/my/days?year=2027&month=4&day=12'
        find('[data-date="2027-04-12"]').click
      else
        visit '/en/my/visits'
        find('[data-action="add-visit"]', match: :first).click
      end
      assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
      fill_in 'visit_entry_date', with: Date.new(2027, 4, 12)
      fill_in 'visit_exit_date', with: Date.new(2027, 4, 16)
      choose_visit_country('Germany')
      assert_selector '#entry-date-info', text: I18n.t('days.tooltip.outside_visa')
      page.execute_script("window.popupDocumentMarker = 'original'; window.originalVisitForm = document.querySelector('form[data-visit-form]')")
      find('[data-visit-add-visa]').click
      assert_selector '#visitModal form[data-inline-visa-form="true"]'
      assert_selector '#visa_start_date:focus'
      assert_equal '2027-04-12', find('#visa_start_date').value
      fill_in 'visa_end_date', with: Date.new(2027, 1, 16)
      click_button 'Save'
      assert_selector '#visitModal .alert-danger'
      assert_selector '#visa_start_date:focus'
      assert_no_selector '#saveVisitButton[disabled]'
      click_button 'Back'
      assert_selector '#visitModal.show form[data-visit-form]'
      assert_equal '2027-04-12', find('#visit_entry_date').value
      assert_equal '2027-04-16', find('#visit_exit_date').value
      assert_equal 'DE', find('#visit_country_code', visible: :all).value
      assert page.evaluate_script("window.originalVisitForm === document.querySelector('form[data-visit-form]')")
      find('[data-visit-add-visa]').click
      assert_selector '#visitModal form[data-inline-visa-form="true"]'
      assert_difference('Visa.count', 1) do
        assert_no_difference('Visit.count') do
          click_button 'Save'
          assert_selector '#visitModal.show form[data-visit-form]'
          assert_selector '#entry-date-info', text: I18n.t('days.tooltip.valid_visa')
        end
      end
      assert_equal 'original', page.evaluate_script('window.popupDocumentMarker')
      assert_equal '2027-04-16', find('#visit_exit_date').value
      assert_no_selector '[data-visit-add-visa]'
      assert page.evaluate_script("window.originalVisitForm === document.querySelector('form[data-visit-form]')")
      assert_difference('Visit.count', 1) do
        click_button 'Save'
        assert_no_selector '#visitModal.show', wait: 10
      end
    ensure
      page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
      page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled', enabled: false)
      page.current_window.resize_to(1400, 1000)
    end
  end

  test 'a cancelled visa load cannot replace the restored visit draft' do
    original_new = VisasController.instance_method(:new)
    VisasController.define_method(:new) do
      sleep 1 if request.format.json?
      original_new.bind_call(self)
    end
    visa_user_login
    visit '/en/my/days?year=2027&month=4&day=12'
    find('[data-date="2027-04-12"]').click
    assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
    choose_visit_country('Germany')
    find('[data-visit-add-visa]').click
    assert_selector '#calendar-visit-form', text: I18n.t('days.loading')
    click_button 'Back'
    assert_selector '#visitModal.show form[data-visit-form]'
    fill_in 'visit_exit_date', with: Date.new(2027, 4, 16)
    assert_equal 'DE', find('#visit_country_code', visible: :all).value
    assert_no_selector 'form[data-inline-visa-form]'
  ensure
    VisasController.define_method(:new, original_new) if original_new
  end

  [false, true].each do |cancel_load|
    test "a late visa save preserves a newer visa load, with Back #{cancel_load}" do
      original_new = VisasController.instance_method(:new)
      release_form = Queue.new
      form_requests = 0
      VisasController.define_method(:new) do
        original_new.bind_call(self)
        if request.format.json?
          form_requests += 1
          release_form.pop if form_requests == 2
        end
      end
      with_delayed_visa_save do |release_save|
        visa_user_login
        visit '/en/my/days?year=2027&month=4&day=12'
        find('[data-date="2027-04-12"]').click
        assert_selector 'form[data-visit-form-initialized="true"]'
        choose_visit_country('Germany')
        find('[data-visit-add-visa]').click
        assert_selector 'form[data-inline-visa-form="true"]'
        before = Visa.count
        click_button 'Save'
        assert_selector '#saveVisitButton[disabled]'
        click_button 'Back'
        assert_selector 'form[data-visit-form]'
        find('[data-visit-add-visa]').click
        assert_selector '#calendar-visit-form', text: I18n.t('days.loading')
        release_save << true
        assert_selector '#calendar-feedback', text: I18n.t('days.saved'), wait: 10
        if cancel_load
          click_button 'Back'
        else
          release_form << true
          assert_selector 'form[data-inline-visa-form="true"]'
          assert_no_selector '#calendar-day-info'
          click_button 'Back'
        end
        assert_no_selector '#calendar-day-info'
        assert_selector '#entry-date-info', text: I18n.t('days.tooltip.valid_visa'), wait: 10
        assert_no_selector '[data-visit-add-visa]'
        assert_equal 'DE', find('#visit_country_code', visible: :all).value
        assert_equal before + 1, Visa.count
      end
    ensure
      release_form << true if release_form
      VisasController.define_method(:new, original_new) if original_new
    end
  end

  [:closed, :open, :loading].each do |next_dialog|
    test "Trips refreshes after a late visa save with the next dialog #{next_dialog}" do
      original_new = release_load = nil
      with_delayed_visa_save do |release_save|
        visa_user_login
        page.execute_script('window.tripsDocumentBeforeSave = true')
        find('[data-action="add-visit"]').click
        assert_selector 'form[data-visit-form-initialized="true"]'
        fill_in 'visit_entry_date', with: Date.new(2027, 4, 12)
        fill_in 'visit_exit_date', with: Date.new(2027, 4, 16)
        choose_visit_country('Germany')
        find('[data-visit-add-visa]').click
        assert_selector 'form[data-inline-visa-form="true"]'
        before = Visa.count
        click_button 'Save'
        assert_selector '#saveVisitButton[disabled]'
        click_button 'Back'
        assert_selector 'form[data-visit-form]'
        within('#visitModal') { click_button 'Cancel' }
        assert_no_selector '.modal-backdrop'

        if next_dialog == :loading
          original_new = VisitsController.instance_method(:new)
          load_started = Queue.new
          release_load = Queue.new
          VisitsController.define_method(:new) do
            load_started << true
            release_load.pop
            original_new.bind_call(self)
          end
        end
        if next_dialog != :closed
          find('[data-action="add-visit"]').click
        end
        Timeout.timeout(10) { load_started.pop } if next_dialog == :loading
        if next_dialog == :open
          assert_selector '#visitModal.show form[data-visit-form-initialized="true"]'
          fill_in 'visit_exit_date', with: Date.new(2027, 4, 20)
          page.execute_script("window.newerVisitForm = document.querySelector('#visitModal form')")
        end
        release_save << true
        if next_dialog != :closed
          release_load << true if next_dialog == :loading
          assert_selector '#visitModal.show'
          if next_dialog == :open
            assert_equal '2027-04-20', find('#visit_exit_date').value
            assert page.evaluate_script("window.newerVisitForm === document.querySelector('#visitModal form')")
          end
          within('#visitModal') { click_button 'Cancel' }
        end
        Timeout.timeout(10) { sleep 0.05 while page.evaluate_script('Boolean(window.tripsDocumentBeforeSave)') }
        assert_equal before + 1, Visa.count
        assert_current_path private_visits_path(locale: :en)
      end
    ensure
      release_load << true if release_load
      VisitsController.define_method(:new, original_new) if original_new
    end
  end

  test 'Visas waits for a dismissed visa save before refreshing after another visa save' do
    with_delayed_visa_save do |release_save|
      visa_user_login
      visit private_visas_path(locale: :en)
      initial_visa_rows = all('.edit-visa-link', visible: :all).length
      page.execute_script('window.visasDocumentBeforeSaves = true')

      find('[data-action="add-visa"]').click
      assert_selector '#visaModal.show form'
      within('#visaModal') do
        fill_in 'visa_start_date', with: Date.new(2027, 12, 31)
        fill_in 'visa_end_date', with: Date.new(2028, 1, 2)
        click_button 'Save'
        assert_selector '#saveVisaButton[disabled]'
        click_button 'Cancel'
      end
      assert_no_selector '.modal-backdrop'

      first('.edit-visa-link').click
      assert_selector '#visaModal.show form'
      assert page.evaluate_script('Boolean(window.visasDocumentBeforeSaves)')

      release_save << true
      within('#visaModal') { click_button 'Cancel' }
      # Avoid reading row elements from the outgoing document during navigation.
      Selenium::WebDriver::Wait.new(timeout: 10).until do
        page.evaluate_script("!window.visasDocumentBeforeSaves && document.readyState === 'complete'")
      end
      assert_selector '.edit-visa-link', count: initial_visa_rows + 1, visible: :all, wait: 10
      refute page.evaluate_script('Boolean(window.visasDocumentBeforeSaves)')
    end
  end

  test 'the latest Visas dialog cancels the previous form load' do
    original_new = VisasController.instance_method(:new)
    load_started = Queue.new
    release_load = Queue.new
    VisasController.define_method(:new) do
      load_started << true
      release_load.pop
      original_new.bind_call(self)
    end
    visa_user_login
    visit private_visas_path(locale: :en)
    page.execute_script(<<~JS)
      jQuery(document).on('ajaxComplete', function(event, xhr, options) {
        if (options.url.endsWith('/visas/new.json') && xhr.statusText === 'abort') {
          document.body.dataset.visaLoadAborted = 'true';
        }
      });
    JS
    find('[data-action="add-visa"]').click
    Timeout.timeout(10) { load_started.pop }
    first('.edit-visa-link').click

    assert_selector 'body[data-visa-load-aborted="true"]'
    release_load << true
    assert_selector '#visaModal.show form[data-inline-visa-form="true"]'
  ensure
    release_load << true if release_load
    VisasController.define_method(:new, original_new) if original_new
  end

  private

  def with_delayed_visa_save
    original_create = VisasController.instance_method(:create)
    release_save = Queue.new
    VisasController.define_method(:create) do
      original_create.bind_call(self)
      release_save.pop if request.format.json?
    end
    yield release_save
  ensure
    release_save << true if release_save
    VisasController.define_method(:create, original_create) if original_create
  end
end
