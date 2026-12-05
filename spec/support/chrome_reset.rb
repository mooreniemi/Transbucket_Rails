require 'capybara/selenium/driver_specializations/chrome_driver'

# Capybara 3.40's Chrome-specific reset sends origin='*' to CDP, rejected by
# recent Chrome. Use its normal Selenium reset, which clears actual origins
# and cookies, rather than skipping cleanup between examples.
module Capybara::Selenium::Driver::ChromeDriver
  def reset!
    Capybara::Selenium::Driver.instance_method(:reset!).bind(self).call
  end
end
