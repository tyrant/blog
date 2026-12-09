# frozen_string_literal: true

# Words for the site's Reviews pages, one set per quotation topic.
module ReviewsHelper
  ReviewTopic = Struct.new(:heading, :lede, :noun, keyword_init: true)

  REVIEW_TOPICS = {
    "novels" => ReviewTopic.new(heading: "On the novels", noun: "reviews of the novels",
                                lede: "What people have said about the novels."),
    "advice" => ReviewTopic.new(heading: "From readers", noun: "reviews from readers",
                                lede: "What readers have said about the TERRIBLE advice.")
  }.freeze

  def review_topic(topic)
    REVIEW_TOPICS.fetch(topic)
  end

  # The page of its topic's list a quotation is on, from its ReviewsSpot.
  def review_list_page(spot)
    (spot.index / ReviewsController::PER_PAGE) + 1
  end

  # Where to read the post a quotation is about, when its byline doesn't
  # already say: the site's copy of a Substack post, else the post itself.
  def review_about_link(quotation, site_post)
    return link_to(site_post.title, post_path_for(site_post)) if site_post
    return unless quotation.platform_name && quotation.comment_url.present? && quotation.post_title.present?

    url = quotation.post_url.to_s
    url.start_with?("https://") ? link_to(quotation.post_title, url) : quotation.post_title
  end
end
