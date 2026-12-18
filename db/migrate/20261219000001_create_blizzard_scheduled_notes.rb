# frozen_string_literal: true

# Blizzard Notes scheduled on Substack (a draft with a publish time), tracked
# until a check after their time finds them live, or gone because they were
# cancelled on Substack.
class CreateBlizzardScheduledNotes < ActiveRecord::Migration[8.0]
  def change
    create_table :blizzard_scheduled_notes do |t|
      t.string :kind, null: false
      t.bigint :categorization_id
      t.string :uid
      t.bigint :quotation_id
      t.bigint :substack_id, null: false
      t.string :url, null: false
      t.datetime :trigger_at, null: false
      t.string :status, null: false, default: "scheduled"
      t.text :text
      t.datetime :checked_at
      t.timestamps
    end
    add_index :blizzard_scheduled_notes, :substack_id, unique: true
    add_index :blizzard_scheduled_notes, [:status, :trigger_at]
  end
end
