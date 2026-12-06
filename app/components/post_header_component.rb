# frozen_string_literal: true

# The top of a post page: topics (plus Paid and NSFW), title, date, and a link
# into the admin for the signed-in admin.
class PostHeaderComponent < PostCardComponent
  def initialize(post:, nsfw_mode:, admin: false)
    super(post:, nsfw_mode:)
    @admin = admin
  end

  def admin?
    @admin
  end
end
