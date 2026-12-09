# frozen_string_literal: true

# Stores each Substack quotation author's ten most popular posts, for the
# quotation Notes to link one of at random. Runs daily but only refreshes
# authors last checked over a week ago, so each is re-read weekly, a new author
# is picked up within a day, and a run that stops partway carries on the next
# day. An account Substack can't find is stored as having no posts.
class QuotationAuthorTopPostsJob < ApplicationJob
  queue_as :default

  REFRESH_AFTER = 1.week
  PAUSE = 1 # second between authors (two reads each), to go easy on Substack

  def perform
    client = Substack::Client.new
    due_authors.each do |user|
      record(user, Substack::AuthorTopPosts.fetch(user, client: client))
    rescue Substack::Client::NotFound
      record(user, [])
    rescue Substack::Client::AuthError
      raise
    rescue Substack::Client::Error, JSON::ParserError, SocketError, Net::OpenTimeout, Net::ReadTimeout => e
      Rails.logger.warn("[QuotationAuthorTopPostsJob] no top posts for @#{user.handle}: #{e.message}")
    ensure
      pause
    end
  end

  private

  def due_authors
    SubstackUser.where.not(handle: [nil, ""])
      .where(id: SubstackQuotation.on_substack.select(:substack_user_id))
      .where("top_posts_checked_at IS NULL OR top_posts_checked_at < ?", REFRESH_AFTER.ago)
      .order(Arel.sql("top_posts_checked_at NULLS FIRST, id")).to_a
  end

  def record(user, posts)
    user.update_columns(top_posts: posts, top_posts_checked_at: Time.current)
  end

  def pause
    sleep PAUSE
  end
end
