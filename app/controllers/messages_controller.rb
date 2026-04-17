class MessagesController < ApplicationController
  # The form submits here. A textbook flash + redirect.
  def create
    flash[:notice] = "Message received!"

    # Release the in-flight panel requests RIGHT NOW, so their responses go onto the
    # network alongside (or just behind) our 303 — that's the arrangement that exposes
    # the cookie race in the browser's network stack. In production this kind of
    # overlap happens organically; we trigger it deterministically here.
    PanelsController.release_all!

    redirect_to confirmation_path
  end
end
