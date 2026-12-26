# frozen_string_literal: true

# Reconciles the "Reviews" dropdown in the Substack publication's nav bar with the
# Reviews pages, in SubstackSyncConfig#reviews_page_ids order, as many as the page
# lists show (page_count; by default SubstackSyncConfig#reviews_listed_page_count).
# The dropdown is one nav item (a "group" to Substack) with the pages as its
# sub-items. Up to SHOW_ALL_MAX pages get a sub-item each; beyond that only the
# first and last EDGE_COUNT do, with ellipses bridging the gap:
# "Reviews Page 1", "2", "3...", "...18", "19", "20".
# Reads the current nav (from the settings page preload) and matches items to pages by
# post_id (a page's draft id is its post id once published), then:
#   - creates the dropdown if there isn't one,
#   - creates a sub-item for any page missing one, moves in any left outside the
#     dropdown, and retitles any whose place in the list has changed,
#   - prunes stale Reviews items (no longer a current page, or a page now elided)
#     and any repeats of a page in the dropdown,
#   - puts the sub-items in reviews_page_ids order.
# Only ever touches Reviews items: other nav items stay as they are, and any
# others put in the dropdown stay ahead of the pages. The dropdown itself can be
# renamed or moved in Substack, as it's known by the pages in it.
# Runs after ReviewsPageSyncer. Returns the post ids it created an item for.
module Substack
  class NavSyncer
    include ServiceInterface

    arguments client: nil, config: nil, page_count: nil

    GROUP_TITLE   = "Reviews"
    REVIEWS_TITLE = /\AReviews Page \d+\z/
    EDGE_COUNT    = 3
    SHOW_ALL_MAX  = EDGE_COUNT * 2
    REVIEWS_SLUG  = /\Areviews(-page-\d+)?\z/

    def execute
      @config ||= SubstackSyncConfig.instance
      @page_count ||= @config.reviews_listed_page_count
      page_ids = @config.reviews_page_ids.first(@page_count).map(&:to_i)
      return [] if page_ids.empty?

      @client ||= Substack::Client.new(publication_host: @config.publication_host)
      items = @client.navigation_bar_items
      group_id = reviews_group_id(items, page_ids) || @client.create_nav_group(title: GROUP_TITLE).fetch("id")

      shown = shown_indexes(page_ids.size)
      created = []
      sub_item_ids = shown.map do |index|
        current = item_for(page_ids[index], page_url(index), items, group_id)
        next bring_up_to_date(current, index, page_ids.size, group_id) if current

        created << page_ids[index]
        @client.create_nav_item(link_title: title_for(index, page_ids.size), link_url: page_url(index),
                                parent_id: group_id).fetch("id")
      end

      stale = prune_stale(items, page_ids, shown) + prune_repeats(items, shown, page_ids, group_id, sub_item_ids)
      reorder(items - stale, group_id, sub_item_ids)
      created
    end

    private

    # The dropdown already holding Reviews pages, else one with its title.
    def reviews_group_id(items, page_ids)
      groups = items.select { |item| item["is_group"] }
      parent_ids = items.select { |item| page_ids.include?(post_id(item)) || reviews_item?(item) }.pluck("parent_id")
      group = groups.find { |item| parent_ids.include?(item["id"]) } ||
              groups.find { |item| item["link_title"] == GROUP_TITLE }
      group && group["id"]
    end

    # Indexes of the pages that get a nav item: all of them when few, else the
    # first and last EDGE_COUNT.
    def shown_indexes(count)
      return (0...count).to_a if count <= SHOW_ALL_MAX

      (0...EDGE_COUNT).to_a + ((count - EDGE_COUNT)...count).to_a
    end

    # A page's nav item, the one in the dropdown if it has another elsewhere.
    def item_for(page_id, url, items, group_id)
      matches = items.select { |item| links_to?(item, page_id, url) }
      matches.find { |item| item["parent_id"] == group_id } || matches.first
    end

    # Move an item into the dropdown and retitle it, as needed. Returns its id.
    def bring_up_to_date(item, index, count, group_id)
      title = title_for(index, count)
      @client.move_nav_item_to_group(item["id"], group_id) if item["parent_id"] != group_id
      @client.update_nav_item(item["id"], link_title: title, link_url: page_url(index)) if item["link_title"] != title
      item["id"]
    end

    # Page 1 is the full "Reviews Page 1"; the rest are bare numbers ("2", "3", …).
    # When pages are elided, the items either side of the gap carry the ellipsis.
    def title_for(index, count)
      return "Reviews Page 1" if index.zero?

      number = (index + 1).to_s
      return number if count <= SHOW_ALL_MAX

      case index
      when EDGE_COUNT - 1     then "#{number}..."
      when count - EDGE_COUNT then "...#{number}"
      else number
      end
    end

    # Delete Reviews items not in the shown set: a removed/recreated page, or a page
    # now elided from the middle. Conservative: only items we recognise as ours (by
    # title/slug, or pointing at a current page) — never other custom items.
    def prune_stale(items, page_ids, shown)
      wanted = page_ids.values_at(*shown)
      stale = items.select do |item|
        pid = post_id(item)
        pid && wanted.exclude?(pid) && (page_ids.include?(pid) || reviews_item?(item))
      end
      stale.each { |item| @client.delete_nav_item(item["id"]) }
    end

    # Delete a page's extra items in the dropdown, keeping the one in use. Any the
    # author has put elsewhere in the nav are theirs to keep.
    def prune_repeats(items, shown, page_ids, group_id, sub_item_ids)
      repeats = items.select do |item|
        item["parent_id"] == group_id && sub_item_ids.exclude?(item["id"]) &&
          shown.any? { |index| links_to?(item, page_ids[index], page_url(index)) }
      end
      repeats.each { |item| @client.delete_nav_item(item["id"]) }
    end

    # Put the dropdown's pages in order, after anything else in it. Substack ranks
    # the items under one parent at a time, so only the dropdown's own are sent.
    # No-op when already in order.
    def reorder(items, group_id, sub_item_ids)
      current = items.select { |item| item["parent_id"] == group_id }.sort_by { |item| item["sibling_rank"].to_i }.pluck("id")
      desired = (current - sub_item_ids) + sub_item_ids
      @client.reorder_nav_items(desired) if desired.size > 1 && desired != current
    end

    # By post, or by plain link when Substack hasn't matched the link to a post.
    def links_to?(item, page_id, url)
      post_id(item) ? post_id(item) == page_id : item["link_url"] == url
    end

    def post_id(item)
      item["post_id"]&.to_i
    end

    def reviews_item?(item)
      item["link_title"].to_s.match?(REVIEWS_TITLE) || item.dig("post", "slug").to_s.match?(REVIEWS_SLUG)
    end

    def page_url(index)
      "https://#{@config.publication_host}/p/#{SubstackSyncConfig.reviews_page_slug(index + 1)}"
    end
  end
end
