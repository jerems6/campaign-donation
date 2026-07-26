<script setup lang="ts">
/**
 * One donation card.
 *
 * **It branches on whether a key is present, never on a privacy field — there
 * isn't one** (D-07, D-13). The server omits `amount` (and `amountIls` with it)
 * for a `name_only` donation and omits `donorName` for an `amount_only` one, so
 * which keys arrived *is* the mode. Nothing masked ever reaches the browser,
 * which is a stronger guarantee than a template that declines to render it, and
 * it is why there is no `v-if="privacy === …"` anywhere in this file.
 *
 * The three variants that produces are the three the reference renders:
 *
 *   ₪200 · Gili Hart · about 2 hours ago    name + amount
 *   רועי גור · about 9 hours ago            name only
 *   ₪360 · about 5 hours ago                amount only
 *
 * `comment` and `createdAt` are present in all three (D-07).
 *
 * The amount is the currency the donor gave in, with an ILS approximation under
 * it when that was not ILS — regardless of what the viewer picked in the nav
 * (D-04). The card never restates anybody's donation.
 */
import { computed, ref } from 'vue'
import type { DonationCard } from '@/types'
import { relativeTime } from '@/lib/relativeTime'
import { t } from '@/lib/strings'

const props = defineProps<{
  donation: DonationCard
  locale: string
}>()

// Long enough that the great majority of comments never truncate, short enough
// that the feed does not become a wall of text.
const TRUNCATE_AT = 120

const expanded = ref(false)

const comment = computed(() => props.donation.comment ?? '')
const truncatable = computed(() => comment.value.length > TRUNCATE_AT)

const visibleComment = computed(() =>
  !truncatable.value || expanded.value
    ? comment.value
    : `${comment.value.slice(0, TRUNCATE_AT).trimEnd()}…`,
)

const timestamp = computed(() => relativeTime(props.donation.createdAt, props.locale))
</script>

<template>
  <li class="cd-card" data-testid="donation-card">
    <p v-if="donation.amount" class="cd-card__amount">
      <span data-testid="donation-amount">{{ donation.amount.formatted }}</span>
      <span v-if="donation.amountIls" class="cd-card__approx" data-testid="donation-amount-ils">
        ≈ {{ donation.amountIls.formatted }}
      </span>
    </p>

    <p class="cd-card__meta">
      <span v-if="donation.donorName" class="cd-card__name" data-testid="donation-donor-name">
        {{ donation.donorName }}
      </span>
      <span v-if="donation.donorName" class="cd-card__separator" aria-hidden="true">·</span>
      <time class="cd-card__time" :datetime="donation.createdAt" data-testid="donation-time">
        {{ timestamp }}
      </time>
    </p>

    <p v-if="comment" class="cd-card__comment" data-testid="donation-comment">
      {{ visibleComment }}
      <button
        v-if="truncatable"
        type="button"
        class="cd-card__toggle"
        :aria-expanded="expanded"
        data-testid="comment-toggle"
        @click="expanded = !expanded"
      >
        {{ expanded ? t('showLess', locale) : t('showMore', locale) }}
      </button>
    </p>
  </li>
</template>

<style scoped>
.cd-card {
  padding: 10px 0 5px;
  border-bottom: 1px solid rgba(0, 0, 0, 0.125);
  list-style: none;
}

.cd-card:last-child {
  border-bottom: 0;
}

.cd-card__amount {
  display: flex;
  align-items: baseline;
  gap: 4px;
  margin: 0;
  color: var(--cd-black);
  font-size: 16px;
}

.cd-card__approx {
  color: var(--cd-grey-700);
  font-size: 11px;
}

.cd-card__meta {
  display: flex;
  flex-wrap: wrap;
  gap: 4px;
  margin: 0;
  color: var(--cd-grey-700);
  font-size: 14px;
}

.cd-card__comment {
  margin: 0;
  padding: 10px 0;
  color: var(--cd-grey-500);
  font-size: 14px;
}

.cd-card__toggle {
  padding: 0;
  border: 0;
  background: transparent;
  color: var(--cd-magenta);
  font-family: inherit;
  font-size: 14px;
  cursor: pointer;
}
</style>
