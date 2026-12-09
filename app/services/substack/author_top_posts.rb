# frozen_string_literal: true

module Substack
  # A Substack user's ten most popular posts on their own publication, as
  # Substack ranks them on its archive's "Top" tab: [{ "url", "title" }], or []
  # when they have no publication. For the quotation Notes' "send them some
  # love: <post>".
  module AuthorTopPosts
    module_function

    COUNT = 10

    def fetch(user, client: Client.new)
      profile = client.public_profile_by_handle(user.handle)
      subdomain = profile.dig("primaryPublication", "subdomain") or return []
      author_id = user.user_id || profile["id"]

      response = client.top_posts(subdomain)
      posts = response.is_a?(Hash) ? Array(response["posts"]) : Array(response)
      posts.select { |post| keep?(post, author_id) }.first(COUNT)
           .map { |post| { "url" => post["canonical_url"], "title" => post["title"].to_s } }
    end

    # Their own posts: a group publication carries other writers' too, and a
    # discussion thread isn't something to send people to.
    def keep?(post, author_id)
      return false unless post["canonical_url"].to_s.start_with?("https://")
      return false if post["type"] == "thread"

      bylines = Array(post["publishedBylines"])
      bylines.empty? || author_id.nil? || bylines.any? { |byline| byline["id"].to_i == author_id.to_i }
    end
  end
end
