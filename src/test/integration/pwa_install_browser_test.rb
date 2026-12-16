require 'test_helper'

class PwaInstallBrowserTest < JavascriptIntegrationTest
  # Chrome may offer installation on localhost. Control prompt availability
  # without opening a native installation dialog on the test machine.
  def setup
    super
    @browser = page.driver.browser
    @original_size = page.current_window.size
    @script_id = @browser.execute_cdp('Page.addScriptToEvaluateOnNewDocument', source: <<~JS).fetch('identifier')
      window.addEventListener('beforeinstallprompt', event => {
        if (event.isTrusted) {
          event.preventDefault();
          event.stopImmediatePropagation();
        }
      });
    JS
  end

  def teardown
    @browser.execute_cdp('Page.removeScriptToEvaluateOnNewDocument', identifier: @script_id) if @script_id
  ensure
    page.current_window.resize_to(*@original_size) if @original_size
    super
  end

  test 'the header and homepage share a single native prompt and offer help after dismissal' do
    page.current_window.resize_to(1360, 900)
    visit '/en'
    assert_selector '[data-install-app]', count: 2
    offer_install('dismissed')
    find('.landing-actions [data-install-app]').click
    assert_equal 1, page.evaluate_script('window.promptCount')
    find('nav [data-install-app]').click
    assert_selector 'dialog[open]', text: 'Add to Home Screen'
    click_button 'Close'
    assert_no_selector 'dialog[open]'
    assert_equal 1, page.evaluate_script('window.promptCount')
    offer_install('accepted')
    find('nav [data-install-app]').click
    assert_no_selector '[data-install-app]'
    assert_equal 2, page.evaluate_script('window.promptCount')
  end

  test 'signed-in mobile users can get help in the menu and installation hides the action' do
    page.current_window.resize_to(720, 900)
    user_login
    find('.navbar-toggler').click
    find('#navbarContent.show [data-install-app]').click
    assert_selector 'dialog[open]', text: 'Install app'
    page.execute_script("window.dispatchEvent(new Event('appinstalled'))")
    assert_no_selector 'dialog[open]'
    assert_no_selector '[data-install-app]'
  end

  test 'a standalone launch hides both install actions' do
    script_id = @browser.execute_cdp('Page.addScriptToEvaluateOnNewDocument',
                                     source: "Object.defineProperty(navigator, 'standalone', { value: true })").fetch('identifier')
    visit '/en'
    assert_selector '.landing-actions a'
    assert_selector '[data-install-app]', visible: :hidden, count: 2
  ensure
    @browser.execute_cdp('Page.removeScriptToEvaluateOnNewDocument', identifier: script_id) if script_id
  end

  private

  def offer_install(outcome)
    page.execute_script(<<~JS, outcome)
      const event = new Event('beforeinstallprompt');
      event.prompt = () => { window.promptCount = (window.promptCount || 0) + 1; };
      event.userChoice = Promise.resolve({ outcome: arguments[0] });
      window.dispatchEvent(event);
    JS
  end
end
