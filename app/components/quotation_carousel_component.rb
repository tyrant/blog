# frozen_string_literal: true

# Reader quotations, one at a time, with previous and next buttons. Without
# JavaScript the track still scrolls sideways.
class QuotationCarouselComponent < ViewComponent::Base
  def initialize(quotations:)
    @quotations = quotations
  end

  attr_reader :quotations

  def render?
    quotations.any?
  end

  def author(quotation)
    quotation.substack_user&.name.presence || "A reader"
  end

  def text(quotation)
    quotation.quotation.to_s.squish
  end
end
