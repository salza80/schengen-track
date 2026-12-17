require 'test_helper'
require 'minitest/mock'

class PrivacyChoicesBrowserTest < JavascriptIntegrationTest
  test 'staging can manage consent without loading tags or enabling analytics events' do
    AppConfig.stub(:google_analytics_measurement_id, nil) { visit '/en' }
    simulate_google
    %w[GRANTED NOT_APPLICABLE].each do |status|
      signal(status)
      assert_nil measurement_header
      assert_no_selector 'script[src*="googletagmanager.com"]', visible: :all
    end
    open_privacy_choices
    assert_selector 'body[data-revoked]'
  end

  [390, 1400].each do |width|
    test "Google controls analytics and revocation without a second prompt at #{width}px" do
      browser = page.driver.browser
      browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 900, deviceScaleFactor: 1, mobile: width == 390)
      browser.execute_cdp('Network.enable')
      browser.execute_cdp('Network.setBlockedURLs', urls: ['*googletagmanager.com/*', '*googlesyndication.com/*'])
      analytics = 'script[src*="googletagmanager.com"]'
      AppConfig.stub(:google_analytics_measurement_id, 'G-E9CCZDHLJF') { visit '/en' }
      page.execute_script("window.dispatchEvent(new Event('mousemove'))")
      assert_selector 'script[src*="googlesyndication.com"]', visible: :all
      assert_no_selector '#privacy-choices', visible: :all
      assert_no_selector analytics, visible: :all
      simulate_google
      assert_nil measurement_header
      %w[UNKNOWN NOT_CONFIGURED DENIED].each do |status|
        signal(status)
        assert_nil measurement_header
        assert_no_selector analytics, visible: :all
      end
      page.execute_script("googlefc.getGoogleConsentModeValues = () => { throw new Error('unavailable'); }")
      assert_nil measurement_header
      signal('GRANTED')
      signal('GRANTED')
      assert_selector analytics, visible: :all, count: 1
      assert_equal '1', measurement_header
      assert_nil measurement_header('https://example.org/')
      open_privacy_choices
      assert_selector 'body[data-revoked]'
      assert_nil measurement_header
      signal('DENIED')
      assert page.evaluate_script("window['ga-disable-G-E9CCZDHLJF']")
      assert_nil measurement_header
      AppConfig.stub(:google_analytics_measurement_id, 'G-E9CCZDHLJF') { page.refresh }
      simulate_google
      signal('DENIED')
      assert_no_selector analytics, visible: :all
      signal('NOT_APPLICABLE')
      assert_selector analytics, visible: :all, count: 1
      refute_includes browser.manage.all_cookies.map { |cookie| cookie[:name] }, 'planner_services'
      visit '/en/privacy'
      assert_text '30 days'
      assert_selector 'a[href*="adsense/answer/9012903"]'
      assert_no_selector 'main a[href$="#privacy-settings"]', visible: :all
      assert_selector 'main a[href="https://policies.google.com/technologies/partner-sites"]'
      assert_no_selector 'footer [data-privacy-open]'
      assert_no_selector 'script[src*="googlesyndication.com"]', visible: :all
    ensure
      browser.execute_cdp('Network.setBlockedURLs', urls: [])
      browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
    end
  end

  private

  def open_privacy_choices
    button = find('footer [data-privacy-open]')
    page.execute_script("arguments[0].scrollIntoView({block: 'center', behavior: 'instant'})", button)
    button.click
  end

  def simulate_google
    page.execute_script(<<~JS)
      googlefc.ConsentModePurposeStatusEnum = {};
      ['UNKNOWN','GRANTED','DENIED','NOT_CONFIGURED','NOT_APPLICABLE'].forEach(function(key, i) {
        googlefc.ConsentModePurposeStatusEnum['CONSENT_MODE_PURPOSE_STATUS_' + key] = i;
      });
      googlefc.showRevocationMessage = function() { document.body.dataset.revoked = 'true'; };
      googlefc.callbackQueue.forEach(function(item) { if (item.CONSENT_API_READY) item.CONSENT_API_READY(); });
      jQuery.ajaxTransport('+*', function() {
        return { send: function(headers, done) {
          window.sentHeaders = headers;
          done(204, 'ok');
        }, abort: function() {} };
      });
    JS
  end

  def signal(status)
    page.execute_script(<<~JS, status)
      const value = googlefc.ConsentModePurposeStatusEnum['CONSENT_MODE_PURPOSE_STATUS_' + arguments[0]];
      googlefc.getGoogleConsentModeValues = () => ({analyticsStoragePurposeConsentStatus: value});
      googlefc.callbackQueue.forEach(function(item) { if (item.CONSENT_MODE_DATA_READY) item.CONSENT_MODE_DATA_READY(); });
    JS
  end

  def measurement_header(url = '/en/visits')
    page.execute_script("jQuery.ajax({url: arguments[0], type: 'POST'})", url)
    page.evaluate_script("window.sentHeaders['X-Analytics-Allowed'] || null")
  end
end
