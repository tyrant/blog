# frozen_string_literal: true

# For the tech blog's pages (WorkController), and for the rest of the site's
# links to it.
module WorkHelper
  # The tech blog's name: its Substack publication's, so it changes in one place.
  def work_title
    @work_title ||= work_publication&.name || "Why won’t it just WORK?"
  end

  def work_publication
    return @work_publication if defined?(@work_publication)

    @work_publication = SubstackPublication.find_by(key: "work")
  end

  # Whether there's anything at /work yet, for the rest of the site's links.
  def work_posts?
    return @work_posts if defined?(@work_posts)

    @work_posts = Comfy::Blog::Post.published.for_tag(Tag::TECH).exists?
  end

  def work_post_path_for(post)
    work_post_path(year: post.year, month: post.month, slug: post.slug)
  end

  # A tech blog post's copies elsewhere: its Substack copy on the tech blog's
  # publication, once published, and Medium.
  def work_copies(post)
    labels = post.categorizations.joins(:category).pluck("comfy_cms_categories.label", :url).to_h
    substack = labels[work_publication&.category_label]
    [["Substack", (substack if substack.to_s.include?("/p/"))], ["Medium", labels["Medium"]]]
      .select { |_, url| url.present? }
  end

  # The first paragraph with words in it, cut to length.
  def work_excerpt(post, length: 240)
    Nokogiri::HTML.fragment(post.public_content_html).css("p").map { it.text.squish }
                  .find(&:present?).to_s.truncate(length, separator: " ")
  end
end
