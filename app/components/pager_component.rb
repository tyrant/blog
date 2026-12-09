# frozen_string_literal: true

# Numbered pages for a list: first, last, and the current page with its
# neighbours, with gaps between. Keeps the list's filters in every link.
# Defaults to the blog archive, newest first.
class PagerComponent < ViewComponent::Base
  def initialize(current:, total:, params: {}, route: :comfy_blog_posts_path, labels: %w[Newer Older])
    @current = current
    @total = total
    @params = params.compact_blank
    @route = route
    @previous_label, @next_label = labels
  end

  attr_reader :current, :total, :previous_label, :next_label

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
    helpers.public_send(@route, @params.merge(page: (number if number > 1)).compact)
  end
end
