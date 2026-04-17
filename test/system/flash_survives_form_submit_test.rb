require "application_system_test_case"

# Reproduces a flash-message loss that occurs after a Turbo form submission +
# redirect when the page also has any concurrent in-flight async request (lazy
# turbo frame, fetch, XHR, etc.) whose handler reads the session but doesn't
# modify it.
#
# === SYMPTOM ===
# The user clicks "Send message", the server sets `flash[:notice]`, redirects,
# and the redirect target renders — but the flash silently disappears. No error,
# no warning, no clue in the logs.
#
# === MECHANISM ===
# Rack's session middleware writes the session cookie back on every request that
# loads the session, *even when the handler only reads it* (think: CSRF token
# check, current_user lookup). That produces a cookie-overwrite race:
#
#   1. Page load fires an async, read-only request — here, a lazy <turbo-frame>.
#      The server reads the session, doesn't modify it, and starts responding.
#
#   2. Meanwhile, the user submits a form. The server sets `flash[:notice]` and
#      returns 303 with `Set-Cookie: <session WITH flash>`.
#
#   3. Browser applies the form response's Set-Cookie. Cookie now has the flash.
#
#   4. The async response from step 1 arrives. Its Set-Cookie carries the
#      session AS IT WAS BEFORE STEP 2 — Rack rewrote the cookie even though
#      that handler never modified anything. Browser applies it, overwriting
#      step 3's cookie.
#
#   5. The browser follows the 303 with the now-stale cookie. The server reads
#      no flash from session, renders the page without the notice.
#
# === RELIABLE REPRODUCTION ===
# In production / CI the race bites under load. The demo gives the user explicit
# control over the order of events via two buttons. "Start panels" kicks off
# the lazy turbo-frame fetches (which then block on a server-side barrier).
# "Send message" submits the form, which releases the barrier the instant
# before responding — so the panel responses (with their stale Set-Cookies)
# hit the browser right alongside the form-POST 303.
class FlashSurvivesFormSubmitTest < ApplicationSystemTestCase
  teardown { PanelsController.release_all! } # unblock any stragglers between tests

  test "flash notice is visible after Turbo form submission and redirect" do
    visit root_path

    # Kick off the lazy panel fetches. They block server-side until the form
    # POST releases them.
    click_on "Start panels"

    # Submit the form. MessagesController#create sets flash, releases the
    # panels (whose responses go onto the wire alongside this 303), and
    # redirects.
    click_on "Send message"

    assert_selector "#flash-notice", text: "Message received!"
  end
end
