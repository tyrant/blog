# frozen_string_literal: true

module Substack
  # Mirrors adding or removing a post's tag in Comfy to the post's Substack copy,
  # in the background so tagging in the admin never waits for Substack or fails
  # because of it. Does nothing for a site-only tag or a post not on Substack.
  class TagMirror
    def self.assign(join)
      new(join).mirror("add")
    end

    def self.unassign(join)
      new(join).mirror("remove")
    end

    def initialize(join)
      @join = join
    end

    def mirror(change)
      return if @join.tag.nil? || @join.tag.site_only? || !on_substack?

      SubstackTagMirrorJob.perform_later(change, @join.comfy_blog_post_id, @join.tag_id)
    end

    private

    def on_substack?
      @join.post.categorizations.joins(:category)
        .where(comfy_cms_categories: { label: SubstackPublication.category_labels })
        .any? { |categorization| categorization.data["id"].present? }
    end
  end
end
