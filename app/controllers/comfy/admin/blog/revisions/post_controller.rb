# frozen_string_literal: true

class Comfy::Admin::Blog::Revisions::PostController < Comfy::Admin::Cms::Revisions::BaseController

  def show
    @current_content = @record.fragments.each_with_object({}) do |b, c|
      c[b.identifier] = b.content
    end
    # Older revisions were stored as YAML, with symbol keys; newer ones as
    # JSON, which loads with string keys. Either way, look fragments up alike.
    fragments = Array(@revision.data["fragments_attributes"]).map(&:with_indifferent_access)
    @versioned_content = @record.fragments.each_with_object({}) do |b, c|
      c[b.identifier] = fragments.detect { |r| r[:identifier] == b.identifier }&.[](:content)
    end

    render "comfy/admin/cms/revisions/show"
  end

private

  def load_record
    @record = @site.blog_posts.find(params[:blog_post_id])
  rescue ActiveRecord::RecordNotFound
    flash[:danger] = I18n.t("comfy.admin.cms.revisions.record_not_found")
    redirect_to comfy_admin_blog_posts_path(@site)
  end

  def record_path
    edit_comfy_admin_blog_post_path(@site, @record)
  end

end
