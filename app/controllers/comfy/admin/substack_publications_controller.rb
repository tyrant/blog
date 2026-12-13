# frozen_string_literal: true

# Settings for a Substack publication besides the main one (so far the tech
# blog): its address, subtitle and footer templates.
class Comfy::Admin::SubstackPublicationsController < Comfy::Admin::Cms::BaseController

  before_action :load_publication

  def edit
  end

  def update
    if @publication.update(publication_params)
      flash[:success] = "#{@publication.name} settings saved."
      redirect_to edit_comfy_admin_substack_publication_path(@publication)
    else
      flash.now[:danger] = "Could not save: #{@publication.errors.full_messages.to_sentence}"
      render :edit
    end
  end

  # Takes the footer from a draft on the publication written just to hold it.
  def recapture
    template = Substack::TemplateCapturer.execute(draft_id: params[:reference_draft_id], target: @publication)
    flash[:success] = "Captured a #{template.size}-block footer from draft #{params[:reference_draft_id]}."
  rescue => e
    flash[:danger] = "Capture failed: #{e.message}"
  ensure
    redirect_to edit_comfy_admin_substack_publication_path(@publication)
  end

  private

  def load_publication
    @publication = SubstackPublication.find(params[:id])
  end

  def publication_params
    params.require(:substack_publication).permit(:name, :publication_host, :subtitle, :subtitle_variables_json, :footer_json_text)
  end

end
