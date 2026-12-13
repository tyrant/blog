# frozen_string_literal: true

# Menu data for the redesign's shared frame: menu bar, Join menu and footer.
module RedesignHelper
  SiteLink = Struct.new(:label, :path, :current, keyword_init: true)
  JoinItem = Struct.new(:label, :note, :url, :external, keyword_init: true)

  def redesign_nav_links
    [["Books", apocalypse_path], ["Blog", comfy_blog_posts_path], ["Reviews", reviews_page_path], ["About", about_page_path]].map do |label, path|
      SiteLink.new(label:, path:, current: request.path.start_with?(path))
    end
  end

  def join_menu_items
    [
      JoinItem.new(label: "New posts by email", note: "Free, on Substack", url: SiteLinks.substack_subscribe, external: true),
      JoinItem.new(label: "Part 1 of the novel", note: "Free ebook by email", url: landing_index_path, external: false),
      JoinItem.new(label: "Paid subscription", note: "On Substack", url: SiteLinks.substack_subscribe, external: true),
      (JoinItem.new(label: "Patreon", note: "Paid tiers", url: SiteLinks::PATREON, external: true) if SiteLinks::PATREON)
    ].compact
  end

  # This post's copies on other platforms, as [platform, url] pairs.
  def post_copies(post)
    [["Substack", post.substack_url], ["Patreon", post.patreon_url], ["Medium", post.medium_url]]
      .select { |_, url| url.present? }
  end

  def post_path_for(post)
    return work_post_path_for(post) if post.work?

    public_blog_post_path(year: post.year, month: post.month, slug: post.slug)
  end

  def nsfw_mode(nsfw_options)
    return "hide" if nsfw_options["banish"]

    nsfw_options["always"] ? "show" : "blur"
  end
end
