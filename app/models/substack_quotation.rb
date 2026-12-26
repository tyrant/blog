# frozen_string_literal: true

# A quotation about Mikey's writing. Most are Substack comments; others come from
# Medium or from nowhere online (a blurb, an email), which only the site shows.
class SubstackQuotation < ApplicationRecord
  belongs_to :substack_user, optional: true

  # Where the quotation was said. Substack's Reviews pages list every quotation,
  # but only Substack ones are picked for the quotations on synced posts and the
  # Blizzard's notes.
  PLATFORMS = { "substack" => "Substack", "medium" => "Medium", "none" => "None" }.freeze
  # What it's about; the site's Reviews page has a section for each.
  TOPICS = { "novels" => "The novels", "advice" => "The advice" }.freeze

  validates :quotation, presence: true
  validates :comment_url, presence: true, if: :on_substack?
  validates :platform, inclusion: { in: PLATFORMS.keys }
  validate :known_topics

  before_validation :tidy_topics
  before_create :assign_position

  scope :chronological, -> { order(created_at: :desc) }
  scope :on_substack, -> { where(platform: "substack") }
  scope :about, ->(topic) { where("? = ANY(substack_quotations.topics)", topic) }
  # The display order on the Reviews pages — set manually by drag-to-reorder in the
  # admin (SubstackQuotation.move!); new quotations append to the end.
  scope :by_position, -> { order(:position, :id) }
  # Substack quotations complete enough to render as a triplet, for the random
  # quotations on synced posts. Author is optional — QuotationBlock renders the
  # name as plain text when there's no profile link.
  scope :featurable, -> { on_substack.where.not(post_url: [nil, ""]) }
  # What Substack's Reviews pages list, in order: every quotation, whatever its
  # platform, so its "#N" there is the number the admin list and the site give it.
  scope :on_substack_reviews_pages, -> { by_position }
  # Manually marked (admin checkbox) as reading fine on their own, out of their
  # parent Post's context — eligible for the text-only widget PostSyncer slots
  # above every Substack post. Off by default: most blurbs need that context.
  scope :previewable, -> { where(previewable: true) }
  # Unticking "Share" (admin) keeps a quotation on the Reviews pages but out of every random pick:
  # the quotations on Posts and the Blizzard's Quotation Notes.
  scope :shareable, -> { where(share: true) }

  # Every word must match at least one column, or be the quotation's position number.
  SEARCH_COLUMNS = %w[substack_quotations.quotation substack_quotations.post_title substack_quotations.author_name
                      substack_users.name substack_users.handle].freeze

  # The 1-based place in the full order the admin list numbers, not the raw (gappy, 0-based) position column.
  PLACES_JOIN = "INNER JOIN (SELECT id, ROW_NUMBER() OVER (ORDER BY position, id) AS place " \
                "FROM substack_quotations) places ON places.id = substack_quotations.id"

  # Loads each quotation's place (see #place) alongside it.
  scope :with_places, -> { joins(PLACES_JOIN).select("substack_quotations.*", "places.place") }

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
               left_joins(:substack_user).order(Arel.sql("lower(COALESCE(NULLIF(substack_quotations.author_name, ''), " \
                                                         "NULLIF(substack_users.name, ''))) #{dir} NULLS LAST"))
             when "reposts" then order(Arel.sql("jsonb_array_length(substack_quotations.notes) #{dir}"))
             else order(position: dir, id: dir)
             end
    sorted.by_position
  end

  # The admin list's optional groupings, param => label.
  GROUPINGS = { "author" => "Author", "post" => "Post" }.freeze

  # What makes two quotations the same group, and the group's heading. The author is as
  # author_display_name has it, else the handle. A post is its Substack id, else its link, else its
  # title, so one renamed between quotations stays whole. Both are NULL when there's no author or post.
  AUTHOR_LABEL_SQL = "COALESCE(NULLIF(substack_quotations.author_name, ''), NULLIF(substack_users.name, ''), " \
                     "'@' || NULLIF(substack_users.handle, ''))"
  GROUP_KEYS = {
    "author" => "lower(#{AUTHOR_LABEL_SQL})",
    "post"   => "COALESCE(substack_quotations.post_id::text, NULLIF(rtrim(substack_quotations.post_url, '/'), ''), " \
                "lower(NULLIF(substack_quotations.post_title, '')))"
  }.freeze
  GROUP_LABELS = {
    "author" => "MIN(#{AUTHOR_LABEL_SQL}) OVER (PARTITION BY #{GROUP_KEYS["author"]})",
    "post"   => "COALESCE(MIN(NULLIF(substack_quotations.post_title, '')) OVER (PARTITION BY #{GROUP_KEYS["post"]}), " \
                "MIN(NULLIF(substack_quotations.post_url, '')) OVER (PARTITION BY #{GROUP_KEYS["post"]}))"
  }.freeze

  # Keeps each group's quotations together, groups alphabetical and the one with no author or post
  # last. Chain sorted_by after it to order the quotations within each group. Loads group_key,
  # group_label and group_size (across every page) alongside each quotation.
  def self.grouped_by(group, direction = "asc")
    return all unless GROUPINGS.key?(group)

    key, label = GROUP_KEYS[group], GROUP_LABELS[group]
    dir = direction.to_s == "desc" ? "DESC" : "ASC"
    left_joins(:substack_user)
      .select("substack_quotations.*", "#{key} AS group_key", "#{label} AS group_label",
              "COUNT(*) OVER (PARTITION BY #{key}) AS group_size")
      .order(Arel.sql("lower(#{label}) #{dir} NULLS LAST"), Arel.sql("#{key} #{dir} NULLS LAST"))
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
    scope = scope.on_substack.shareable
    scope = scope.where.not(post_url: post_url) if post_url.present?
    scope.includes(:substack_user).order(Arel.sql("RANDOM()")).limit(count * 5).to_a
      .uniq { |quotation| quotation.quotation.to_s.strip.downcase }
      .first(count)
  end

  # Up to `count` random shareable quotations for the site's carousel, from
  # readers (not Mikey himself) and distinct by quote text. The carousel cuts a
  # long one to a few lines and links to the rest on its Reviews page, so only
  # quotations without a topic (and so without that page) must be short.
  CAROUSEL_MAX_LENGTH = 300

  # Each comes with its place, the number the admin list shows it by. A topic
  # narrows them to quotations about it.
  def self.for_carousel(count, topic: nil)
    scope = topic ? about(topic) : all
    scope.shareable.left_joins(:substack_user).with_places
      .where("substack_users.handle IS DISTINCT FROM ?", SiteLinks::SUBSTACK_HANDLE)
      .where("cardinality(substack_quotations.topics) > 0 OR char_length(substack_quotations.quotation) <= ?",
             CAROUSEL_MAX_LENGTH)
      .includes(:substack_user).order(Arel.sql("RANDOM()")).limit(count * 3).to_a
      .uniq { |quotation| quotation.quotation.to_s.strip.downcase }
      .first(count)
  end

  # What the site's Reviews pages list: quotations with a topic, not by Mikey
  # himself. Unticking Share leaves them there.
  scope :on_reviews_pages, lambda {
    where("cardinality(substack_quotations.topics) > 0").left_joins(:substack_user)
      .where("substack_users.handle IS DISTINCT FROM ?", SiteLinks::SUBSTACK_HANDLE)
  }
  # Either side of a quotation in the manual order, for stepping through them.
  scope :placed_before, lambda { |quotation|
    where("(substack_quotations.position, substack_quotations.id) < (?, ?)", quotation.position, quotation.id)
  }
  scope :placed_after, lambda { |quotation|
    where("(substack_quotations.position, substack_quotations.id) > (?, ?)", quotation.position, quotation.id)
  }

  # One topic's quotations for the site's Reviews pages, in the order set on the
  # admin Quotations page.
  def self.for_reviews_page(topic)
    on_reviews_pages.about(topic).includes(:substack_user).by_position
  end

  # Where a quotation sits on a topic's Reviews list: the ones either side of
  # it, and how many come before it.
  ReviewsSpot = Struct.new(:previous, :next, :index)

  def reviews_spot(topic)
    siblings = self.class.for_reviews_page(topic)
    ReviewsSpot.new(siblings.placed_before(self).reorder(position: :desc, id: :desc).first,
                    siblings.placed_after(self).first,
                    siblings.placed_before(self).count)
  end

  # Quotations about one part of the novel: tagged novels, and linking to its
  # page under "Its link" in the admin form.
  def self.about_part(part)
    return none unless part.path

    about("novels").includes(:substack_user).by_position
      .where("rtrim(regexp_replace(substack_quotations.post_url, '^https?://[^/]+', ''), '/') = :path", path: part.path.chomp("/"))
  end

  # A link without its scheme, query, fragment or trailing slash, for comparing.
  BARE_POST_URL_SQL = "rtrim(regexp_replace(substack_quotations.post_url, '^https?:|[?#].*$', '', 'g'), '/')"

  # Quotations about one blog post, bar any by Mikey himself: those with its Substack
  # copy's id, or a link to the post here or to any of its copies.
  def self.about_post(post)
    copies = post.categorizations.includes(:category).to_a
    substack_ids = copies.select { it.category.label == "Substack" }.filter_map { it.data["id"].presence&.to_i }
    links = [post.url, *copies.map(&:url)].compact_blank.map { it.sub(/\Ahttps?:/, "").sub(/[?#].*/, "").chomp("/") }

    where(post_id: substack_ids).or(where("#{BARE_POST_URL_SQL} IN (:links)", links: links))
      .left_joins(:substack_user)
      .where("substack_users.handle IS DISTINCT FROM ?", SiteLinks::SUBSTACK_HANDLE)
      .includes(:substack_user).by_position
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

  def on_substack?
    platform == "substack"
  end

  # Its 1-based place in the admin list's manual order, when loaded with_places.
  def place
    self[:place] if has_attribute?(:place)
  end

  # Whether the site's Reviews pages list it, so it has a page of its own there.
  def on_reviews_pages?
    topics.present? && substack_user&.handle != SiteLinks::SUBSTACK_HANDLE
  end

  # The platform for an "on Medium ↗" link, or nil for a quotation from nowhere online.
  def platform_name
    PLATFORMS[platform] unless platform == "none"
  end

  # The author as the site shows them: details typed into the quotation win,
  # else the linked Substack user's.
  def author_display_name
    author_name.presence || substack_user&.name.presence
  end

  def author_profile_url
    author_url.presence || substack_user&.profile_url
  end

  def author_photo_url
    author_image_url.presence || substack_user&.photo_url.presence
  end

  private

  def tidy_topics
    self.topics = Array(topics).compact_blank.uniq
  end

  def known_topics
    unknown = topics - TOPICS.keys
    errors.add(:topics, "has unknown #{unknown.to_sentence}") if unknown.any?
  end

  def assign_position
    self.position ||= (self.class.maximum(:position) || -1) + 1
  end
end
