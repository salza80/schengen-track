require 'test_helper'

class PrivacyChoicesBrowserTest < JavascriptIntegrationTest
  [390, 1400].each do |width|
    test "optional services stay off until enabled and can be withdrawn at #{width}px" do
      browser = page.driver.browser
      browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: width, height: 900, deviceScaleFactor: 1, mobile: width == 390)
      browser.execute_cdp('Network.enable')
      browser.execute_cdp('Network.setBlockedURLs', urls: ['*googletagmanager.com/*', '*googlesyndication.com/*'])
      scripts = 'script[src*="googletagmanager.com"], script[src*="googlesyndication.com"]'
      visit '/en'
      assert_selector '[data-privacy-reject]'
      assert_no_selector scripts, visible: :all
      find('[data-privacy-reject]').click
      page.refresh
      assert_no_selector '#privacy-choices'
      assert_no_selector scripts, visible: :all
      assert_equal 'none', browser.manage.cookie_named('planner_services')[:value]
      find('footer [data-privacy-open]').click
      assert_unchecked_field 'allow-analytics'
      assert_unchecked_field 'allow-ads'
      check 'allow-analytics'
      check 'allow-ads'
      find('[data-privacy-save]').click
      assert_selector 'script[src*="googletagmanager.com"]', visible: :all
      assert_selector 'script[src*="googlesyndication.com"]', visible: :all
      assert_equal 'both', browser.manage.cookie_named('planner_services')[:value]
      page.execute_script(<<~JS)
        googlefc.showRevocationMessage = function() { document.body.dataset.revoked = 'true'; };
        googlefc.callbackQueue.forEach(function(item) { item.CONSENT_API_READY(); });
      JS
      find('footer [data-privacy-open]').click
      find('[data-privacy-partners]').click
      assert_selector 'body[data-revoked]'
      find('[data-privacy-reject]').click
      assert_no_selector scripts, visible: :all
      assert_equal 'none', browser.manage.cookie_named('planner_services')[:value]
      page.refresh
      assert_no_selector scripts, visible: :all
      visit '/en/privacy'
      assert_text '30 days'
      assert_selector 'a[href*="adsense/answer/9012903"]'
      find('main [data-privacy-open]').click
      assert_unchecked_field 'allow-analytics'
    ensure
      browser.execute_cdp('Network.setBlockedURLs', urls: [])
      browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
    end
  end
end
