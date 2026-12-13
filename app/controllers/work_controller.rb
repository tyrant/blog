# frozen_string_literal: true

# The tech blog: posts tagged Tech, under /work in a plain layout of their own.
# It's G-rated and for a professional audience, so its pages link only to each
# other and the tech blog's own Substack, never to the rest of the site (which
# may link here).
class WorkController < Comfy::Cms::BaseController
  layout "work"

  def index
    @posts = posts.includes(:tags).order(published_at: :desc).page(params[:page]).per(ComfyBlog.config.posts_per_page)
  end

  def show
    @post = @cms_site.blog_posts.published.find_by!(year: params[:year], month: params[:month], slug: params[:slug])
    return redirect_to(@post.url(relative: true), status: :moved_permanently) unless @post.work?

    @older = posts.where(published_at: ...@post.published_at).order(published_at: :desc).first
    @newer = posts.where("comfy_blog_posts.published_at > ?", @post.published_at).order(published_at: :asc).first
  rescue ActiveRecord::RecordNotFound
    render "work/not_found", status: :not_found
  end

  def feed
    @posts = posts.order(published_at: :desc).limit(20)
  end

  private

  def posts
    @cms_site.blog_posts.published.for_tag(Tag::TECH)
  end
end
