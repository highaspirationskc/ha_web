require "test_helper"
require "capybara/selenium/driver"

# Backport of teamcapybara/capybara@0a1a87bbc: Chrome 158+ rejects the "*" origin Capybara 3.40.0 clears in reset!.
raise "Capybara #{Capybara::VERSION} ships the Chrome reset! fix; delete ChromeResetBackport" unless Capybara::VERSION == "3.40.0"

module ChromeResetBackport
  def reset!
    origin = Addressable::URI.parse(current_url)&.origin
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    execute_cdp("Network.clearBrowserCookies")
    return unless origin&.start_with?("http") && clear_all_storage?

    execute_cdp("Storage.clearDataForOrigin", origin: origin, storageTypes: "local_storage")
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeResetBackport)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]
end
