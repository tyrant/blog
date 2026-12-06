# frozen_string_literal: true

# The Aa panel: theme, text size, font, comfort switches and NSFW handling.
# The reading-settings Stimulus controller on <body> drives it.
class ReadingSettingsComponent < ViewComponent::Base
  NSFW_MODES = { "hide" => "Hide", "blur" => "Blur", "show" => "Show" }.freeze

  def initialize(settings:, nsfw_mode:)
    @settings = settings
    @nsfw_mode = nsfw_mode
  end

  attr_reader :settings, :nsfw_mode
end
