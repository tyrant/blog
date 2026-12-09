# frozen_string_literal: true

# Reader quotations, one at a time, with previous, play/pause and next buttons.
# It moves on by itself every few seconds until paused. Without JavaScript the
# track still scrolls sideways.
class QuotationCarouselComponent < ViewComponent::Base
  INTERVAL = 10.seconds

  def initialize(quotations:)
    @quotations = quotations
  end

  attr_reader :quotations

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
end
