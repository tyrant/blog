# frozen_string_literal: true

# Makes a post's card thumbnails and its body pictures' resized copies once
# it's saved, so no visitor waits while the server fetches an original from S3,
# resizes it and uploads the result.
class PostThumbnailsJob < ApplicationJob
  queue_as :default

  def perform(post_id)
    post = Comfy::Blog::Post.find_by(id: post_id) or return
    post.process_thumbnails
    post.process_content_images
  end
end
