# frozen_string_literal: true

# Fetches the Substack profile photo of each quotation author who hasn't got one
# yet, for the site's quotation panels. Runs on the prod worker, whose Substack
# reads are allowed. An account Substack can't find gets a blank photo, so it
# isn't asked about again; other failures are retried on the next run.
class QuotationAuthorPhotosJob < ApplicationJob
  queue_as :default

  BATCH = 100
  PAUSE = 1 # second between profile reads, to go easy on Substack

  def perform
    client = Substack::Client.new
    authors_without_photos.each do |user|
      user.update_columns(photo_url: client.public_profile_by_handle(user.handle)["photo_url"].to_s)
      pause
    rescue Substack::Client::NotFound
      user.update_columns(photo_url: "")
    rescue Substack::Client::AuthError
      raise
    rescue Substack::Client::Error, JSON::ParserError, SocketError, Net::OpenTimeout, Net::ReadTimeout => e
      Rails.logger.warn("[QuotationAuthorPhotosJob] no photo for @#{user.handle}: #{e.message}")
    end
  end

  private

  def authors_without_photos
    SubstackUser.where(photo_url: nil).where.not(handle: [nil, ""])
      .where(id: SubstackQuotation.select(:substack_user_id)).order(:id).limit(BATCH)
  end

  def pause
    sleep PAUSE
  end
end
