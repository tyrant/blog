# frozen_string_literal: true

# Makes a post's card thumbnails once it's saved, so no visitor waits while the
# server fetches the original from S3, resizes it and uploads the result.
class PostThumbnailsJob < ApplicationJob
  queue_as :default

  def perform(post_id)
    Comfy::Blog::Post.find_by(id: post_id)&.process_thumbnails
  end
end
