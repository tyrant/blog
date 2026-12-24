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

    # Refuse subtitle variables that would leave gaps (subtitle_variable_problems).
    # Checked only when the subtitle or its variables change, so a value stored
    # before this check can't block unrelated saves, such as a session check;
    # the syncers refuse to use one instead (ensure_subtitle_variables!).
    validate :subtitle_variables_usable,
             if: -> { will_save_change_to_subtitle? || will_save_change_to_subtitle_variables_json? }

    # Tidy the subtitle variables JSON on save: sort each array's entries
    # alphabetically and pretty-print (one entry per line).
    before_save :normalize_subtitle_variables_json
  end

  # The subtitle for a post: the subtitle template, rendered with a random pick
  # per {{ variable }} from subtitle_variables. (The post arg is kept for the
  # caller's sake: the subtitle doesn't vary by post.) Raises rather than
  # render one with gaps; see ensure_subtitle_variables!.
  def subtitle_for(_post)
    ensure_subtitle_variables!
    Substack::SubtitleTemplate.render(subtitle.to_s, subtitle_variables)
  end

  # Raises SubtitleTemplate::MissingVariables, saying what's wrong, if the
  # subtitle variables have problems (subtitle_variable_problems). The syncers
  # call it before writing anything to Substack, so a broken value stops the
  # sync, instead of going out as raw {{ tokens }} and blank words.
  def ensure_subtitle_variables!
    problems = subtitle_variable_problems
    return if problems.empty?

    raise Substack::SubtitleTemplate::MissingVariables,
          "#{name}'s subtitle variables #{problems.to_sentence}. Fix them in its Substack settings."
  end

  # What's wrong with the subtitle variables, each phrased to follow "Subtitle
  # variables": they aren't valid JSON, or they lack values for a {{ variable }}
  # the subtitle uses or, where posts carry quotations, for the quotations'
  # wording (Blizzard::QuotationNote::WORDING_NEEDS). [] when nothing is.
  def subtitle_variable_problems
    error = subtitle_variables_json_error
    return [error] if error

    variables = subtitle_variables
    problems = Substack::SubtitleTemplate.missing_variables(subtitle, variables).map do |key|
      "have no “#{key}” values for the subtitle’s {{ #{key} }}"
    end
    problems.concat(Substack::Blizzard::QuotationNote.wording_problems(variables)) if quotations?
    problems
  end

  # The subtitle template variables ({ "var" => ["a", "b"] }) parsed from the JSON
  # textarea; empty hash when unset or unparseable (subtitle_variable_problems
  # says which).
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

  def subtitle_variables_usable
    subtitle_variable_problems.each { |problem| errors.add(:subtitle_variables_json, problem) }
  end

  # Why the variables JSON can't be read, or nil when it can (or is blank).
  # Leaves out the parser's "at line N column N": its line numbers run one
  # short past the first line (json 2.18), and the snippet it quotes is enough
  # to find the spot.
  def subtitle_variables_json_error
    return nil if subtitle_variables_json.blank?

    parsed = JSON.parse(subtitle_variables_json)
    return nil if parsed.is_a?(Hash)

    "must be a JSON object of lists, like {\"kin\": [\"aunt\", \"uncle\"]}"
  rescue JSON::ParserError => e
    "aren't valid JSON (#{e.message.sub(/ at line \d+ column \d+\z/, "")})"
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
