# frozen_string_literal: true

# Ends the free part of a paid post. A paid post is paid on every platform it's
# published to, and paying on any one unlocks it there, so each platform the
# post has a copy on gets an equal button.
class PaidPostBoxComponent < ViewComponent::Base
  NOTES = {
    "Substack" => "Paid subscription to Sexyverse Advice",
    "Patreon" => "Any paid tier",
    "Medium" => "Medium membership"
  }.freeze

  def initialize(post:)
    @post = post
  end

  def options
    @options ||= helpers.post_copies(@post).map { |platform, url| [platform, url, NOTES[platform]] }
  end
end
