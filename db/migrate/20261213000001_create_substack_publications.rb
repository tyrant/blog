# frozen_string_literal: true

# Substack publications posts sync to besides the main one, Sexyverse Advice
# (whose settings stay on substack_sync_configs, as the Reviews pages and the
# Blizzard use them too). The first is the tech blog, "work": posts tagged Tech
# sync there, recorded on each post as a "Substack WORK" categorization.
class CreateSubstackPublications < ActiveRecord::Migration[8.0]
  def change
    create_table :substack_publications do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.string :publication_host
      t.string :category_label, null: false
      t.text :subtitle
      t.text :subtitle_variables_json
      t.jsonb :footer_json
      t.timestamps
    end
    add_index :substack_publications, :key, unique: true
    add_index :substack_publications, :category_label, unique: true

    reversible do |direction|
      direction.up do
        execute <<~SQL
          INSERT INTO substack_publications (key, name, category_label, created_at, updated_at)
          VALUES ('work', 'Why won''t it just WORK?', 'Substack WORK', now(), now())
        SQL
      end
    end
  end
end
