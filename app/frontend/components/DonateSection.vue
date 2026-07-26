<script setup lang="ts">
/**
 * The preset amounts and the DONATE button — the two things that open the
 * donation modal (D-06).
 *
 * Each tier shows the figure in the viewer's currency, with the authored ILS
 * figure beneath it when the two differ, which is the only place on the whole
 * page the viewer's favourite currency changes a number (D-13). Clicking one
 * opens the form with that amount already chosen; the DONATE button opens it
 * with nothing chosen.
 *
 * This component does not know where the modal lives or how it is opened. It
 * emits the amount as a **string** — the same string `purposeAmount` carries and
 * the server parses (`AmountInput`) — built from the tier's own `amountMinor` by
 * integer arithmetic, because the conversion into the viewer's currency was
 * already done on the server and re-deriving it here would be a second, worse
 * one.
 */
import type { AmountTier } from '@/types'
import { amountMinorToInput } from '@/lib/amount'
import { t } from '@/lib/strings'

defineProps<{
  amountTiers: AmountTier[]
  locale: string
}>()

const emit = defineEmits<{ donate: [amount: string | null] }>()

function chooseTier(tier: AmountTier) {
  emit('donate', amountMinorToInput(tier.amount.amountMinor))
}
</script>

<template>
  <section class="cd-donate" data-testid="donate-section">
    <template v-if="amountTiers.length">
      <p class="cd-donate__label">{{ t('presetsLabel', locale) }}</p>

      <ul class="cd-donate__tiers" data-testid="amount-tiers">
        <li v-for="tier in amountTiers" :key="tier.id">
          <button
            type="button"
            class="cd-donate__tier"
            data-testid="amount-tier"
            @click="chooseTier(tier)"
          >
            <span class="cd-donate__tier-amount">{{ tier.amount.formatted }}</span>
            <span
              v-if="tier.amount.currency !== tier.amountIls.currency"
              class="cd-donate__tier-ils"
            >{{ tier.amountIls.formatted }}</span>
            <span class="cd-donate__tier-label">{{ tier.label }}</span>
          </button>
        </li>
      </ul>
    </template>

    <button
      type="button"
      class="cd-donate__button"
      data-testid="donate-button"
      @click="emit('donate', null)"
    >
      {{ t('donate', locale) }}
    </button>
  </section>
</template>

<style scoped>
.cd-donate {
  margin: 0 0 32px;
}

.cd-donate__label {
  margin: 0 0 12px;
  color: var(--cd-grey-700);
  font-size: 14px;
}

.cd-donate__tiers {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin: 0 0 20px;
  padding: 0;
  list-style: none;
}

/* D-11: 1px #E0E0E0, radius 5px, white background, magenta text. */
.cd-donate__tier {
  display: flex;
  flex-direction: column;
  gap: 2px;
  min-width: 120px;
  max-width: 100%;
  padding: 10px 14px;
  border: 1px solid var(--cd-grey-300);
  border-radius: var(--cd-radius-tier);
  background: var(--cd-white);
  color: var(--cd-magenta);
  font-family: inherit;
  text-align: start;
  cursor: pointer;
}

.cd-donate__tier:hover {
  border-color: var(--cd-magenta);
}

.cd-donate__tier-amount {
  font-size: 18px;
  font-weight: 700;
}

.cd-donate__tier-ils {
  color: var(--cd-grey-700);
  font-size: 11px;
}

.cd-donate__tier-label {
  color: var(--cd-grey-800);
  font-size: 13px;
}

/* D-11: #D426FF, white text, radius 24px, 15px/500. */
.cd-donate__button {
  display: block;
  width: 100%;
  max-width: 320px;
  padding: 14px 32px;
  border: 0;
  border-radius: var(--cd-radius-pill);
  background: var(--cd-magenta-light);
  color: var(--cd-white);
  font-family: inherit;
  font-size: 15px;
  font-weight: 500;
  cursor: pointer;
}

.cd-donate__button:hover {
  background: var(--cd-magenta);
}
</style>
