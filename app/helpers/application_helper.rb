# frozen_string_literal: true

module ApplicationHelper
  # Inline links to each Note in a blizzard group, labelled by post date (fallback "#n").
  def blizzard_note_links(notes)
    links = Array(notes).each_with_index.map do |note, index|
      parsed = Time.zone.parse(note["timestamp"].to_s) rescue nil
      label  = parsed ? parsed.strftime("%-d %b %Y") : "##{index + 1}"
      link_to(label, note["url"], target: "_blank", rel: "noopener")
    end
    safe_join(links, " · ")
  end

  # The Note-posting history of what a Blizzard repost suggestion points at: a
  # text group's or unattached note's entry notes, or a quotation's own notes.
  def blizzard_repost_notes(categorization_id: nil, uid: nil, quotation_id: nil)
    return Array(SubstackQuotation.find_by(id: quotation_id)&.notes) if quotation_id.present?
    return [] if uid.blank?

    target = categorization_id.present? ? Comfy::Cms::Categorization.find_by(id: categorization_id) : BlizzardScheduleConfig.instance
    Array(Array(target&.data&.dig("blizzard")).find { it["uid"] == uid }&.dig("notes"))
  end

  # A Blizzard repost kind (WeightedPicker::KINDS) as a button label.
  def blizzard_repost_kind_label(kind)
    { "text" => "Text group", "quotation" => "Quotation", "unattached" => "Unattached" }.fetch(kind.to_s)
  end

  # When a scheduled Note goes out, in Auckland time: "Sat 19 Dec, 1:00 pm".
  def blizzard_schedule_time(time)
    time.in_time_zone.strftime("%a %-d %b, %-l:%M %P")
  end

  # The next free slot for a suggestion of this kind, as a datetime-local
  # value. One SlotFinder per request, so Substack's schedule is read once.
  def blizzard_next_slot_value(kind)
    @blizzard_slot_finder ||= Substack::Blizzard::SlotFinder.new
    @blizzard_slot_finder.next_free(kind).strftime("%Y-%m-%dT%H:%M")
  end
end
