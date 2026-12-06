# frozen_string_literal: true

# The redesign's menu bar: logo, labelled links, reading settings, dark mode,
# the Join menu, and a menu button that replaces the links on phones.
class SiteNavComponent < ViewComponent::Base
  def initialize(links:, join_items:)
    @links = links
    @join_items = join_items
  end

  attr_reader :links, :join_items

  def external_attrs(item)
    item.external ? { target: "_blank", rel: "noopener" } : {}
  end
end
