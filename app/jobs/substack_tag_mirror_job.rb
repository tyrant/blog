# frozen_string_literal: true

# Adds a tag to a post on Substack, or removes it (see Substack::TagMirror).
# Best-effort: an API error is logged, not raised.
class SubstackTagMirrorJob < ApplicationJob
  CHANGES = %w[add_tag remove_tag].freeze

  # In order, so adding then removing a tag can't end with it added.
  limits_concurrency to: 1, key: ->(_change, post_id, tag_id) { "substack_tag_#{post_id}_#{tag_id}" }

  queue_as :default

  def perform(change, post_id, tag_id)
    raise ArgumentError, "Unknown tag change: #{change}" unless CHANGES.include?(change)

    Substack::Client.new.public_send(change, post_id, tag_id)
  rescue Substack::Client::Error => e
    Rails.logger.warn("[SubstackTagMirrorJob] #{e.class}: #{e.message}")
  end
end
