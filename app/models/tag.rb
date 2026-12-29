# frozen_string_literal: true

class Tag < ApplicationRecord
  # Posts tagged Tech belong to the tech blog: they live under /work on the site
  # and sync to its own Substack publication (SubstackPublication.work).
  TECH = "Tech"

  # The topical tags surfaced publicly (post pills + BLOG nav submenu). The first
  # three moved here off Comfy Categories, which now only record a post's copies.
  PUBLIC_NAMES = ["Whimsy", "NSFW", "Shite Advice", TECH].freeze

  has_many :blog_post_tags, dependent: :destroy
  has_many :posts, through: :blog_post_tags, source: :post

  validates :name, presence: true, uniqueness: { case_sensitive: false }

  scope :alphabetical, -> { order(Arel.sql("lower(name)")) }
  scope :matching, ->(term) { term.blank? ? all : where("name ILIKE ?", "%#{sanitize_sql_like(term.strip)}%") }
  scope :public_names, -> { where(name: PUBLIC_NAMES) }
  scope :nsfw_first, -> { order(Arel.sql("CASE WHEN name = 'NSFW' THEN 0 ELSE 1 END"), :name) }
  scope :nsfw_banished, ->(banish) { banish ? where.not(name: "NSFW") : all }

  # Never sent to Substack: these steer the site itself, or decide which
  # publication or Section a post goes to there.
  def site_only?
    [*PUBLIC_NAMES, SubstackSyncConfig.instance.section_tag].any? { |special| name.casecmp?(special.to_s) }
  end

  def nsfw?
    name == "NSFW"
  end

  # Finds-or-creates a tag by name (case-insensitively), recording the Substack
  # tag uuid when one is supplied. The name is the merge key across imports.
  def self.upsert_from_substack(name, substack_tag_id = nil)
    clean = name.to_s.strip
    tag = where("lower(name) = ?", clean.downcase).first_or_initialize(name: clean)
    tag.substack_tag_id = substack_tag_id if substack_tag_id.present?
    tag.save!
    tag
  end
end
