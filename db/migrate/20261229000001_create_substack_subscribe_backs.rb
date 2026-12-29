# frozen_string_literal: true

# People who newly subscribed to the owner on Substack, and what came of
# subscribing back to each; plus the feature's switch and progress.
class CreateSubstackSubscribeBacks < ActiveRecord::Migration[8.0]
  def change
    create_table :substack_subscribe_backs do |t|
      t.bigint :user_id, null: false
      t.string :handle
      t.string :name
      t.string :status, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.string :error
      t.string :publication_name
      t.string :publication_subdomain
      t.timestamps
    end
    add_index :substack_subscribe_backs, :user_id, unique: true
    add_index :substack_subscribe_backs, :status

    change_table :substack_sync_configs, bulk: true do |t|
      t.boolean :subscribe_back_enabled, null: false, default: false
      t.datetime :subscribe_back_scanned_at
      t.string :subscribe_back_error
    end
  end
end
