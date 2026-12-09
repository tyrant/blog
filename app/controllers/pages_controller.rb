# frozen_string_literal: true

# The redesign's new pages: About, press kit, newsletter and FAQ.
class PagesController < ApplicationController
  before_action :require_redesign

  def about; end

  def press
    @parts = BookPart.all
    @part_quotations = @parts.to_h { |part| [part.key, SubstackQuotation.about_part(part).first] }
  end

  def newsletter; end

  def faq; end
end
