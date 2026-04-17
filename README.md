# Turbo flash cookie-loss demo

Reproduces a flash-message-loss bug that affects any Rails app using Turbo Drive
forms, the `CookieStore` session store, and async-loaded content (lazy turbo
frames, fetch widgets, periodic XHRs, anything that hits the server while the
user is on the page).

The user submits a form, the controller sets `flash[:notice]`, redirects — and
the redirected-to page renders **without the flash**. No error, no warning, no
hint in the logs.

This repo is a tiny Rails 8.1 app whose system test
(`test/system/flash_survives_form_submit_test.rb`) reproduces it deterministically.

## TL;DR — what's happening

Rack's session middleware writes the `_session_id` cookie back to the browser on
every request that *loads* the session, even when the request only **reads** it
(CSRF check, `current_user` lookup, etc). When two requests are in flight
concurrently — a flash-setting form POST and any read-only async request — their
`Set-Cookie` headers race in the browser:

1. Lazy turbo frame fires `GET /panels/0`. Server reads session, doesn't modify
   it, response is in flight.
2. User submits the form. Server sets `flash[:notice]`, returns 303 +
   `Set-Cookie: _session_id=<session WITH flash>`.
3. Browser applies the form's Set-Cookie. Cookie now has the flash. ✓
4. The panel response arrives. Its Set-Cookie carries the session **as it was
   before step 2** — Rack rewrote the cookie even though that handler didn't
   change anything. Browser applies it, overwriting step 3's cookie. ✗
5. Browser follows the 303 with the now-stale cookie. Server reads no flash,
   renders the page without the notice.

The flash never actually leaves the server's session storage — the loss is
purely at the browser cookie layer, where step 4's stale `Set-Cookie` clobbers
step 3's fresh one.

## Reproducing

```bash
bundle install
bin/rails db:prepare
bin/rails test:system
```

Expected output:

```
F

Failure:
FlashSurvivesFormSubmitTest#test_flash_notice_is_visible_after_Turbo_form_submission_and_redirect
expected to find css "#flash-notice" but there were no matches
```

The test reproduces the race with 5 lazy panels (the default — see `HomeController#index`).

Enabling the fix causes the test to pass:
```bash
FLASH_IN_DEDICATED_COOKIE=1 bin/rails test:system
```

You can also run `bin/dev` and reproduce in a browser:
<img height="500" src="https://github.com/user-attachments/assets/5e89b96b-9463-44fc-a9e6-4367cb9e85f7" />

For a deterministic race we use a mutex inside `PanelsController` so the panel
responses go onto the wire at exactly the same instant as the form-POST 303.

## The fix

Move flash out of the session cookie and into its own cookie. The flash
cookie is only written when flash is actually set, so concurrent responses
with nothing to say never emit a `Set-Cookie` for it — nothing to clobber.

The fix ships as an opt-in initializer,
`config/initializers/flash_in_dedicated_cookie.rb`, gated on an env var so
the bug is still reproducible by default. Enable with:

```bash
FLASH_IN_DEDICATED_COOKIE=1 bin/dev
```

Visit `/` and the page shows whether the fix is **ACTIVE** or **INACTIVE**.

## Files of interest

| Path | What it does |
|------|--------------|
| `app/controllers/messages_controller.rb` | The form's POST handler. Sets `flash[:notice]`, redirects. Releases the panel barrier the instant before the 303 goes out, to deterministically time the race. |
| `app/controllers/panels_controller.rb` | The lazy-frame endpoint. Reads `session[:probe]` (simulating CSRF / `current_user` access), then blocks on a barrier until the form POST releases it. |
| `app/controllers/home_controller.rb` | Renders the form and N lazy `<turbo-frame>`s. Touches the session so the browser has a session cookie before the panels fire (a precondition for the race). |
| `app/views/home/index.html.erb` | The form (a stock `form_with` + `turbo-action: "advance"`) and the lazy frames. |
| `config/initializers/flash_in_dedicated_cookie.rb` | The fix: moves flash into its own write-only-when-used cookie. Opt-in via `FLASH_IN_DEDICATED_COOKIE=1`. |
| `test/system/flash_survives_form_submit_test.rb` | The system test. Visit, click "Start panels", click "Send message", assert flash. |

## Not the same as turbo-rails#699

[turbo-rails#699](https://github.com/hotwired/turbo-rails/pull/699) (reverted in
v2.0.13) addressed a related-looking flash-loss case where a `<turbo-frame>`
*request* server-side **consumed** the flash before the user navigated to the
redirect target.

This bug is different: server-side flash storage is fine. The loss is at the
**browser cookie layer**, where a concurrent read-only response writes a stale
session cookie back and clobbers the freshly-set flash cookie before the
redirect-follow GET reads it. Even if the frame request never reads the flash
on the server, its Set-Cookie can still overwrite the one carrying the flash.
