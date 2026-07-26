# frozen_string_literal: true

# Campaign — the fundraising target itself (DECISIONS.md D-02).
# The goal is ILS-only (D-04); accent_color is the per-campaign colour used for
# the progress-bar heart marker (D-11).
class CreateCampaigns < ActiveRecord::Migration[8.1]
  def change
    create_table :campaigns do |t|
      t.string :slug, null: false
      t.bigint :goal_ils_minor, null: false
      t.string :accent_color, null: false

      t.timestamps
    end

    add_index :campaigns, :slug, unique: true
  end
end
