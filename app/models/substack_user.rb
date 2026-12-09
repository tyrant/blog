# frozen_string_literal: true

# One Substack account, shared by its SubstackQuotations and SubstackReplies.
# A favourite's recent posts and Notes are tracked on Substack Favourites.
class SubstackUser < ApplicationRecord
  has_many :quotations, class_name: "SubstackQuotation", dependent: :nullify
  has_many :replies, class_name: "SubstackReply", dependent: :nullify
  has_many :favourite_items, class_name: "SubstackFavouriteItem", dependent: :destroy

  scope :favourites, -> { where(favourite: true) }

  normalizes :handle, with: ->(handle) { handle.strip.delete_prefix("@").presence }
  normalizes :name, with: ->(name) { name.strip.presence }
  normalizes :pronouns, with: ->(pronouns) { pronouns.strip }

  validates :pronouns, presence: true
  validates :user_id, uniqueness: true, allow_nil: true
  validates :handle, uniqueness: { case_sensitive: false }, allow_nil: true
  validate :identifiable

  # Reviews page fingerprints use quotation updated_at, so a rename must flag those pages.
  after_update :touch_quotations, if: -> { saved_change_to_name? || saved_change_to_handle? }

  # Handles can change hands, so the numeric id wins; name alone only when neither is known.
  def self.identify(user_id: nil, handle: nil, name: nil)
    user_id = user_id.presence
    handle  = handle.presence
    name    = name.presence
    return nil unless user_id || handle || name

    transaction do
      user = if user_id
               find_or_initialize_by(user_id: user_id)
             elsif handle
               with_handle(handle).first || new
             else
               find_or_initialize_by(user_id: nil, handle: nil, name: name)
             end

      if handle
        holder = with_handle(handle).where.not(id: user.id).first
        if holder && holder.user_id.nil?
          # Same account, recorded before its id was known.
          user.save! if user.new_record?
          user.absorb!(holder)
        elsif holder
          holder.update!(handle: nil) # a handle since taken by another account
        end
      end

      user.handle = handle if handle
      user.name = name if name
      user.save!
      user
    end
  end

  def self.with_handle(handle)
    where("lower(handle) = ?", handle.to_s.downcase)
  end

  ALPHABETICAL_SQL = "lower(coalesce(name, handle, ''))"

  # The count columns are with_link_counts aliases, so sorting on them needs that scope too.
  SORT_COLUMNS = {
    "name"        => ALPHABETICAL_SQL,
    "pronouns"    => "lower(pronouns)",
    "handle"      => "lower(handle)",
    "favourite"   => "favourite",
    "user_id"     => "user_id",
    "quotations"  => "quotations_count",
    "replies"     => "replies_count"
  }.freeze

  def self.alphabetical
    order(Arel.sql("#{ALPHABETICAL_SQL}, id"))
  end

  # Unknown columns fall back to name, anything but "desc" to ascending; blanks always sort last.
  def self.sorted_by(column, direction)
    expression = SORT_COLUMNS.fetch(column.to_s, ALPHABETICAL_SQL)
    direction  = direction.to_s.casecmp?("desc") ? "DESC" : "ASC"
    order(Arel.sql("#{expression} #{direction} NULLS LAST, #{ALPHABETICAL_SQL}, id"))
  end

  def self.search(query)
    return all if query.blank?

    term = "%#{sanitize_sql_like(query.strip.delete_prefix('@'))}%"
    where("name ILIKE :term OR handle ILIKE :term OR user_id::text = :exact", term: term, exact: query.strip)
  end

  def self.with_link_counts
    select("substack_users.*",
           "(SELECT COUNT(*) FROM substack_quotations WHERE substack_user_id = substack_users.id) AS quotations_count",
           "(SELECT COUNT(*) FROM substack_replies WHERE substack_user_id = substack_users.id) AS replies_count")
  end

  def profile_url
    "https://substack.com/@#{handle}" if handle.present?
  end

  # One of their most popular posts (QuotationAuthorTopPostsJob), or nil.
  def random_top_post_url
    Array(top_posts).sample&.dig("url").presence
  end

  # How the user reads in an admin picker: name and handle when known, else whatever identifies them.
  def select_label
    at_handle = "@#{handle}" if handle.present?
    return "#{name} (#{at_handle})" if name.present? && at_handle
    name.presence || at_handle || "Substack user #{user_id}"
  end

  def absorb!(other)
    other.quotations.update_all(substack_user_id: id)
    other.replies.update_all(substack_user_id: id)
    other.favourite_items.update_all(substack_user_id: id)
    update!(favourite: true) if other.favourite? && !favourite?
    other.reload.destroy!
  end

  private

  def identifiable
    errors.add(:base, "Needs a user id, handle or name") if user_id.blank? && handle.blank? && name.blank?
  end

  def touch_quotations
    quotations.touch_all
  end
end
