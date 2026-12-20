# frozen_string_literal: true

class Comfy::Blog::Post < ActiveRecord::Base

  # Post card thumbnails as [width, height]: the lead post's, its smaller copy
  # (see LeadPostComponent#picture_srcset), and the post rows'.
  LEAD_IMAGE_SIZE = [1100, 620].freeze
  LEAD_SMALL_IMAGE_SIZE = [800, 451].freeze
  ROW_IMAGE_SIZE = [512, 512].freeze
  CARD_IMAGE_SIZES = [LEAD_IMAGE_SIZE, LEAD_SMALL_IMAGE_SIZE, ROW_IMAGE_SIZE].freeze

  self.table_name = "comfy_blog_posts"

  # Where the tech blog's posts live on the site (see #work?).
  WORK_PATH = "work"

  # Substack audience the post mirrors to (the draft's `audience` field). Labels
  # drive the post-form select; values are Substack's own.
  SUBSTACK_AUDIENCES = {
    "everyone"  => "Free (everyone)",
    "only_paid" => "Paid subscribers",
    "founding"  => "Founding members"
  }.freeze

  # What the edit form holds of the post itself (see #edit_version).
  EDITED_ATTRIBUTES = %w[title slug layout_id scratchpad substack_audience published_at is_published].freeze

  include Comfy::Cms::WithFragments
  include Comfy::Cms::WithCategories

  cms_has_revisions_for :fragments_attributes

  has_paper_trail only: [:slug]

  # -- Relationships -----------------------------------------------------------
  belongs_to :site,
    class_name: "Comfy::Cms::Site"

  has_many :blog_post_tags,
    foreign_key: :comfy_blog_post_id,
    dependent:   :destroy
  has_many :tags,
    through: :blog_post_tags

  # -- Validations -------------------------------------------------------------
  validates :title, :slug, :year, :month,
    presence: true
  validates :slug,
    uniqueness: { scope: %i[site_id year month] },
    format:     { with: %r{\A%*\w[a-z0-9_%-]*\z}i }
  validates :substack_audience,
    inclusion: { in: SUBSTACK_AUDIENCES.keys }

  # -- Scopes ------------------------------------------------------------------
  scope :published, -> { where(is_published: true) }
  scope :for_year,  ->(year) { where(year: year) }
  scope :for_month, ->(month) { where(month: month) }
  scope :title_matching, ->(query) {
    where("title ILIKE ?", "%#{sanitize_sql_like(query)}%") if query.present?
  }
  # Words in the title or the free part of the text, matched by their stems
  # ("advising" finds "advice"); "quoted phrases" and -exclusions work too.
  # Titles still match part of a word, as the title-only search did.
  scope :text_matching, ->(query) {
    if query.present?
      where("comfy_blog_posts.search_vector @@ websearch_to_tsquery('english', :query) " \
            "OR comfy_blog_posts.title ILIKE :fragment", query: query, fragment: "%#{sanitize_sql_like(query)}%")
    end
  }

  # -- Callbacks ---------------------------------------------------------------
  before_validation :set_slug,
                    :set_published_at,
                    :set_date

  after_commit :queue_thumbnails, on: %i[create update], if: :is_published?

  # -- Instance Mathods --------------------------------------------------------
  # A tech blog post lives under /work, the rest under /blog.
  def url(relative: false)
    prefix = work? ? WORK_PATH : ComfyBlog.config.public_blog_path
    post_path = ["/", prefix, year, month, slug].join("/").squeeze("/")
    [site.url(relative: relative), post_path].join
  end

  # Changes when someone edits the post, but not when a background job updates it
  # (its likes, say), so that a form opened before an edit can be told apart.
  def edit_version
    texts = fragments.sort_by(&:identifier).map { |fragment| [fragment.identifier, fragment.content] }
    Digest::SHA256.hexdigest([attributes.slice(*EDITED_ATTRIBUTES), texts].to_json)
  end

  # Canonical link for a platform, e.g. socials_url_for(platform: 'medium').
  def socials_url_for(platform:)
    categorizations
      .joins(:category)
      .find_by(comfy_cms_categories: { label: platform.capitalize })
      &.url || ''
  end

  # The post whose Substack copy is at url, e.g. the post a Substack comment was left on.
  def self.mirrored_on_substack_at(url)
    return if url.blank?

    joins(categorizations: :category)
      .find_by(comfy_cms_categories: { label: "Substack" }, comfy_cms_categorizations: { url: url })
  end

  # Public cross-link to this post's Substack mirror — only once published (a
  # /p/ URL; unpublished categorizations hold the draft editor URL instead).
  def substack_url
    url = socials_url_for(platform: "substack")
    url if url.include?("/p/")
  end

  # An <hr class="paywall"> in the body marks where paid-only content starts:
  # Substack gets a paywall node there, and the Comfy site stops rendering.
  PAYWALL_SELECTOR = "hr.paywall"

  def paywalled?
    Nokogiri::HTML.fragment(content_cache.to_s).at_css(PAYWALL_SELECTOR).present?
  end

  # The body above the paywall marker (the whole body when there isn't one).
  def public_content_html
    fragment = Nokogiri::HTML.fragment(content_cache.to_s)
    marker = fragment.at_css(PAYWALL_SELECTOR)
    return content_cache.to_s unless marker

    # The marker may sit inside a wrapper, so drop everything after it at every
    # level up to the fragment root, not just its own siblings.
    node = marker
    while node && node != fragment
      node.next_sibling.remove while node.next_sibling
      node = node.parent
    end
    marker.remove
    fragment.to_html
  end

  # The public body as readers get it, with resized pictures (see PostContentImages).
  def reader_content_html
    PostContentImages.new(public_content_html).to_html
  end

  # A paywall only works on a paid post — Substack's own editor flips a free
  # post to paid when one is inserted — so a Free selection is upgraded.
  def effective_substack_audience
    paywalled? && substack_audience == "everyone" ? "only_paid" : substack_audience
  end

  # Public cross-link to this post's Medium mirror (all are public URLs).
  def medium_url
    socials_url_for(platform: "medium").presence
  end

  # Public cross-link to this post's Patreon copy.
  def patreon_url
    socials_url_for(platform: "patreon").presence
  end

  # Public cross-link to this post's Bluesky teaser (a bsky.app permalink).
  def bluesky_url
    socials_url_for(platform: "bluesky").presence
  end

protected

  def queue_thumbnails
    PostThumbnailsJob.perform_later(id)
  end

  def set_slug
    self.slug ||= title.to_s.parameterize
  end

  def set_date
    self.year   = published_at.year
    self.month  = published_at.month
  end

  def set_published_at
    self.published_at ||= Time.zone.now
  end

end
