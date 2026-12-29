# frozen_string_literal: true

# Adds a tag to a post's Substack copy, or removes it (see Substack::TagMirror).
# Best-effort: an API error is logged, not raised; the post's next sync adds any
# tag still missing.
class SubstackTagMirrorJob < ApplicationJob
  CHANGES = %w[add remove].freeze

  # One at a time and in order, so adding then removing a tag can't end with it
  # added, and two posts can't both create the same new tag.
  limits_concurrency to: 1, key: "substack_tags"

  queue_as :default

  def perform(change, post_id, tag_id)
    raise ArgumentError, "Unknown tag change: #{change}" unless CHANGES.include?(change)

    post = Comfy::Blog::Post.find_by(id: post_id)
    tag = Tag.find_by(id: tag_id)
    substack_post_id = post&.substack_copy_id
    return unless tag && substack_post_id

    Substack::PostTagger.new(post: post, substack_post_id: substack_post_id).public_send(change, tag)
  rescue Substack::Client::Error => e
    Rails.logger.warn("[SubstackTagMirrorJob] #{e.class}: #{e.message}")
  end
end
