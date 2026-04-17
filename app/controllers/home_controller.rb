class HomeController < ApplicationController
  def index
    # Touch the session so the browser has a session cookie set before the lazy
    # turbo frames fire. (In a typical Rails app this happens organically — Devise
    # stores the current user, the CSRF middleware writes a token, etc.) Without
    # an existing session cookie there's nothing to clobber and the bug can't
    # manifest.
    session[:visits] ||= 0
    session[:visits] += 1

    # Re-arm the panel barrier on each visit so the demo is repeatable: clicking
    # "Send another" → "Start panels" → "Send message" again starts a fresh cycle.
    PanelsController.reset!

    @panel_count = ENV.fetch("PANEL_COUNT", 5).to_i

    # Reflects whether `config/initializers/flash_in_dedicated_cookie.rb`
    # actually loaded — checking the prepend rather than the env var so the
    # view tells the truth about the running process.
    @fix_active = defined?(FlashInDedicatedCookie) &&
      ActionDispatch::Request.include?(FlashInDedicatedCookie)
  end

  # Redirect target for the form. A separate page so the verdict ("flash present?")
  # is only checked after the form-submit cycle is complete, not on initial page
  # load when no flash is expected.
  def confirmation
  end
end
