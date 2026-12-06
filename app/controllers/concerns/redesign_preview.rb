# frozen_string_literal: true

# The redesign is built behind an admin-only preview: the signed-in admin sees
# it (unless they switch back to classic); everyone else sees the classic site
# until the whole thing is switched over at once.
module RedesignPreview
  extend ActiveSupport::Concern

  COOKIE = :design

  included do
    helper_method :redesign?, :redesign_previewable?, :reading_settings
  end

  private

  def redesign?
    return @redesign if defined?(@redesign)

    @redesign = redesign_previewable? && cookies[COOKIE] != "classic"
  end

  def redesign_previewable?
    admin_signed_in?
  end

  def reading_settings
    @reading_settings ||= ReadingSettings.from_cookie(cookies[ReadingSettings::COOKIE])
  end
end
