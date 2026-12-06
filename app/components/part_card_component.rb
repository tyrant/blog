# frozen_string_literal: true

# One part of the series as a card: cover, status, title, pitch and the next
# step for a reader (read the free one, find out more, or hear when it's out).
class PartCardComponent < ViewComponent::Base
  with_collection_parameter :part

  def initialize(part:)
    @part = part
  end

  attr_reader :part

  def action
    if part.coming?
      ["Get notified", SiteLinks.substack_subscribe, "ghost"]
    elsif part.free?
      ["Read it free", landing_index_path, "alt"]
    else
      ["Find out more", helpers.public_send(part.route), nil]
    end
  end
end
