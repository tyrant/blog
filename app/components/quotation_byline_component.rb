# frozen_string_literal: true

# A quotation's author line: their photo, their name linked to their profile,
# and where they said it. Photos are hotlinked from the platform's own image
# CDN, asked for at a small size.
class QuotationBylineComponent < ViewComponent::Base
  PHOTO_PX = 96 # fetched size; shown at 40px, so sharp on high-density screens
  # A photo already on Substack's image CDN: its options (often full size) then
  # the escaped original, e.g. .../image/fetch/$s_!x!,f_auto/https%3A%2F%2F...
  SUBSTACK_FETCH = %r{\Ahttps://substackcdn\.com/image/fetch/[^/]+/(https(?:%3A|:).+)\z}

  def initialize(quotation:)
    @quotation = quotation
  end

  attr_reader :quotation

  def name
    quotation.author_display_name || "A reader"
  end

  def named?
    quotation.author_display_name.present?
  end

  def initial
    name[/\p{Alnum}/].to_s.upcase
  end

  def profile_url
    https(quotation.author_profile_url)
  end

  def photo_src
    url = https(quotation.author_photo_url) or return nil
    host = URI.parse(url).host.to_s
    if (original = url[SUBSTACK_FETCH, 1])
      substack_fetch(CGI.unescape(original))
    elsif host.end_with?("amazonaws.com") && quotation.on_substack?
      substack_fetch(url)
    elsif host == "images.squarespace-cdn.com"
      "#{url}?format=100w"
    else
      url
    end
  rescue URI::InvalidURIError
    nil
  end

  # Where it was said: the comment on its platform ("Substack ↗"), else what
  # the quotation is about ("Part 1: …"), else nil.
  def source
    if quotation.platform_name && (url = https(quotation.comment_url))
      link_to("#{quotation.platform_name} ↗", url, target: "_blank", rel: "noopener")
    elsif quotation.post_title.present? && !quotation.on_substack?
      (url = https(quotation.post_url)) ? link_to(quotation.post_title, url) : quotation.post_title
    end
  end

  private

  def substack_fetch(url)
    "https://substackcdn.com/image/fetch/w_#{PHOTO_PX},h_#{PHOTO_PX},c_fill,f_auto,q_auto:good/#{CGI.escape(url)}"
  end

  def https(url)
    url.to_s.start_with?("https://") ? url : nil
  end
end
