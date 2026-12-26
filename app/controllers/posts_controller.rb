class PostsController < Comfy::Blog::PostsController
  include AdminSession

  helper_method :admin_authenticated?

  QUOTATIONS = 50

  def index
    return redesign_index if redesign? && !request.format.rss?

    @show_other_books = true
    @only_paid_books = true

    scope =
      if params[:year]
        scope = @cms_site.blog_posts.published.for_year(params[:year])
        params[:month] ? scope.for_month(params[:month]) : scope
      else
        @cms_site.blog_posts.published
      end
  
    scope = scope.for_tag(params[:category]) if params[:category]
    scope = scope.includes(:tags).order(:published_at).reverse_order
  
    @blog_posts = comfy_paginate(scope, per_page: ComfyBlog.config.posts_per_page)
    render layout: ComfyBlog.config.app_layout
  end

  def show
    post_scope = @cms_site.blog_posts.published.where(slug: params[:slug])

    if post_scope.empty?
      post_id = PaperTrail::Version.where(item_type: "Comfy::Blog::Post")
        .where('object LIKE ?', "%slug: #{params[:slug]}%")
        .order(created_at: :desc)
        .first!
        &.item_id
      post = @cms_site.blog_posts.published.find(post_id)

      redirect_to comfy_blog_post_path(year: post.year, month: post.month, slug: post.slug) and return
    end

    @cms_post = if params[:year] && params[:month]
        post_scope.where(year: params[:year], month: params[:month])
      else
        post_scope
      end.first!
    # A tech blog post lives under /work.
    return redirect_to(@cms_post.url(relative: true), status: :moved_permanently) if @cms_post.work?

    @cms_layout = @cms_post.layout

    @yearly_random_posts = yearly_random_posts

    return render(layout: app_layout) unless redesign?

    show_nsfw = !@nsfw_options["banish"]
    @older = @cms_post.prev(nsfw: show_nsfw)
    @newer = @cms_post.nek(nsfw: show_nsfw)
    @quotations = SubstackQuotation.for_carousel(QUOTATIONS)
    @post_reviews = SubstackQuotation.about_post(@cms_post).to_a
    @wide_bg = true
    render "redesign/posts/show", layout: app_layout

  rescue ActiveRecord::RecordNotFound
    render cms_page: "/404", status: 404
  end

  def prev_nek
    @cms_post = Comfy::Blog::Post.includes(:tags)
                                 .find(params[:id])
    @possibly_all_tags = [
        nil,
        *Tag.public_names
            .nsfw_banished(@nsfw_options['banish'])
            .order(:name)
      ]
  end

  private

  # A random post from each year for the sidebar, newest year first. The draw is
  # kept for ten minutes, two to a year so each post's page can leave itself out.
  def yearly_random_posts
    drawn_ids = Rails.cache.fetch(["yearly_random_post_ids", @cms_site.id], expires_in: 10.minutes) do
      @cms_site.blog_posts.published.pluck(:id, :published_at).shuffle
               .group_by { |_id, published_at| published_at.year }
               .flat_map { |_year, posts| posts.first(2).map(&:first) }
    end

    @cms_site.blog_posts.published.where(id: drawn_ids - [@cms_post.id]).includes(:tags)
             .sort_by { drawn_ids.index(_1.id) }.uniq { _1.published_at.year }
             .sort_by { -_1.published_at.year }
  end

  def admin_authenticated?
    admin_signed_in?
  end

  # The redesign's archive: topic chips and a title search narrow it, and
  # hidden NSFW posts are left out here rather than hidden in the browser.
  def redesign_index
    @query = params[:q].to_s.strip
    @category = params[:category].presence
    scope = @cms_site.blog_posts.published.nsfw_banished(@nsfw_options["banish"])
    scope = scope.for_tag(@category) if @category
    scope = scope.text_matching(@query)
    @blog_posts = scope.includes(:tags).order(published_at: :desc)
                       .page(params[:page]).per(ComfyBlog.config.posts_per_page)
    @wide_bg = true
    render "redesign/posts/index", layout: ComfyBlog.config.app_layout
  end
end
