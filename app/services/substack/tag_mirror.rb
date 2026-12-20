# frozen_string_literal: true

module Substack
  # Mirrors a Comfy post/tag link to Substack: assigning or unassigning the
  # matching publication tag on the post's Substack draft, in the background so
  # tagging in the admin never waits for Substack or fails because of it. Does
  # nothing when the tag isn't on Substack or the post isn't synced.
  class TagMirror
    def self.assign(join)
      new(join).assign
    end

    def self.unassign(join)
      new(join).unassign
    end

    def initialize(join)
      @join = join
    end

    def assign
      mirror("add_tag")
    end

    def unassign
      mirror("remove_tag")
    end

    private

    def mirror(change)
      tag_id = @join.tag&.substack_tag_id
      post_id = substack_post_id
      return if tag_id.blank? || post_id.blank?

      SubstackTagMirrorJob.perform_later(change, post_id, tag_id)
    end

    def substack_post_id
      @join.post.categorizations.joins(:category)
        .find_by(comfy_cms_categories: { label: "Substack" })&.data&.dig("id")
    end
  end
end
