# frozen_string_literal: true

# Donation — one record per charge (D-02, D-03). `recurring_plan_id` is nil for
# a one-time donation; for a recurring one it points at the plan and
# `installment_number` says which of the plan's N monthly charges this is.
#
# `fx_rate_to_ils` and `amount_ils_minor` are snapshots taken at creation so a
# later rate change never restates a historical donation (D-04). Phase 2 fills
# them; Phase 1 only guarantees the columns and their NOT NULL constraints.
class CreateDonations < ActiveRecord::Migration[8.1]
  def change
    create_table :donations do |t|
      t.references :campaign, null: false, foreign_key: true
      t.references :recurring_plan, foreign_key: true
      t.integer :installment_number
      t.date :scheduled_on, null: false
      t.bigint :amount_minor, null: false
      t.string :currency, null: false
      t.decimal :fx_rate_to_ils, precision: 18, scale: 8, null: false
      t.bigint :amount_ils_minor, null: false
      t.string :status, null: false, default: "pending"
      t.text :comment
      t.string :privacy, null: false, default: "public_donation"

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

    # The campaign page reads paid donations for one campaign, newest first.
    add_index :donations, %i[campaign_id status created_at]
    # Phase 3's worker reads pending installments that are due.
    add_index :donations, %i[status scheduled_on]
    # A plan cannot have two of the same installment.
    add_index :donations, %i[recurring_plan_id installment_number], unique: true
  end
end
