# Exercise real guest and signed-in sessions. Hold only delivery of the header
# response so the intermediate UI can be checked without timing-dependent sleeps.
module PlannerBrowserHelpers
  private

  def resume_guest
    guest = User.create!(guest: true, email: 'returning-guest@example.test', password: 'password123',
                         first_name: 'Returning', last_name: 'Guest', initial_passport: passport_categories(:passport_US))
    guest.people.first.visits.create!(country: countries(:Germany),
                                     entry_date: Date.new(2027, 4, 12), exit_date: Date.new(2027, 4, 16))
    visit calculation_link_path(guest.signed_id(purpose: :agent_calculation))
    click_button I18n.t('calculation_claim.confirm', locale: :en)
    assert_current_path private_days_path(locale: :en), ignore_query: true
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
end
