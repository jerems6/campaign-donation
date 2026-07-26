# frozen_string_literal: true

# Dedication — "in honour of" / "in memory of" (D-02, D-06).
#
# Polymorphic because D-02 hangs a dedication off both a Donation (one-time)
# and a RecurringPlan (the commitment). One dedication per owner, enforced by
# the unique index — a plan's installments never carry a copy of their own.
class CreateDedications < ActiveRecord::Migration[8.1]
  def change
    create_table :dedications do |t|
      t.references :dedicatable, polymorphic: true, null: false, index: false
      t.string :dedication_type, null: false
      t.string :dedicatee_name, null: false
      t.string :recipient_name
      t.string :recipient_email, null: false
      t.text :personal_message

      t.timestamps
    end

    add_index :dedications, %i[dedicatable_type dedicatable_id], unique: true
  end
end
