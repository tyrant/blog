# frozen_string_literal: true

# Everyone sees the redesign. The signed-in admin can still switch back to the
# classic site to compare, until the classic layout and views are deleted.
module RedesignPreview
  extend ActiveSupport::Concern

  COOKIE = :design

  included do
    helper_method :redesign?, :redesign_previewable?, :reading_settings
  end

  private

  def redesign?
    return @redesign if defined?(@redesign)

    @redesign = !(redesign_previewable? && cookies[COOKIE] == "classic")
  end

  # For pages only the redesign has: a 404 while the admin views the classic site.
  def require_redesign
    head :not_found unless redesign?
  end

  # Whether this visitor gets the classic/redesign switch.
  def redesign_previewable?
    admin_signed_in?
  end

  def reading_settings
    @reading_settings ||= ReadingSettings.from_cookie(cookies[ReadingSettings::COOKIE])
  end
end
