require 'capybara/selenium/driver_specializations/chrome_driver'

# Capybara 3.40 sends a wildcard origin that Chrome 158 rejects.
# Remove after upgrading to a release containing teamcapybara/capybara#2868.
module ChromeSessionReset
  def reset!
    return unless @browser

    @reset_origin = Addressable::URI.parse(current_url)&.origin
    super
  ensure
    @reset_origin = nil
  end

  private

  def execute_cdp(command, params = {})
    return super unless command == 'Storage.clearDataForOrigin' && params[:origin] == '*'

    super('Network.clearBrowserCookies')
    return unless params[:storageTypes].include?('local_storage') && @reset_origin&.start_with?('http://', 'https://')

    super(command, origin: @reset_origin, storageTypes: 'local_storage')
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeSessionReset)
