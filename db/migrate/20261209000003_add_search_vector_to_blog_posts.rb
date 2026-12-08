# frozen_string_literal: true

# Full-text search over each post's title and the free part of its text, kept
# up to date by Postgres itself: the CMS rewrites content_cache with
# update_column, which skips Rails callbacks.
class AddSearchVectorToBlogPosts < ActiveRecord::Migration[8.0]
  # Title words rank above body words. The body is cut at the paywall marker
  # (<hr class="paywall">), then stripped of tags and entities.
  SEARCH_VECTOR = <<~SQL.squish
    setweight(to_tsvector('english'::regconfig, coalesce(title, '')), 'A') ||
    setweight(to_tsvector('english'::regconfig,
      regexp_replace(regexp_replace(regexp_replace(coalesce(content_cache, ''),
        '<hr[^>]*paywall.*', '', 'i'),
        '<[^>]+>', ' ', 'g'),
        '&[#a-zA-Z0-9]+;', ' ', 'g')), 'B')
  SQL

  def change
    add_column :comfy_blog_posts, :search_vector, :virtual, type: :tsvector, as: SEARCH_VECTOR, stored: true
    add_index :comfy_blog_posts, :search_vector, using: :gin
  end
end
