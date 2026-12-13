# frozen_string_literal: true

class Comfy::Admin::SubstackSyncConfigsController < Comfy::Admin::Cms::BaseController

  before_action :load_config

  def edit
  end

  def update
    if @config.update(config_params)
      flash[:success] = "Substack sync settings saved."
      redirect_to edit_comfy_admin_substack_sync_config_path
    else
      flash.now[:danger] = "Could not save: #{@config.errors.full_messages.to_sentence}"
      render :edit
    end
  end

  # Pull the subtitle + footer straight from an existing Substack draft/post.
  def recapture
    template = Substack::TemplateCapturer.execute(draft_id: params[:reference_draft_id])
    flash[:success] = "Re-captured #{template.size}-block template from draft #{params[:reference_draft_id]}."
  rescue => e
    flash[:danger] = "Re-capture failed: #{e.message}"
  ensure
    redirect_to edit_comfy_admin_substack_sync_config_path
  end

  # Verify the stored session cookie on demand and surface the result.
  def check_connection
    result = Substack::HealthCheck.execute
    case result.status
    when :ok
      flash[:success] = "Substack session cookie is valid."
    when :auth_failed
      flash[:danger] = "Substack rejected the session cookie — refresh it. (#{result.message})"
    else
      flash[:warning] = "Couldn't verify the session cookie: #{result.message}"
    end
    redirect_to edit_comfy_admin_substack_sync_config_path
  end

  # Drop one post from the "needs publishing" list once it's been Updated by hand
  # in Substack's editor.
  def dismiss_pending_publish
    SubstackPendingPublish.where(id: params[:id]).delete_all
    redirect_to edit_comfy_admin_substack_sync_config_path
  end

  def clear_pending_publishes
    SubstackPendingPublish.delete_all
    flash[:success] = "Cleared the needs-publishing list."
    redirect_to edit_comfy_admin_substack_sync_config_path
  end

  # Lists the main publication's Sections (name and id) from Substack, to pick
  # the one Whimsy posts file into.
  def lookup_sections
    sections = Substack::Client.new.sections
    if sections.empty?
      flash[:warning] = "Substack lists no Sections for #{@config.publication_host}. Make one in its settings first."
    else
      flash[:success] = "Sections: #{sections.map { |section| "#{section["name"]} (id #{section["id"]})" }.join(", ")}."
    end
  rescue => e
    flash[:danger] = "Couldn't look up the Sections: #{e.message}"
  ensure
    redirect_to edit_comfy_admin_substack_sync_config_path
  end

  # Full re-sync of every Substack-linked post on the prod worker.
  def sync_all
    SyncAllSubstackPostsJob.perform_later
    flash[:success] = "Re-syncing all Substack posts on the worker."
    redirect_to edit_comfy_admin_substack_sync_config_path
  end

  private

  def load_config
    @config = SubstackSyncConfig.instance
    # Drop posts already Updated in Substack (checked live) before listing them.
    SubstackPendingPublish.reconcile! if action_name == "edit"
    @pending_publishes = SubstackPendingPublish.oldest_first
  end

  def config_params
    params.require(:substack_sync_config).permit(:subtitle, :subtitle_variables_json, :footer_json_text, :quotation_rotation_enabled, :quotation_rotation_days, :reviews_draft_id,
                                                 :section_id, :section_name, :section_tag)
  end

end
