# frozen_string_literal: true

module Substack
  # Puts a Comfy post's tags on its Substack copy, creating any its publication
  # lacks. Tags found only on Substack are left alone: someone put them there by
  # hand. Site-only tags (Tag#site_only?) are never sent.
  class PostTagger
    def initialize(post:, substack_post_id:, destination: post.substack_destination, client: nil)
      @post = post
      @substack_post_id = substack_post_id
      @destination = destination
      @client = client || Client.new(publication_host: destination.publication_host)
    end

    # The post's tags its Substack copy doesn't have yet.
    def missing
      assigned = @client.post_tag_ids(@substack_post_id)
      @post.tags.reject(&:site_only?).reject { |tag| assigned.include?(publication_tag_id(tag)) }
    end

    def add_missing
      missing.each { |tag| add(tag) }
    end

    def add(tag)
      return if tag.site_only?

      @client.add_tag(@substack_post_id, publication_tag_id(tag) || create(tag))
    end

    def remove(tag)
      return if tag.site_only?

      id = publication_tag_id(tag)
      @client.remove_tag(@substack_post_id, id) if id
    end

    private

    # By the id recorded for the main publication, so a tag renamed here still
    # finds its original there; otherwise by name.
    def publication_tag_id(tag)
      by_id = publication_tags.find { |remote| remote["id"] == tag.substack_tag_id } if main? && tag.substack_tag_id
      found = by_id || publication_tags.find { |remote| remote["name"].to_s.strip.casecmp?(tag.name.strip) }
      return unless found

      record(tag, found["id"])
      found["id"]
    end

    def create(tag)
      created = @client.create_publication_tag(tag.name)
      publication_tags << created
      record(tag, created.fetch("id"))
      created["id"]
    end

    # Tags belong to one publication; Tag#substack_tag_id holds the main one's.
    def record(tag, id)
      return if !main? || tag.substack_tag_id == id || Tag.exists?(substack_tag_id: id)

      tag.update!(substack_tag_id: id)
    end

    def publication_tags
      @publication_tags ||= @client.publication_tags.to_a
    end

    def main?
      @destination.category_label == SubstackSyncConfig::CATEGORY_LABEL
    end
  end
end
