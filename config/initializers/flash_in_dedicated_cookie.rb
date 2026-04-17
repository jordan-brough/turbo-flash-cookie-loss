# Store flash in its own encrypted cookie instead of inside the Rails session
# cookie.
#
# Rack rewrites the session cookie on (almost) every response. When a form POST
# that sets `flash[:notice]` happens to be in flight alongside other requests
# (e.g. lazy turbo-frame fetches), the other responses' `Set-Cookie: _session`
# headers can land in the browser after the form POST's `Set-Cookie: _session`
# but before the redirect-follow GET goes out — clobbering the freshly-set
# flash before it can be delivered.
#
# Moving flash into its own cookie makes the flash cookie write-only-when-used:
# concurrent responses that don't actually have flash work to do never emit a
# `Set-Cookie: _flash` header at all, so they can't clobber it. The cookie is
# only written when flash is set, and only deleted when it's been consumed.
#
# Disabled by default so the bug is reproducible out of the box. Enable with
# `FLASH_IN_DEDICATED_COOKIE=1 bin/dev` to see the fix in action.
return unless ENV["FLASH_IN_DEDICATED_COOKIE"] == "1"

# Force-load Rails' Flash so its RequestMethods is prepended onto
# ActionDispatch::Request *before* our override — we want to be in front of it.
require "action_dispatch/middleware/flash"

module FlashInDedicatedCookie
  FLASH_COOKIE = "_flash"

  def flash
    existing = flash_hash
    return existing if existing

    self.flash = ActionDispatch::Flash::FlashHash.from_session_value(
      cookie_jar.encrypted[FLASH_COOKIE],
    )
  end

  def commit_flash
    fh = flash_hash
    return unless fh

    had_incoming = cookies.key?(FLASH_COOKIE)

    if fh.present? && (value = fh.to_session_value)
      cookie_jar.encrypted[FLASH_COOKIE] = {
        value: value,
        path: "/",
        httponly: true,
        same_site: :lax,
        secure: Rails.env.production?,
      }
      self.flash = fh.dup
    elsif had_incoming
      cookie_jar.delete(FLASH_COOKIE, path: "/")
    end
  end
end

ActionDispatch::Request.prepend(FlashInDedicatedCookie)
