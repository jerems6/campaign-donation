<script setup lang="ts">
/**
 * "Recent donations", with the Show more button that pages it.
 *
 * **Show more is a partial reload of `donations` and nothing else.** It sends
 * `X-Inertia-Partial-Data: donations` with the next page number, so the server
 * resolves the feed lambda alone — no Action Text render, no progress
 * aggregates, no tier conversions (D-13). Nothing on this page may depend on a
 * prop having been evaluated, because a partial reload is entitled to build one
 * and skip the rest.
 *
 * The appending is the transport's, not this component's: `donations` is
 * declared an Inertia merge prop appending at `items` and matched on `id`, so
 * the client concatenates the incoming cards onto the ones already rendered and
 * replaces a row it has seen before in place. That last part matters because
 * offset pagination shifts by one when a donation reaches `paid` between two
 * requests (D-13) — without the id match, the boundary row would appear twice.
 *
 * `nextPage` is the whole of the button's condition. The server sends `null`
 * rather than an out-of-range number precisely so that "is there more?" is a
 * question the payload answers rather than one this component works out from
 * page counts.
 */
import { ref } from 'vue'
import { router } from '@inertiajs/vue3'
import type { DonationFeed } from '@/types'
import DonationCard from '@/components/DonationCard.vue'
import { t } from '@/lib/strings'

const props = defineProps<{
  donations: DonationFeed
  locale: string
}>()

const loading = ref(false)

function showMore() {
  if (props.donations.nextPage === null || loading.value) return

  // `router.reload` preserves scroll, state and URL by construction — its
  // options type does not even accept those flags — which is exactly the
  // behaviour "Show more" wants: the visitor stays where they are and the list
  // grows underneath them.
  router.reload({
    only: ['donations'],
    data: { page: props.donations.nextPage },
    onStart: () => { loading.value = true },
    onFinish: () => { loading.value = false },
  })
}
</script>

<template>
  <section class="cd-donations" data-testid="donations">
    <h2 class="cd-donations__heading">{{ t('recentDonations', locale) }}</h2>

    <p v-if="!donations.items.length" class="cd-donations__empty" data-testid="donations-empty">
      {{ t('noDonations', locale) }}
    </p>

    <ul v-else class="cd-donations__list">
      <DonationCard
        v-for="donation in donations.items"
        :key="donation.id"
        :donation="donation"
        :locale="locale"
      />
    </ul>

    <button
      v-if="donations.nextPage !== null"
      type="button"
      class="cd-donations__more"
      :disabled="loading"
      data-testid="donations-show-more"
      @click="showMore"
    >
      {{ loading ? t('loading', locale) : t('showMore', locale) }}
    </button>

    <p class="cd-donations__count" data-testid="donations-total">
      {{ donations.items.length }} / {{ donations.totalCount }}
    </p>
  </section>
</template>

<style scoped>
.cd-donations {
  position: sticky;
  top: 76px;
}

.cd-donations__heading {
  margin: 0 0 16px;
  color: var(--cd-black);
  font-size: 21px;
  font-weight: 700;
  line-height: 21px;
}

.cd-donations__list {
  margin: 0;
  padding: 0;
  list-style: none;
}

.cd-donations__empty {
  margin: 0;
  color: var(--cd-grey-700);
  font-size: 14px;
}

.cd-donations__more {
  margin-top: 16px;
  padding: 8px 20px;
  border: 1px solid var(--cd-grey-300);
  border-radius: var(--cd-radius-pill);
  background: var(--cd-white);
  color: var(--cd-magenta);
  font-family: inherit;
  font-size: 14px;
  font-weight: 500;
  cursor: pointer;
}

.cd-donations__more:disabled {
  color: var(--cd-grey-500);
  cursor: default;
}

.cd-donations__count {
  margin: 12px 0 0;
  color: var(--cd-grey-600);
  font-size: 12px;
}
</style>
