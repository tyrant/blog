# frozen_string_literal: true

# A Substack publication posts sync to besides the main one (SubstackSyncConfig):
# so far just the tech blog, "work", for posts tagged Tech. On the same Substack
# account, so the one session cookie and author id serve it too. Its posts carry
# no quotations (those are reviews of the Sexyverse side) and are always free.
class SubstackPublication < ApplicationRecord
  include SubstackDestination

  validates :key, :name, :category_label, presence: true
  validates :key, :category_label, uniqueness: true

  # The tech blog's row (made by its migration). Raises if it's missing, so a
  # Tech post can never quietly sync to the main publication instead.
  def self.work
    find_by!(key: "work")
  end

  # The publication a post syncs to instead of the main one, or nil.
  def self.for_post(post)
    work if post.work?
  end

  # Every categorization label that records a post's copy on Substack.
  def self.category_labels
    [SubstackSyncConfig::CATEGORY_LABEL, *order(:id).pluck(:category_label)]
  end

  # Its address with nothing but the host: "work.substack.com" from a pasted
  # "https://work.substack.com/".
  def publication_host=(value)
    host = value.to_s.strip.sub(%r{\Ahttps?://}i, "").sub(%r{/.*\z}, "")
    super(host.presence&.downcase)
  end

  def subscribe_url
    "https://#{publication_host}/subscribe" if publication_host.present?
  end

  # --- As a destination (see SubstackDestination) ------------------------------

  def author_id = SubstackSyncConfig.instance.author_id
  def default_tags = []
  def quotations? = false
  def free_only? = true
  def in_section?(_post) = false
  def section_attrs_for(_post) = {}
end
