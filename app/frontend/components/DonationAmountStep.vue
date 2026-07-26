<script setup lang="ts">
/**
 * Step 1 of the donation modal (D-06): what is being given, how often, whether
 * it is dedicated, and how it will be shown.
 *
 * **The tier buttons are a radio group, not shortcuts.** Phase 5 rendered them
 * as inert buttons on the page; here they set `purposeAmount` and one of them is
 * always the selected one unless the donor is typing into Other. The value they
 * write is a **string** in the page's currency, built from the tier's own
 * `amountMinor` by integer arithmetic — a tier is authored in ILS and converted
 * server-side (D-04), and re-deriving that number here would be a second, worse
 * conversion.
 *
 * **The recurring total is the one thing on this page formatted by the client.**
 * `× 12` → `Equals: ₪2,160` has to update as the donor types, and the server has
 * never seen the number — see `lib/amount.ts` for why that is a narrow exception
 * to D-13 and not a precedent.
 *
 * **Privacy is exactly three options** (D-07). There is no anonymous mode, and
 * the note under the select says the part donors get wrong: the masking applies
 * to the donor's own view of their own card too, because it is applied
 * server-side before the payload is built.
 */
import { computed, ref, watch } from 'vue'
import type { InertiaForm } from '@inertiajs/vue3'
import type { AmountTier, DonationFormData } from '@/types'
import { amountMinorToInput, formatMinor } from '@/lib/amount'
import { t } from '@/lib/strings'

const props = defineProps<{
  form: InertiaForm<DonationFormData>
  errors: Record<string, string | undefined>
  locale: string
  currency: string
  amountTiers: AmountTier[]
  amountMinor: number | null
}>()

const MONTHS = Array.from({ length: 35 }, (_, index) => index + 2) // D-03: 2..36

const selectedTierId = computed(() =>
  props.amountTiers.find((tier) => amountMinorToInput(tier.amount.amountMinor) === props.form.purposeAmount)?.id ?? null,
)

const total = computed(() =>
  props.amountMinor === null
    ? null
    : formatMinor(props.amountMinor * props.form.months, props.currency, props.locale),
)

function chooseTier(tier: AmountTier) {
  props.form.purposeAmount = amountMinorToInput(tier.amount.amountMinor)
}

/**
 * The comment lives behind a checkbox (D-06), which is presentation and not a
 * field: unticking it has to actually drop the text, or a donor who wrote
 * something and changed their mind would still publish it.
 */
const hasComment = ref(false)

watch(hasComment, (wanted) => {
  if (!wanted) props.form.comment = ''
})
</script>

<template>
  <div class="cd-step" data-testid="donation-step-amount">
    <fieldset class="cd-field">
      <legend class="cd-field__label">{{ t('frequencyLabel', locale) }}</legend>

      <label class="cd-choice">
        <input v-model="form.recurring" type="radio" name="recurring" :value="false" data-testid="frequency-one-time">
        <span>{{ t('oneTime', locale) }}</span>
      </label>
      <label class="cd-choice">
        <input v-model="form.recurring" type="radio" name="recurring" :value="true" data-testid="frequency-recurring">
        <span>{{ t('recurringDonation', locale) }}</span>
      </label>
    </fieldset>

    <fieldset class="cd-field">
      <legend class="cd-field__label">{{ t('amountLabel', locale) }}</legend>

      <ul v-if="amountTiers.length" class="cd-tiers">
        <li v-for="tier in amountTiers" :key="tier.id">
          <button
            type="button"
            class="cd-tier"
            :class="{ 'cd-tier--selected': tier.id === selectedTierId }"
            :aria-pressed="tier.id === selectedTierId"
            data-testid="form-amount-tier"
            @click="chooseTier(tier)"
          >
            <span class="cd-tier__amount">{{ tier.amount.formatted }}</span>
            <span
              v-if="tier.amount.currency !== tier.amountIls.currency"
              class="cd-tier__ils"
            >{{ tier.amountIls.formatted }}</span>
            <span class="cd-tier__label">{{ tier.label }}</span>
          </button>
        </li>
      </ul>

      <label class="cd-field__sublabel" for="cd-purpose-amount">{{ t('otherAmount', locale) }}</label>
      <input
        id="cd-purpose-amount"
        v-model="form.purposeAmount"
        class="cd-input"
        type="text"
        inputmode="decimal"
        autocomplete="off"
        :placeholder="t('otherAmountPlaceholder', locale)"
        data-testid="purpose-amount"
      >
      <p class="cd-field__note">{{ t('currencyNote', locale, { currency }) }}</p>
      <p v-if="errors.purposeAmount" class="cd-field__error" data-testid="error-purposeAmount">
        {{ errors.purposeAmount }}
      </p>
    </fieldset>

    <fieldset v-if="form.recurring" class="cd-field" data-testid="months-block">
      <legend class="cd-field__label">{{ t('monthsLabel', locale) }}</legend>

      <select v-model.number="form.months" class="cd-input" data-testid="months">
        <option v-for="month in MONTHS" :key="month" :value="month">{{ month }}</option>
      </select>

      <p class="cd-total" data-testid="recurring-total">
        <span>{{ t('monthsTimes', locale, { amount: form.purposeAmount || '—' }) }}</span>
        <strong v-if="total">{{ t('equalsTotal', locale, { total }) }}</strong>
      </p>
      <p class="cd-field__note">{{ t('monthlyNote', locale) }}</p>
      <p v-if="errors.months" class="cd-field__error" data-testid="error-months">{{ errors.months }}</p>
    </fieldset>

    <div class="cd-field">
      <label class="cd-choice">
        <input v-model="hasComment" type="checkbox" data-testid="has-comment">
        <span>{{ t('writeComment', locale) }}</span>
      </label>

      <textarea
        v-if="hasComment"
        v-model="form.comment"
        class="cd-input"
        rows="3"
        :aria-label="t('commentLabel', locale)"
        data-testid="comment"
      />
    </div>

    <div class="cd-field">
      <label class="cd-choice">
        <input v-model="form.dedication.hasDedication" type="checkbox" data-testid="has-dedication">
        <span>{{ t('hasDedication', locale) }}</span>
      </label>

      <div v-if="form.dedication.hasDedication" class="cd-subfields" data-testid="dedication-block">
        <fieldset class="cd-field">
          <legend class="cd-field__sublabel">{{ t('dedicationTypeLabel', locale) }}</legend>
          <label class="cd-choice">
            <input v-model="form.dedication.dedicationType" type="radio" name="dedicationType" value="honor" data-testid="dedication-honor">
            <span>{{ t('dedicationHonor', locale) }}</span>
          </label>
          <label class="cd-choice">
            <input v-model="form.dedication.dedicationType" type="radio" name="dedicationType" value="memory" data-testid="dedication-memory">
            <span>{{ t('dedicationMemory', locale) }}</span>
          </label>
        </fieldset>

        <label class="cd-field__sublabel" for="cd-dedicatee-name">{{ t('dedicateeName', locale) }}</label>
        <input id="cd-dedicatee-name" v-model="form.dedication.name" class="cd-input" type="text" data-testid="dedicatee-name">
        <p v-if="errors['dedication.name']" class="cd-field__error" data-testid="error-dedication-name">
          {{ errors['dedication.name'] }}
        </p>

        <!--
          Rendered only for `memory` (D-06), and absent — not merely hidden — for
          `honor`, because an honour dedication carrying a recipient name is
          invalid at the model (D-02).
        -->
        <template v-if="form.dedication.dedicationType === 'memory'">
          <label class="cd-field__sublabel" for="cd-recipient-name">
            {{ t('recipientName', locale) }} <span class="cd-field__hint">({{ t('optional', locale) }})</span>
          </label>
          <input id="cd-recipient-name" v-model="form.dedication.recipientName" class="cd-input" type="text" data-testid="recipient-name">
        </template>

        <label class="cd-field__sublabel" for="cd-recipient-email">{{ t('recipientEmail', locale) }}</label>
        <input id="cd-recipient-email" v-model="form.dedication.email" class="cd-input" type="email" data-testid="recipient-email">
        <p v-if="errors['dedication.email']" class="cd-field__error" data-testid="error-dedication-email">
          {{ errors['dedication.email'] }}
        </p>

        <label class="cd-field__sublabel" for="cd-personal-message">
          {{ t('personalMessage', locale) }} <span class="cd-field__hint">({{ t('optional', locale) }})</span>
        </label>
        <textarea id="cd-personal-message" v-model="form.dedication.personalMessage" class="cd-input" rows="2" data-testid="personal-message" />
      </div>
    </div>

    <div class="cd-field">
      <label class="cd-field__label" for="cd-privacy">{{ t('privacyLabel', locale) }}</label>
      <select id="cd-privacy" v-model="form.privacy" class="cd-input" data-testid="privacy">
        <option value="public_donation">{{ t('privacyPublicDonation', locale) }}</option>
        <option value="name_only">{{ t('privacyNameOnly', locale) }}</option>
        <option value="amount_only">{{ t('privacyAmountOnly', locale) }}</option>
      </select>
      <p class="cd-field__note">{{ t('privacyNote', locale) }}</p>
      <p v-if="errors.privacy" class="cd-field__error" data-testid="error-privacy">{{ errors.privacy }}</p>
    </div>
  </div>
</template>

<style scoped>
.cd-step {
  display: flex;
  flex-direction: column;
  gap: 20px;
}

.cd-field {
  margin: 0;
  padding: 0;
  border: 0;
}

.cd-field__label {
  display: block;
  margin: 0 0 8px;
  padding: 0;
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

.cd-field__hint {
  color: var(--cd-grey-600);
}

.cd-field__note {
  margin: 6px 0 0;
  color: var(--cd-grey-600);
  font-size: 12px;
  line-height: 1.5;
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
  margin: 0 0 6px;
  font-size: 14px;
  cursor: pointer;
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

.cd-tiers {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin: 0 0 8px;
  padding: 0;
  list-style: none;
}

.cd-tier {
  display: flex;
  flex-direction: column;
  gap: 2px;
  min-width: 116px;
  padding: 8px 12px;
  border: 1px solid var(--cd-grey-300);
  border-radius: var(--cd-radius-tier);
  background: var(--cd-white);
  color: var(--cd-magenta);
  font-family: inherit;
  text-align: start;
  cursor: pointer;
}

.cd-tier--selected {
  border-color: var(--cd-magenta);
  box-shadow: inset 0 0 0 1px var(--cd-magenta);
}

.cd-tier__amount {
  font-size: 16px;
  font-weight: 700;
}

.cd-tier__ils {
  color: var(--cd-grey-700);
  font-size: 11px;
}

.cd-tier__label {
  color: var(--cd-grey-800);
  font-size: 12px;
}

.cd-total {
  display: flex;
  gap: 10px;
  margin: 10px 0 0;
  color: var(--cd-black);
  font-size: 14px;
}

.cd-subfields {
  margin-top: 8px;
  padding: 12px 14px;
  border: 1px solid var(--cd-grey-300);
  border-radius: var(--cd-radius-tier);
}
</style>
