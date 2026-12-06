# frozen_string_literal: true

# What the redesign's post cards share: link, date, public tags, excerpt and
# NSFW blurring. Tags must be preloaded; the NSFW check reads them in memory.
class PostCardComponent < ViewComponent::Base
  EXCERPT_LENGTH = 220

  def initialize(post:, nsfw_mode:)
    @post = post
    @nsfw_mode = nsfw_mode
  end

  attr_reader :post

  def path
    public_blog_post_path(year: post.year, month: post.month, slug: post.slug)
  end

  def date
    post.published_at.strftime("%-d %b %Y")
  end

  def nsfw?
    @nsfw ||= post.tags.any?(&:nsfw?)
  end

  def blurred?
    nsfw? && @nsfw_mode != "show"
  end

  def topics
    post.tags.map(&:name).select { Tag::PUBLIC_NAMES.include?(_1) && _1 != "NSFW" }.sort
  end

  def excerpt
    text = Nokogiri::HTML(post.public_content_html.gsub(%r{</(p|h\d|li)>}, "\\0\n")).text
    text = text.sub(/\A\s*Image source:[^\n]*\n/, "").squish
    text.truncate(EXCERPT_LENGTH, separator: " ", omission: "…")
  end

  def image_url(width, height)
    post.resized_blob_or_orig_or_placeholder_url(x: width, y: height)
  end
end
