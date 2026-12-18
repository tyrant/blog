# frozen_string_literal: true

# Post-body pictures as readers get them. Authors upload originals (PNGs of up
# to 10 MB); readers get a WebP at most 1400 px wide, twice the 44rem article
# column, and phones get a smaller copy through srcset. Width and height are set
# so the text doesn't jump as pictures arrive, the first picture is fetched
# first, and the rest wait until they're scrolled near. GIFs keep their original
# so any animation still plays.
class PostContentImages
  MAX_WIDTH = 1400
  # A phone's column is 330–400 px: 800 px covers it on a 2× screen, 1200 px on
  # a 3× one (Chrome won't take a copy even slightly narrower than it needs).
  PHONE_WIDTHS = [800, 1200].freeze
  # How wide the picture shows: the 44rem column, or the window less the 1rem
  # padding each side. An img-full picture spans the whole window below 64rem.
  SIZES = "(min-width: 46rem) 44rem, calc(100vw - 2rem)"
  FULL_BLEED_SIZES = "(min-width: 64rem) 44rem, 100vw"

  # "webp" must be a string, not :webp. A variant's URL carries its settings as
  # JSON, which turns :webp into "webp", and ActiveStorage files each copy under
  # a digest of the settings. With :webp, the copy made ahead of time and the
  # one a reader's request asks for get different digests, so the first reader
  # waits while a second copy is made and the first one is never used.
  def self.variant(blob, width = MAX_WIDTH)
    blob.variant(resize_to_limit: [width, nil], format: "webp", saver: { quality: 80 })
  end

  # The copies a picture gets: the phone widths narrower than the original,
  # then the 1400 px one. Without a known width, only the 1400 px one.
  def self.widths(blob)
    original = blob.metadata["width"].to_i
    return [MAX_WIDTH] unless original.positive?

    PHONE_WIDTHS.select { _1 < original } + [MAX_WIDTH]
  end

  def self.resizable?(blob)
    blob.variable? && blob.content_type != "image/gif"
  end

  # The uploaded blobs behind the pictures in some post HTML, keyed by src.
  def self.blobs_by_src(images)
    ids = images.map { _1["src"].to_s }.uniq
                .select { Comfy::Blog::Post.active_storage_url?(_1) }
                .to_h { [_1, Comfy::Blog::Post.blob_id_from_src(src: _1)] }.compact
    found = ActiveStorage::Blob.where(id: ids.values.uniq).index_by(&:id)
    ids.transform_values { found[_1] }.compact
  end

  def self.blobs(html)
    blobs_by_src(Nokogiri::HTML.fragment(html.to_s).css("img")).values.uniq
  end

  def initialize(html)
    @fragment = Nokogiri::HTML.fragment(html.to_s)
  end

  def to_html
    images = @fragment.css("img").reject { Comfy::Blog::Post.a_bloody_emoji?(_1) }
    blobs = self.class.blobs_by_src(images)
    images.each_with_index do |img, index|
      blob = blobs[img["src"].to_s]
      resize(img, blob) if blob && self.class.resizable?(blob)
      if index.zero?
        img["fetchpriority"] ||= "high"
      else
        img["loading"] ||= "lazy"
      end
      img["decoding"] ||= "async"
    end
    @fragment.to_html
  end

  private

  def resize(img, blob)
    img["src"] = path(blob, MAX_WIDTH)
    widths = self.class.widths(blob)
    if widths.size > 1
      largest = [blob.metadata["width"].to_i, MAX_WIDTH].min
      img["srcset"] = widths.map { "#{path(blob, _1)} #{[_1, largest].min}w" }.join(", ")
      img["sizes"] = img["class"].to_s.split.include?("img-full") ? FULL_BLEED_SIZES : SIZES
    end
    return if img["width"] || img["height"] || img["style"].to_s.match?(/\b(width|height)\s*:/)

    width, height = blob.metadata.values_at("width", "height")
    return unless width.to_i.positive? && height.to_i.positive?

    scale = [MAX_WIDTH.fdiv(width), 1].min
    img["width"] = (width * scale).round
    img["height"] = (height * scale).round
  end

  def path(blob, width)
    Rails.application.routes.url_helpers.rails_representation_path(self.class.variant(blob, width), only_path: true)
  end
end
