# frozen_string_literal: true

# The newest post as a big card: wide picture, topics, title, excerpt and a
# sticker saying it's new (or just the latest, once it's a month old).
class LeadPostComponent < PostCardComponent
  NEW_FOR = 30.days

  # How wide the picture shows: the window less the wrap's 1rem padding each
  # side and the card's borders on phones; 7/12 of the wrap beside the sidebar
  # above 48rem; about 40rem once the wrap stops growing at 75rem.
  SIZES = "(max-width: 48rem) calc(100vw - 2.25rem), (max-width: 75rem) calc((100vw - 5.75rem) * 7 / 12), 40rem"

  def sticker
    post.published_at > NEW_FOR.ago ? "NEW!" : "Latest"
  end

  def picture_src
    @picture_src ||= image_url(*Comfy::Blog::Post::LEAD_IMAGE_SIZE)
  end

  # The 1100 px picture and an 800 px copy for the screens that need less:
  # 2× phones (650–790 px) and ordinary desktops (540–640 px). 3× phones need
  # about 1100. Nil when there's only one picture to offer, such as a hotlink.
  def picture_srcset
    small = image_url(*Comfy::Blog::Post::LEAD_SMALL_IMAGE_SIZE)
    return if small == picture_src

    "#{small} #{Comfy::Blog::Post::LEAD_SMALL_IMAGE_SIZE.first}w, " \
      "#{picture_src} #{Comfy::Blog::Post::LEAD_IMAGE_SIZE.first}w"
  end
end
