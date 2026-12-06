# frozen_string_literal: true

# Flips the signed-in admin between the classic design and the redesign preview.
class DesignPreviewsController < ApplicationController
  def update
    return head :not_found unless redesign_previewable?

    cookies.permanent[RedesignPreview::COOKIE] = params[:design] == "classic" ? "classic" : "redesign"
    redirect_back_or_to root_path
  end
end
