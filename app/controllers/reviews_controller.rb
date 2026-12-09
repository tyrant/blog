# frozen_string_literal: true

# The site's Reviews: the first few on each topic, each topic's whole list a
# page at a time (/reviews?type=novels), and each quotation on its own page.
class ReviewsController < ApplicationController
  PER_PAGE = 24
  PREVIEW_COUNT = 9
  NOVEL_PANEL = "novel-review" # the Turbo frame holding a novel page's review

  Section = Struct.new(:topic, :quotations, :total)

  before_action :require_redesign

  def index
    return topic_index if params[:type].present?

    @sections = SubstackQuotation::TOPICS.keys.map do |topic|
      scope = SubstackQuotation.for_reviews_page(topic)
      Section.new(topic, scope.limit(PREVIEW_COUNT).to_a, scope.count)
    end
  end

  # Also answers the Previous and Next buttons under a novel page's review,
  # which swap just that panel (a Turbo frame) for the next one along.
  def show
    @quotation = SubstackQuotation.on_reviews_pages.includes(:substack_user).find(params[:id])
    @topic = SubstackQuotation::TOPICS.keys.find { @quotation.topics.include?(it) }
    @spot = @quotation.reviews_spot(@topic)
    if turbo_frame_request_id == NOVEL_PANEL
      return render(partial: "redesign/books/review", locals: { quotation: @quotation, spot: @spot, topic: @topic })
    end

    @about_post = Comfy::Blog::Post.published.mirrored_on_substack_at(@quotation.post_url) if @quotation.on_substack?
  end

  private

  def topic_index
    @topic = params[:type]
    return redirect_to(reviews_page_path) unless SubstackQuotation::TOPICS.key?(@topic)

    @quotations = SubstackQuotation.for_reviews_page(@topic).page(params[:page]).per(PER_PAGE)
    return redirect_to(reviews_page_path(type: @topic)) if @quotations.current_page > 1 && @quotations.empty?

    render :topic
  end
end
