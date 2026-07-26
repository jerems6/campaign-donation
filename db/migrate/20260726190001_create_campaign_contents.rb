# frozen_string_literal: true

# CampaignContent — one row per locale (D-02, D-05). Campaign bodies are
# separate rich texts per locale, never machine translation.
#
# `body` is an Action Text rich text and `cover_images` an Active Storage
# attachment, so neither needs a column here.
class CreateCampaignContents < ActiveRecord::Migration[8.1]
  def change
    create_table :campaign_contents do |t|
      t.references :campaign, null: false, foreign_key: true
      t.string :locale, null: false
      t.string :title, null: false
      t.string :subtitle
      t.string :video_url

      t.timestamps
    end

    add_index :campaign_contents, %i[campaign_id locale], unique: true
  end
end
