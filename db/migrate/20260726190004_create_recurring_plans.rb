# frozen_string_literal: true

# RecurringPlan — the donor's commitment for a 2..36 month recurring donation
# (D-02, D-03). The plan itself is never charged: each monthly charge is its own
# Donation row, created up front as `pending`. Donor details, privacy and the
# comment are copied onto every installment so a card renders without loading
# the plan; the dedication is not copied — it stays here (D-02).
class CreateRecurringPlans < ActiveRecord::Migration[8.1]
  def change
    create_table :recurring_plans do |t|
      t.references :campaign, null: false, foreign_key: true
      t.integer :months, null: false
      t.bigint :amount_minor, null: false
      t.string :currency, null: false
      t.string :privacy, null: false, default: "public_donation"
      t.text :comment

      # Donor details, D-06 step 2.
      t.string :donor_email, null: false
      t.string :donor_first_name, null: false
      t.string :donor_last_name, null: false
      t.string :donor_phone, null: false
      t.boolean :donor_receipt_name_differs, null: false, default: false
      t.string :donor_receipt_name
      t.string :donor_receipt_id_number
      t.boolean :donor_receipt_foreign_entity, null: false, default: false

      t.timestamps
    end
  end
end
