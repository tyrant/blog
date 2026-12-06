# frozen_string_literal: true

# The newest post as a big card: wide picture, topics, title, excerpt and a
# sticker saying it's new (or just the latest, once it's a month old).
class LeadPostComponent < PostCardComponent
  NEW_FOR = 30.days

  def sticker
    post.published_at > NEW_FOR.ago ? "NEW!" : "Latest"
  end
end
