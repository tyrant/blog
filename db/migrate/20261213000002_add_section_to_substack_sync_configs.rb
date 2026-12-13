# frozen_string_literal: true

# The Section of the main publication that Whimsy posts sync into ("How to
# believe your own BS"), and where a synced draft's editor lives, so the
# needs-publishing list can link drafts on other publications.
class AddSectionToSubstackSyncConfigs < ActiveRecord::Migration[8.0]
  def change
    add_column :substack_sync_configs, :section_id, :bigint
    add_column :substack_sync_configs, :section_name, :string
    add_column :substack_sync_configs, :section_tag, :string, default: "Whimsy", null: false
    add_column :substack_pending_publishes, :publication_host, :string
  end
end
