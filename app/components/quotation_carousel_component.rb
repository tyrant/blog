# frozen_string_literal: true

# Reader quotations, one at a time, with previous, play/pause and next buttons.
# It moves on by itself every few seconds until paused. Without JavaScript the
# track still scrolls sideways.
class QuotationCarouselComponent < ViewComponent::Base
  INTERVAL = 10.seconds
  # The link beside the mascot to a topic's full list of reviews, by topic.
  ALL_REVIEWS = { "novels" => "All book reviews", "advice" => "All advice reviews" }.freeze

  # all_reviews: the topic whose full list the panel links to, if any.
  def initialize(quotations:, all_reviews: nil)
    @quotations = quotations
    @all_reviews = all_reviews
  end

  attr_reader :quotations, :all_reviews

  def all_reviews_label
    ALL_REVIEWS.fetch(all_reviews) if all_reviews
  end

  def render?
    quotations.any?
  end

  def text(quotation)
    quotation.quotation.to_s.squish
  end

  # "#12", the number the admin list knows it by, linking to its own Reviews
  # page when it has one.
  def number(quotation)
    return unless (place = quotation.place)

    label = "##{place}"
    return tag.span(label, class: "rd-quote__num") unless quotation.on_reviews_pages?

    link_to label, helpers.review_page_path(quotation), class: "rd-quote__num",
                                                        aria: { label: "Review #{label} on its own page" }
  end

  # The link a quotation cut short ends with (see clamp_controller.ts). Only
  # one with a page of its own can be cut, so the rest is a click away.
  def read_more(quotation)
    return unless quotation.on_reviews_pages?

    label = ["Read more of", ("review ##{quotation.place}" if quotation.place), "on its own page"].compact.join(" ")
    tag.span(class: "rd-quote__more", hidden: true) do
      safe_join([" ", link_to(helpers.review_page_path(quotation), aria: { label: label }) do
        safe_join(["Read more ", tag.span("›", aria: { hidden: true })])
      end])
    end
  end
end
