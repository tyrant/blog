# frozen_string_literal: true

# The redesign's front page: the latest posts first, then the series and
# reader quotations. Until switch-over, everyone but the previewing admin
# still gets the old redirect to the series page.
class HomeController < Comfy::Cms::BaseController
  LATEST = 11
  QUOTATIONS = 50

  def show
    return redirect_to apocalypse_path unless redesign?

    posts = @cms_site.blog_posts.published.nsfw_banished(@nsfw_options["banish"])
    @posts = posts.includes(:tags).order(published_at: :desc).limit(LATEST).to_a
    @post_count = posts.count
    @parts = BookPart.all
    @quotations = SubstackQuotation.for_carousel(QUOTATIONS)
    @wide_bg = true
  end
end
