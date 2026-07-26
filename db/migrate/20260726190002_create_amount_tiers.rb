# frozen_string_literal: true

# AmountTier — the preset amount buttons on step 1 of the form (D-02, D-06).
# Amounts are ILS-only presets; the labels are stored per locale on the row
# rather than in a locale-scoped child table because there are only two.
class CreateAmountTiers < ActiveRecord::Migration[8.1]
  def change
    create_table :amount_tiers do |t|
      t.references :campaign, null: false, foreign_key: true
      t.bigint :amount_ils_minor, null: false
      t.string :label_en, null: false
      t.string :label_he, null: false
      t.integer :position, null: false

      t.timestamps
    end

    add_index :amount_tiers, %i[campaign_id position], unique: true
  end
end
