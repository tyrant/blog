# frozen_string_literal: true

# A Substack publication posts sync to: the main one, Sexyverse Advice
# (SubstackSyncConfig), or another (SubstackPublication). Each has an address, a
# subtitle template and a footer template, and records a post's copy there as a
# categorization labelled category_label. Each also says whether its posts carry
# quotations, whether they're always free, and which Section a post files into.
# Comfy::Blog::Post#substack_destination picks a post's.
module SubstackDestination
  extend ActiveSupport::Concern

  included do
    # nil is allowed so a row can be created empty; a set footer must be a JSON
    # array of ProseMirror blocks.
    validate :footer_json_is_array

    # Tidy the subtitle variables JSON on save: sort each array's entries
    # alphabetically and pretty-print (one entry per line). Invalid JSON is left
    # untouched for the author to fix.
    before_save :normalize_subtitle_variables_json
  end

  # The subtitle for a post: the subtitle template, rendered with a random pick
  # per {{ variable }} from subtitle_variables. (The post arg is kept for the
  # caller's sake: the subtitle doesn't vary by post.)
  def subtitle_for(_post)
    Substack::SubtitleTemplate.render(subtitle.to_s, subtitle_variables)
  end

  # The subtitle template variables ({ "var" => ["a", "b"] }) parsed from the JSON
  # textarea; empty hash when unset or unparseable (the author keeps it consistent).
  def subtitle_variables
    return {} if subtitle_variables_json.blank?

    parsed = JSON.parse(subtitle_variables_json)
    parsed.is_a?(Hash) ? parsed : {}
  rescue JSON::ParserError
    {}
  end

  # Substack's editor for a draft/post — where a manual Update/Publish happens.
  def draft_editor_url(draft_id)
    "https://#{publication_host}/publish/post/#{draft_id}"
  end

  # The footer edited as pretty JSON text in the admin form.
  def footer_json_text
    JSON.pretty_generate(footer_json || [])
  end

  def footer_json_text=(value)
    @footer_json_text_invalid = false
    self.footer_json = JSON.parse(value.to_s)
  rescue JSON::ParserError
    @footer_json_text_invalid = true
  end

  private

  def footer_json_is_array
    if @footer_json_text_invalid
      errors.add(:footer_json, "must be valid JSON")
    elsif !footer_json.nil? && !footer_json.is_a?(Array)
      errors.add(:footer_json, "must be a JSON array of blocks")
    end
  end

  def normalize_subtitle_variables_json
    return if subtitle_variables_json.blank?

    parsed = JSON.parse(subtitle_variables_json)
    return unless parsed.is_a?(Hash)

    sorted = parsed.transform_values do |value|
      value.is_a?(Array) ? value.sort_by { |entry| entry.to_s.downcase } : value
    end
    self.subtitle_variables_json = JSON.pretty_generate(sorted)
  rescue JSON::ParserError
    nil # leave invalid JSON exactly as entered
  end
end
