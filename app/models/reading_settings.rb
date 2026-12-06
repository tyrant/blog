# frozen_string_literal: true

# A reader's display preferences from the reading-settings panel. They live in
# one cookie so the server can render each page already styled, with no flash
# of the wrong theme or text size.
class ReadingSettings
  COOKIE = "reading_settings"
  THEMES = { "light" => "Light", "dark" => "Dark", "auto" => "Match device" }.freeze
  FONTS = { "site" => "Site font", "easy" => "Easy-read", "hyper" => "Hyperlegible" }.freeze
  FLAGS = {
    "roomy" => "Roomier line spacing",
    "contrast" => "High contrast",
    "still" => "Reduce motion",
    "underline" => "Underline every link"
  }.freeze
  SCALES = (0.9..1.5)
  DEFAULT_SCALE = 1.0

  attr_reader :theme, :font, :scale, :flags

  def self.from_cookie(raw)
    data = JSON.parse(raw.to_s)
    return new unless data.is_a?(Hash)

    new(**data.slice("theme", "font", "scale", "flags").transform_keys(&:to_sym))
  rescue JSON::ParserError
    new
  end

  def initialize(theme: "auto", font: "site", scale: DEFAULT_SCALE, flags: [])
    @theme = THEMES.key?(theme) ? theme : "auto"
    @font = FONTS.key?(font) ? font : "site"
    @scale = (Float(scale, exception: false) || DEFAULT_SCALE).clamp(SCALES.min, SCALES.max).round(1)
    @flags = Array(flags).map(&:to_s) & FLAGS.keys
  end

  def flag?(name)
    flags.include?(name)
  end

  # Dark for "auto" is added in the browser, which knows the device setting.
  def html_classes
    ["redesign", ("dark" if theme == "dark"), ("rs-font-#{font}" unless font == "site"),
     *flags.map { "rs-#{_1}" }].compact
  end

  def html_style
    "--rs-scale: #{scale}"
  end
end
