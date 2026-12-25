# frozen_string_literal: true

class Comfy::Admin::QuotationsController < Comfy::Admin::Cms::BaseController

  # Quotations per admin list page — independent of the Substack Reviews page size.
  PER_PAGE = 20

  def index
    @quotation = SubstackQuotation.new
    load_quotations
    # The search form fetches just the list, to swap it in place.
    return render(partial: "results") if request.xhr?
    # A delete can empty the last page; land on the new last page instead.
    return redirect_to comfy_admin_quotations_path(page: @quotations.total_pages, **list_params) if @quotations.out_of_range? && @quotations.total_pages.positive?

    load_reviews_pages
  end

  def edit
    @quotation = SubstackQuotation.find(params[:id])
    # Linked from elsewhere (e.g. the Blizzard) without a page: open the quotation's own.
    params[:page] ||= list_page_for(@quotation)
    load_quotations
    load_reviews_pages
    render :index
  rescue ActiveRecord::RecordNotFound
    flash[:danger] = "Quotation not found."
    redirect_to comfy_admin_quotations_path
  end

  def create
    quotation = SubstackQuotation.new(typed_attributes)
    quotation.on_substack? ? quotation.populate_from_substack! : quotation.assign_attributes(about_attributes)
    quotation.save!
    QuotationAuthorPhotosJob.perform_later if quotation.substack_user && quotation.substack_user.photo_url.nil?
    flash[:success] = "Saved quotation#{(name = quotation.author_display_name) ? " by #{name}" : ""}."
    # New quotations append to the end — show the page it landed on.
    params[:page] = list_page_for(quotation)
  rescue Substack::Client::Busy => e
    back_to_form(quotation, e.message)
  rescue => e
    flash[:danger] = "Could not save quotation: #{e.message}"
  ensure
    redirect_to_list_page unless performed?
  end

  def update
    quotation = SubstackQuotation.find(params[:id])
    comment_changed = quotation.comment_url.to_s != params[:comment_url].to_s
    quotation.assign_attributes(typed_attributes)
    quotation.previewable = params[:previewable].present?
    # The form sends "0" when unticked, so an absent field (a form from before it existed) changes nothing.
    quotation.share = params[:share] == "1" if params.key?(:share)
    if !quotation.on_substack?
      quotation.assign_attributes(about_attributes)
    elsif comment_changed
      # A new comment re-resolves post and author from the comment itself.
      quotation.populate_from_substack!
    else
      # Blank (the cleared picker) unlinks the author.
      quotation.substack_user_id = params[:substack_user_id].presence if params.key?(:substack_user_id)
      if params.key?(:post_url)
        # Title and thumbnail are never typed — they come from the post the URL names.
        quotation.post_url = params[:post_url]
        quotation.post_url.present? ? quotation.populate_post_from_substack! : quotation.clear_post_metadata
      end
    end
    quotation.save!
    flash[:success] = "Quotation updated."
  rescue ActiveRecord::RecordNotFound
    flash[:danger] = "Quotation not found."
  rescue Substack::Client::Busy => e
    back_to_form(quotation, e.message)
  rescue => e
    flash[:danger] = "Could not update quotation: #{e.message}"
  ensure
    redirect_to_list_page unless performed?
  end

  def destroy
    SubstackQuotation.find(params[:id]).destroy
    flash[:success] = "Quotation deleted."
  rescue ActiveRecord::RecordNotFound
    flash[:danger] = "Quotation not found."
  ensure
    redirect_to_list_page
  end

  # Rebuild one Reviews page now, mirroring the current manual order.
  def sync_reviews
    page = params[:page].to_i
    if page.positive?
      SyncReviewsPageJob.perform_later(page)
      flash[:success] = "Syncing Reviews page #{page} on the worker."
    else
      flash[:danger] = "No Reviews page given."
    end
    redirect_to comfy_admin_quotations_path
  end

  # Resync every page that has been synced before, one job per page (the job's
  # concurrency limit runs them one after another). Never-synced pages — a
  # partly filled last page, say — are skipped until synced by hand.
  def sync_all_reviews
    config  = SubstackSyncConfig.instance
    pages   = (1..config.reviews_page_groups.size).to_a
    synced, skipped = pages.partition { |page| config.reviews_page_synced?(page) }
    synced.each { |page| SyncReviewsPageJob.perform_later(page) }
    flash[:success] = resync_message(synced, skipped)
    redirect_to comfy_admin_quotations_path
  end

  def reorder
    SubstackQuotation.move!(params.require(:id), params.require(:to))
    head :ok
  rescue ActiveRecord::RecordNotFound
    head :not_found
  end

  # Set the number of quotations per Substack Reviews page.
  def update_page_size
    config = SubstackSyncConfig.instance
    if config.update(reviews_page_size: params[:reviews_page_size])
      flash[:success] = "Reviews page size set to #{config.reviews_page_size}. Sync every page to apply."
    else
      flash[:danger] = "Could not set page size: #{config.errors.full_messages.to_sentence}."
    end
    redirect_to comfy_admin_quotations_path
  end

  private

  # What the form sets directly, whatever the platform. Topics are checkboxes
  # after a blank hidden field, so unticking them all still sends the key.
  def typed_attributes
    attrs = { quotation: params[:quotation], comment_url: params[:comment_url].presence }
    attrs[:platform] = params[:platform] if params.key?(:platform)
    attrs[:topics] = Array(params[:topics]) if params.key?(:topics)
    %i[author_name author_url author_image_url].each { |key| attrs[key] = params[key].presence if params.key?(key) }
    attrs
  end

  # A quotation from outside Substack says what it's about by hand: the post
  # fields a Substack one reads from Substack.
  def about_attributes
    { post_title: params[:about_title].presence, post_url: params[:about_url].presence, post_image_url: nil, post_id: nil }
  end

  def load_quotations
    @page_size  = SubstackSyncConfig.instance.reviews_page_size
    @search     = params[:q].to_s.strip
    @sort       = SubstackQuotation::SORTS.key?(params[:sort]) ? params[:sort] : "position"
    @direction  = params[:dir] == "desc" ? "desc" : "asc"
    @group      = params[:group] if SubstackQuotation::GROUPINGS.key?(params[:group])
    # Dragging only makes sense over the whole list in its manual order.
    @reorderable = @search.empty? && @group.nil? && @sort == "position" && @direction == "asc"
    # Ordering author groups by author turns the groups themselves around.
    group_direction = @group == @sort ? @direction : "asc"
    @quotations = comfy_paginate(SubstackQuotation.search(@search).includes(:substack_user)
                                                  .grouped_by(@group, group_direction).sorted_by(@sort, @direction),
                                 per_page: PER_PAGE)
    @quotation_groups = quotation_groups if @group
    # Searched or reordered results show each quotation's place in the full manual order.
    @order_numbers = SubstackQuotation.by_position.pluck(:id).each_with_index.to_h { |id, index| [id, index + 1] } unless @reorderable
  end

  # This page's quotations, one array per group, noting whether the first group began on an earlier page.
  def quotation_groups
    groups = @quotations.to_a.slice_when { |a, b| a.group_key != b.group_key }.to_a
    if groups.any? && @quotations.offset_value.positive?
      previous = @quotations.offset(@quotations.offset_value - 1).limit(1).to_a.first
      @first_group_continued = previous.group_key == groups.first.first.group_key
    end
    groups
  end

  # The search, order and grouping an edit, delete or redirect returns the list to.
  def list_params
    { q: params[:q].presence, sort: params[:sort].presence, dir: params[:dir].presence, group: params[:group].presence }.compact
  end
  helper_method :list_params

  def list_page_for(quotation)
    quotation.order_index.to_i / PER_PAGE + 1
  end

  def resync_message(synced, skipped)
    message = if synced.any?
                "Resyncing #{helpers.pluralize(synced.size, "synced Reviews page")} on the worker, one at a time."
              else
                "No Reviews pages have been synced yet, so none were resynced."
              end
    return message if skipped.empty?

    "#{message} Skipped never-synced #{"page".pluralize(skipped.size)} #{skipped.to_sentence} — sync by hand when ready."
  end

  # The form again with what was typed, to send once Substack answers.
  def back_to_form(quotation, message)
    flash.now[:danger] = message
    @quotation = quotation
    load_quotations
    load_reviews_pages
    render :index, status: :unprocessable_entity
  end

  def redirect_to_list_page
    redirect_to comfy_admin_quotations_path(page: params[:page].presence, **list_params)
  end

  # One row per Reviews page for the per-page Sync buttons: its draft (absent
  # until the syncer auto-creates it), whether its quotations changed since it
  # was last synced, and whether its last publish is waiting on a manual Update.
  def load_reviews_pages
    config     = SubstackSyncConfig.instance
    groups     = config.reviews_page_groups
    draft_ids  = config.reviews_page_ids
    # Clear pages you've since Updated in Substack before labelling them.
    SubstackPendingPublish.reconcile!(SubstackPendingPublish.where(draft_id: draft_ids.compact))
    pending    = SubstackPendingPublish.where(draft_id: draft_ids.compact).pluck(:draft_id).to_set
    listed     = config.reviews_listed_page_count(groups)

    @reviews_pages = groups.each_with_index.map do |group, i|
      draft_id = draft_ids[i]
      {
        number:    i + 1,
        size:      group.size,
        draft_url: draft_id && config.draft_editor_url(draft_id),
        changed:   config.reviews_page_changed?(i + 1, group, listed),
        pending:   pending.include?(draft_id.to_i)
      }
    end
  end

end
