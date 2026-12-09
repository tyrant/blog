# frozen_string_literal: true

# Each quotation author's most popular Substack posts, refreshed weekly, for the
# quotation Notes to link one of ("send them some love: <post>").
class AddTopPostsToSubstackUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :substack_users, :top_posts, :jsonb, default: [], null: false
    add_column :substack_users, :top_posts_checked_at, :datetime
  end
end
