# frozen_string_literal: true

class AddShareToSubstackQuotations < ActiveRecord::Migration[8.0]
  def change
    add_column :substack_quotations, :share, :boolean, default: true, null: false
  end
end
