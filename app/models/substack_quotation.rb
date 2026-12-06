# frozen_string_literal: true

class SubstackQuotation < ApplicationRecord
  belongs_to :substack_user, optional: true

  validates :quotation, :comment_url, presence: true

  before_create :assign_position

  scope :chronological, -> { order(created_at: :desc) }
  # The display order on the Reviews pages — set manually by drag-to-reorder in the
  # admin (SubstackQuotation.move!); new quotations append to the end.
  scope :by_position, -> { order(:position, :id) }
  # Quotations complete enough to render as a triplet. Author is optional —
  # QuotationBlock renders the name as plain text when there's no profile link.
  scope :featurable, -> { where.not(post_url: [nil, ""]) }
  # Manually marked (admin checkbox) as reading fine on their own, out of their
  # parent Post's context — eligible for the text-only widget PostSyncer slots
  # above every Substack post. Off by default: most blurbs need that context.
  scope :previewable, -> { where(previewable: true) }
  # Unticking "Share" (admin) keeps a quotation on the Reviews pages but out of every random pick:
  # the quotations on Posts and the Blizzard's Quotation Notes.
  scope :shareable, -> { where(share: true) }

  # Every word must match at least one column, or be the quotation's position number.
  SEARCH_COLUMNS = %w[substack_quotations.quotation substack_quotations.post_title
                      substack_users.name substack_users.handle].freeze

  # The 1-based place in the full order the admin list numbers, not the raw (gappy, 0-based) position column.
  PLACES_JOIN = "INNER JOIN (SELECT id, ROW_NUMBER() OVER (ORDER BY position, id) AS place " \
                "FROM substack_quotations) places ON places.id = substack_quotations.id"

  def self.search(term)
    words = term.to_s.split
    return all if words.empty?

    # Compared as text so a huge number can't overflow the bigint.
    any_column = SEARCH_COLUMNS.map { |column| "#{column} ILIKE ?" }.push("places.place::text = ?").join(" OR ")
    words.inject(left_joins(:substack_user).joins(PLACES_JOIN)) do |scope, word|
      pattern = "%#{sanitize_sql_like(word)}%"
      scope.where("(#{any_column})", *Array.new(SEARCH_COLUMNS.size, pattern), word)
    end
  end

  # The admin list's orderings, param => label. Position is the manual order, and the default.
  SORTS = { "position" => "Position", "created_at" => "Created", "updated_at" => "Updated",
            "author" => "Author", "reposts" => "Reposts" }.freeze

  # Ties fall back to the manual order so paging stays stable; quotations without an author name sort last.
  def self.sorted_by(sort, direction)
    dir = direction.to_s == "desc" ? "DESC" : "ASC"
    sorted = case sort.to_s
             when "created_at" then order(created_at: dir)
             when "updated_at" then order(updated_at: dir)
             when "author"
               left_joins(:substack_user).order(Arel.sql("lower(NULLIF(substack_users.name, '')) #{dir} NULLS LAST"))
             when "reposts" then order(Arel.sql("jsonb_array_length(substack_quotations.notes) #{dir}"))
             else order(position: dir, id: dir)
             end
    sorted.by_position
  end

  # Persist a manual Reviews-page order from the admin drag-to-reorder list —
  # `ordered_ids` is the quotation ids in their new top-to-bottom order.
  def self.reorder!(ordered_ids)
    transaction do
      ordered_ids.each_with_index { |id, index| where(id: id).update_all(position: index) }
    end
  end

  # The paginated admin list only sees one page, so it sends a single move rather than a full order.
  def self.move!(id, to_index)
    transaction do
      ids = by_position.lock.pluck(:id)
      moved = ids.delete(id.to_i) or raise ActiveRecord::RecordNotFound, "Quotation #{id} not found"
      ids.insert(to_index.to_i.clamp(0, ids.size), moved)
      current = where(id: ids).pluck(:id, :position).to_h
      ids.each_with_index do |quotation_id, index|
        where(id: quotation_id).update_all(position: index) unless current[quotation_id] == index
      end
    end
  end

  def order_index
    self.class.by_position.pluck(:id).index(id)
  end

  # A digest of what a Reviews page renders from its quotations: which ones, in
  # what order, each one's last edit, and the page count (the pagination row).
  # Any local add/edit/delete/reorder that lands on (or shifts) a page changes it.
  def self.reviews_page_fingerprint(group, page_count)
    Digest::SHA256.hexdigest(JSON.generate([page_count, group.map { |q| [q.id, q.updated_at&.utc&.iso8601(6)] }]))
  end

  # Up to `count` random shareable quotations from `scope` (default featurable),
  # distinct by quote text, and excluding any left on the given Substack post (no
  # point pointing a reader at the post they're already on).
  def self.sample_excluding(post_url, count, scope: featurable)
    scope = scope.shareable
    scope = scope.where.not(post_url: post_url) if post_url.present?
    scope.includes(:substack_user).order(Arel.sql("RANDOM()")).limit(count * 5).to_a
      .uniq { |quotation| quotation.quotation.to_s.strip.downcase }
      .first(count)
  end

  # Up to `count` random shareable quotations short enough for the site's
  # carousel, from readers (not Mikey himself) and distinct by quote text.
  CAROUSEL_MAX_LENGTH = 300

  def self.for_carousel(count)
    shareable.left_joins(:substack_user)
      .where("substack_users.handle IS DISTINCT FROM ?", SiteLinks::SUBSTACK_HANDLE)
      .where("char_length(substack_quotations.quotation) <= ?", CAROUSEL_MAX_LENGTH)
      .includes(:substack_user).order(Arel.sql("RANDOM()")).limit(count * 3).to_a
      .uniq { |quotation| quotation.quotation.to_s.strip.downcase }
      .first(count)
  end

  # Shareable quotations from readers for the site's Reviews page, in the order
  # set on the admin Quotations page.
  REVIEWS_PAGE_LIMIT = 200

  def self.for_reviews_page
    shareable.left_joins(:substack_user)
      .where("substack_users.handle IS DISTINCT FROM ?", SiteLinks::SUBSTACK_HANDLE)
      .includes(:substack_user).by_position.limit(REVIEWS_PAGE_LIMIT)
  end

  # Fill post + author metadata from the comment's Substack data. Invoked by the
  # admin form on create — the user supplies only the comment URL and the blurb.
  def populate_from_substack!(client: nil)
    resolved = Substack::QuotationResolver.execute(comment_url: comment_url, client: client)
    assign_attributes(
      post_url:       resolved.post_url,
      post_title:     resolved.post_title,
      post_image_url: resolved.post_image_url,
      post_id:        resolved.post_id,
      substack_user:  SubstackUser.identify(user_id: resolved.author_user_id, handle: resolved.author_handle,
                                            name: resolved.author_name)
    )
  end

  # Title + thumbnail always mirror the Substack post `post_url` names, so the
  # admin edit form exposes that URL alone.
  def populate_post_from_substack!(client: nil)
    resolved = Substack::PostMetadata.execute(post_url: post_url, client: client)
    assign_attributes(
      post_title:     resolved.post_title,
      post_image_url: resolved.post_image_url,
      post_id:        resolved.post_id
    )
  end

  # Drop the metadata derived from post_url, when that URL is cleared.
  def clear_post_metadata
    assign_attributes(post_title: nil, post_image_url: nil, post_id: nil)
  end

  private

  def assign_position
    self.position ||= (self.class.maximum(:position) || -1) + 1
  end
end
