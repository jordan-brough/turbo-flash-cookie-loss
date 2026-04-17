class PanelsController < ApplicationController
  # A lazy-loaded turbo frame endpoint. Stands in for any read-only request that
  # the browser makes asynchronously while the user is on the page — billing
  # history, a sidebar widget, a status badge, etc.
  #
  # This handler *reads* the session (Rails loads it because controllers always
  # have session access available — for CSRF, current_user, etc.) but never
  # *modifies* it. That's the key precondition for the bug: Rack's session
  # middleware writes the session cookie back regardless, even though the
  # handler changed nothing.
  #
  # In production the response delay is organic (slow DB queries, external API
  # calls, CI resource contention). For deterministic reproduction in this demo,
  # panels block on a barrier until MessagesController#create signals release.
  # That guarantees the stale Set-Cookie from the panel response arrives at the
  # browser in the tiny window between the form-POST response landing and the
  # browser sending the redirect-follow-up GET.
  @barrier = Mutex.new
  @released_cv = ConditionVariable.new
  @released = false

  class << self
    attr_reader :barrier, :released_cv

    def release_all!
      barrier.synchronize do
        @released = true
        released_cv.broadcast
      end
    end

    def reset!
      barrier.synchronize { @released = false }
    end

    def released? = @released
  end

  # How long a panel will block waiting for MessagesController#create to release
  # it before giving up and responding anyway. Tests release the barrier in
  # milliseconds, so this only matters in dev: if the user clicks "Start panels"
  # but never clicks "Send message", the panels still finish loading after this
  # timeout (so the page isn't hung).
  RELEASE_TIMEOUT_SECONDS = 10

  def show
    # Trigger session load — equivalent to anything that touches the session in
    # a typical request (current_user lookup, CSRF token storage, etc).
    session[:probe]

    deadline = Time.now + RELEASE_TIMEOUT_SECONDS
    self.class.barrier.synchronize do
      while !self.class.released? && (remaining = deadline - Time.now) > 0
        self.class.released_cv.wait(self.class.barrier, remaining)
      end
    end

    render plain: "panel #{params[:id]} done"
  end
end
