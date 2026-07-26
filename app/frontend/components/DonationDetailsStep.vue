<script setup lang="ts">
/**
 * Step 2 of the donation modal (D-06): who is giving, and who the receipt is
 * made out to.
 *
 * There are no card fields here and there is no payment-method selector. D-00
 * puts real payment processing out of scope: submitting this creates a
 * `pending` donation and hands it to a worker that decides the outcome (D-08).
 * The note under the buttons says so rather than implying a gateway that is not
 * there.
 *
 * The receipt block is the reference's own, sentence and all: a checkbox reveals
 * a different name and ID number for the case where the donation is funded by
 * someone other than the donor, plus the foreign-entity flag. Unticking it drops
 * the values — the server does the same, so a stale name cannot be persisted
 * from either side.
 *
 * The email is free text and this is the form that makes `donor_email`'s
 * normalisation load-bearing: `Dana@Example.com` and `dana@example.com` are one
 * donor in the progress block's `COUNT(DISTINCT donor_email)` (D-13). That
 * `strip.downcase` is the model's, in `DonorDetails`, and nothing here or in the
 * controller repeats it.
 */
import { watch } from 'vue'
import type { InertiaForm } from '@inertiajs/vue3'
import type { DonationFormData } from '@/types'
import { t } from '@/lib/strings'

const props = defineProps<{
  form: InertiaForm<DonationFormData>
  errors: Record<string, string | undefined>
  locale: string
}>()

watch(
  () => props.form.receipt.differs,
  (differs) => {
    if (differs) return

    props.form.receipt.name = ''
    props.form.receipt.idNumber = ''
    props.form.receipt.foreignEntity = false
  },
)
</script>

<template>
  <div class="cd-step" data-testid="donation-step-details">
    <div class="cd-field">
      <label class="cd-field__label" for="cd-donor-email">{{ t('donorEmail', locale) }}</label>
      <input id="cd-donor-email" v-model="form.donor.email" class="cd-input" type="email" autocomplete="email" data-testid="donor-email">
      <p v-if="errors['donor.email']" class="cd-field__error" data-testid="error-donor-email">
        {{ errors['donor.email'] }}
      </p>
    </div>

    <div class="cd-field">
      <label class="cd-field__label" for="cd-donor-first-name">{{ t('donorFirstName', locale) }}</label>
      <input id="cd-donor-first-name" v-model="form.donor.firstName" class="cd-input" type="text" autocomplete="given-name" data-testid="donor-first-name">
      <p v-if="errors['donor.firstName']" class="cd-field__error" data-testid="error-donor-first-name">
        {{ errors['donor.firstName'] }}
      </p>
    </div>

    <div class="cd-field">
      <label class="cd-field__label" for="cd-donor-last-name">{{ t('donorLastName', locale) }}</label>
      <input id="cd-donor-last-name" v-model="form.donor.lastName" class="cd-input" type="text" autocomplete="family-name" data-testid="donor-last-name">
      <p v-if="errors['donor.lastName']" class="cd-field__error" data-testid="error-donor-last-name">
        {{ errors['donor.lastName'] }}
      </p>
    </div>

    <div class="cd-field">
      <label class="cd-field__label" for="cd-donor-phone">{{ t('donorPhone', locale) }}</label>
      <input id="cd-donor-phone" v-model="form.donor.phone" class="cd-input" type="tel" autocomplete="tel" data-testid="donor-phone">
      <p v-if="errors['donor.phone']" class="cd-field__error" data-testid="error-donor-phone">
        {{ errors['donor.phone'] }}
      </p>
    </div>

    <div class="cd-field">
      <label class="cd-choice cd-choice--wrap">
        <input v-model="form.receipt.differs" type="checkbox" data-testid="receipt-differs">
        <span>{{ t('receiptDiffers', locale) }}</span>
      </label>

      <div v-if="form.receipt.differs" class="cd-subfields" data-testid="receipt-block">
        <label class="cd-field__sublabel" for="cd-receipt-name">{{ t('receiptName', locale) }}</label>
        <input id="cd-receipt-name" v-model="form.receipt.name" class="cd-input" type="text" data-testid="receipt-name">
        <p v-if="errors['receipt.name']" class="cd-field__error" data-testid="error-receipt-name">
          {{ errors['receipt.name'] }}
        </p>

        <label class="cd-field__sublabel" for="cd-receipt-id">{{ t('receiptIdNumber', locale) }}</label>
        <input id="cd-receipt-id" v-model="form.receipt.idNumber" class="cd-input" type="text" data-testid="receipt-id-number">
        <p v-if="errors['receipt.idNumber']" class="cd-field__error" data-testid="error-receipt-id-number">
          {{ errors['receipt.idNumber'] }}
        </p>

        <label class="cd-choice cd-choice--spaced">
          <input v-model="form.receipt.foreignEntity" type="checkbox" data-testid="receipt-foreign-entity">
          <span>{{ t('receiptForeignEntity', locale) }}</span>
        </label>
      </div>
    </div>
  </div>
</template>

<style scoped>
.cd-step {
  display: flex;
  flex-direction: column;
  gap: 16px;
}

.cd-field {
  margin: 0;
  padding: 0;
  border: 0;
}

.cd-field__label {
  display: block;
  margin: 0 0 6px;
  color: var(--cd-black);
  font-size: 14px;
  font-weight: 700;
}

.cd-field__sublabel {
  display: block;
  margin: 12px 0 4px;
  color: var(--cd-grey-800);
  font-size: 13px;
}

.cd-field__error {
  margin: 6px 0 0;
  color: var(--cd-error);
  font-size: 12px;
}

.cd-choice {
  display: flex;
  align-items: center;
  gap: 8px;
  font-size: 14px;
  cursor: pointer;
}

.cd-choice--wrap {
  align-items: flex-start;
  line-height: 1.5;
}

.cd-choice--spaced {
  margin-top: 12px;
}

.cd-input {
  display: block;
  width: 100%;
  padding: 10px 12px;
  border: 1px solid var(--cd-grey-300);
  border-radius: var(--cd-radius-tier);
  background: var(--cd-white);
  color: var(--cd-black);
  font-family: inherit;
  font-size: 15px;
}

.cd-input:focus {
  border-color: var(--cd-magenta);
  outline: none;
}

.cd-subfields {
  margin-top: 10px;
  padding: 12px 14px;
  border: 1px solid var(--cd-grey-300);
  border-radius: var(--cd-radius-tier);
}
</style>
