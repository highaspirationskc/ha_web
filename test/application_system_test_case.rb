require "test_helper"
require "capybara/selenium/driver"

# Backport of teamcapybara/capybara@0a1a87bbc: Chrome 158+ rejects the "*" origin Capybara 3.40.0 clears in reset!.
raise "Capybara #{Capybara::VERSION} ships the Chrome reset! fix; delete ChromeResetBackport" unless Capybara::VERSION == "3.40.0"

module ChromeResetBackport
  def reset!
    return unless @browser

    switch_to_window(window_handles.first)
    window_handles.slice(1..).each { |win| close_window(win) }
    return Capybara::Selenium::Driver.instance_method(:reset!).bind_call(self) if chromedriver_version < 73

    timer = Capybara::Helpers.timer(expire_in: 10)
    begin
      origin = current_origin
      clear_storage unless uniform_storage_clear?
      @browser.navigate.to("about:blank")
      wait_for_empty_page(timer)
    rescue *unhandled_alert_errors
      accept_unhandled_reset_alert
      retry
    end

    clear_browser_data(origin)
  end

  private

  def clear_browser_data(origin)
    execute_cdp("Storage.clearDataForOrigin", origin: "*", storageTypes: storage_types_to_clear)
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    execute_cdp("Network.clearBrowserCookies")
    return unless origin && clear_all_storage?

    execute_cdp("Storage.clearDataForOrigin", origin: origin, storageTypes: "local_storage")
  end

  def current_origin
    origin = Addressable::URI.parse(current_url)&.origin
    origin if origin&.start_with?("http")
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeResetBackport)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]
end
