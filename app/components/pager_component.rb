# frozen_string_literal: true

# Numbered pages for the archive: first, last, and the current page with its
# neighbours, with gaps between. Keeps the topic and search in every link.
class PagerComponent < ViewComponent::Base
  def initialize(current:, total:, params: {})
    @current = current
    @total = total
    @params = params.compact_blank
  end

  attr_reader :current, :total

  def render?
    total > 1
  end

  def pages
    shown = (1..total).select { |n| n == 1 || n == total || (n - current).abs <= 1 }
    shown.each_with_object([]) do |n, list|
      list << :gap if list.any? && n - list.last > 1
      list << n
    end
  end

  def page_path(number)
    helpers.comfy_blog_posts_path(@params.merge(page: (number if number > 1)).compact)
  end
end
