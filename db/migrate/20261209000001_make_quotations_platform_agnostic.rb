# frozen_string_literal: true

# Quotations can now come from Medium or from nowhere online (a blurb, an email),
# not only Substack comments, and say what they're about.
class MakeQuotationsPlatformAgnostic < ActiveRecord::Migration[8.0]
  def up
    add_column :substack_quotations, :platform, :string, null: false, default: "substack"
    add_column :substack_quotations, :topics, :string, array: true, null: false, default: []
    # The author of a quotation from outside Substack, or an override for a Substack one.
    add_column :substack_quotations, :author_name, :string
    add_column :substack_quotations, :author_url, :string
    add_column :substack_quotations, :author_image_url, :string
    change_column_null :substack_quotations, :comment_url, true
    add_column :substack_users, :photo_url, :string

    # Nearly every quotation so far is a comment on the advice posts; the few
    # about the novels get re-tagged by hand.
    execute "UPDATE substack_quotations SET topics = '{advice}'"
  end

  def down
    remove_column :substack_users, :photo_url
    change_column_null :substack_quotations, :comment_url, false
    remove_column :substack_quotations, :author_image_url
    remove_column :substack_quotations, :author_url
    remove_column :substack_quotations, :author_name
    remove_column :substack_quotations, :topics
    remove_column :substack_quotations, :platform
  end
end
