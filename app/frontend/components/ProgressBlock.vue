<script setup lang="ts">
/**
 * Raised · bar · percent / donors / goal.
 *
 * The typography split is the reference's, and it is finer than D-11's summary
 * suggests (D-11a): the *label* around each figure is black at 26px/700 and only
 * the **figure** is green — `#14AE5C` for the percentage and the goal,
 * `#008043` for the donor count and for the big raised amount above the bar.
 *
 * Every number here is already correct in the payload and none of it is
 * recomputed: `raised` and `goal` are pre-formatted per currency and per locale
 * (D-13), `percent` is integer and rounded down by the server (D-13), and all of
 * it counts paid donations only (D-03, D-08).
 */
import { computed } from 'vue'
import type { Progress } from '@/types'
import ProgressBar from '@/components/ProgressBar.vue'
import { t } from '@/lib/strings'

const props = defineProps<{
  progress: Progress
  locale: string
}>()

/**
 * Splits a stat sentence around its figure, so the figure alone can be green.
 *
 * Asking `t` for a string *without* values leaves its `%{…}` placeholder in
 * place, so splitting on the placeholder gives the two halves. The whole
 * sentence therefore stays in the string catalogue, where Phase 7 can reorder it
 * for Hebrew, rather than having its word order baked into the markup.
 */
type StatKey = 'percentFunded' | 'goalLabel' | 'donorCount' | 'donorCountOne'

function around(key: StatKey, token: string) {
  const [before, after = ''] = t(key, props.locale).split(`%{${token}}`)
  return { before, after }
}

const percentText = computed(() => around('percentFunded', 'percent'))
const goalText = computed(() => around('goalLabel', 'goal'))
const donorText = computed(() =>
  around(props.progress.donorCount === 1 ? 'donorCountOne' : 'donorCount', 'count'),
)
</script>

<template>
  <section class="cd-progress" data-testid="progress">
    <p class="cd-progress__raised" data-testid="progress-raised">
      {{ progress.raised.formatted }}
    </p>

    <ProgressBar :percent="progress.percent" :label="t('raisedLabel', locale)" />

    <div class="cd-progress__stats">
      <p class="cd-progress__stat" data-testid="progress-percent">
        <span>{{ percentText.before }}</span>
        <span class="cd-progress__figure cd-progress__figure--mid">{{ progress.percent }}</span>
        <span>{{ percentText.after }}</span>
      </p>

      <p class="cd-progress__stat" data-testid="progress-donor-count">
        <span>{{ donorText.before }}</span>
        <span class="cd-progress__figure cd-progress__figure--dark">{{ progress.donorCount }}</span>
        <span>{{ donorText.after }}</span>
      </p>

      <p class="cd-progress__stat" data-testid="progress-goal">
        <span>{{ goalText.before }}</span>
        <span class="cd-progress__figure cd-progress__figure--mid">
          {{ progress.goal.formatted }}
        </span>
        <span>{{ goalText.after }}</span>
      </p>
    </div>
  </section>
</template>

<style scoped>
.cd-progress {
  margin: 0 0 24px;
}

.cd-progress__raised {
  margin: 0;
  color: var(--cd-green-dark);
  font-size: 65px;
  font-weight: 700;
  line-height: 1;
}

.cd-progress__stats {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: 8px 24px;
}

.cd-progress__stat {
  margin: 0;
  color: var(--cd-black);
  font-size: 26px;
  font-weight: 700;
  line-height: 1;
}

.cd-progress__figure--mid {
  color: var(--cd-green-mid);
}

.cd-progress__figure--dark {
  color: var(--cd-green-dark);
}

@media (max-width: 900px) {
  .cd-progress__raised {
    font-size: 48px;
  }
}

@media (max-width: 575px) {
  .cd-progress__raised {
    font-size: 36px;
  }

  .cd-progress__stat {
    font-size: 18px;
  }
}
</style>
