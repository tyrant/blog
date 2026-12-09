# frozen_string_literal: true

# The site's Reviews: the first few on each topic, each topic's whole list a
# page at a time (/reviews?type=novels), and each quotation on its own page.
class ReviewsController < ApplicationController
  PER_PAGE = 24
  PREVIEW_COUNT = 9

  Section = Struct.new(:topic, :quotations, :total)

  before_action :require_redesign

  def index
    return topic_index if params[:type].present?

    @sections = SubstackQuotation::TOPICS.keys.map do |topic|
      scope = SubstackQuotation.for_reviews_page(topic)
      Section.new(topic, scope.limit(PREVIEW_COUNT).to_a, scope.count)
    end
  end

  def show
    @quotation = SubstackQuotation.on_reviews_pages.includes(:substack_user).find(params[:id])
    @topic = SubstackQuotation::TOPICS.keys.find { @quotation.topics.include?(it) }
    siblings = SubstackQuotation.for_reviews_page(@topic)
    @previous = siblings.placed_before(@quotation).reorder(position: :desc, id: :desc).first
    @next = siblings.placed_after(@quotation).first
    @list_page = (siblings.placed_before(@quotation).count / PER_PAGE) + 1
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
