require "test_helper"
require "capybara/rails"
require "selenium-webdriver"

# The demo uses a mutex-based barrier inside PanelsController to force the race — while
# the barrier holds, those requests are parked in Puma threads. Capybara's default Puma
# boots with only a handful of threads, which deadlocks: every thread ends up blocked on
# the barrier and there's none left for the form POST that would release them. Give the
# test server plenty of headroom.
Capybara.server = :puma, { Silent: true, Threads: "0:32" }

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ]
end
