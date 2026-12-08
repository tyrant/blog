# frozen_string_literal: true

# The redesign's new pages: About, press kit, newsletter, reviews and FAQ.
# Until switch-over they're a 404 for everyone but the previewing admin.
class PagesController < ApplicationController
  before_action :require_redesign

  def about; end

  def press
    @parts = BookPart.all
    @part_quotations = @parts.to_h { |part| [part.key, SubstackQuotation.about_part(part).first] }
  end

  def newsletter; end

  def reviews
    @novel_quotations = SubstackQuotation.for_reviews_page("novels")
    @advice_quotations = SubstackQuotation.for_reviews_page("advice")
  end

  def faq; end

  private

  def require_redesign
    head :not_found unless redesign?
  end
end
