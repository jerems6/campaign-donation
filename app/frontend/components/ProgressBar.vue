<script setup lang="ts">
/**
 * The progress bar, drawn the way the reference draws it: an SVG line with a
 * round cap, not a div with a background (D-11a).
 *
 * The geometry is the reference's own. With `H` the bar's height and `W` its
 * measured width:
 *
 *   inset  = H / 2 + 10          — leaves room for the round cap
 *   travel = W - H - 20          — the distance the fill head can move
 *   track  runs inset … W - inset
 *   fill   runs inset … inset + fraction × travel
 *   marker sits at x = fraction × travel, sized H × H
 *
 * `W` has to be measured rather than declared, because the round caps only stay
 * round under uniform scaling — a `viewBox` stretched to fit would turn them
 * into ellipses. A `ResizeObserver` keeps it current.
 *
 * The marker is a heart in the campaign's own `accent_color` (D-11): orange for
 * the Orange Garden, and whatever the next campaign sets.
 *
 * `percent` arrives uncapped, because `ProgressSerializer` reports the real
 * number and D-13 says clamping the *bar* is the front end's business. This is
 * that clamp — the figure printed beside the bar is not clamped.
 */
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'

const props = defineProps<{
  percent: number
  label: string
}>()

const DESKTOP_HEIGHT = 60
const MOBILE_HEIGHT = 40
const MOBILE_BREAKPOINT = 575

// A heart on a 24×24 grid, scaled to the bar's height when it is placed.
const HEART_PATH =
  'M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 ' +
  '3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78' +
  '-3.4 6.86-8.55 11.54L12 21.35z'

const wrapper = ref<HTMLElement | null>(null)
const width = ref(0)
const height = ref(DESKTOP_HEIGHT)

let observer: ResizeObserver | undefined

const fraction = computed(() => Math.min(Math.max(props.percent, 0), 100) / 100)
const inset = computed(() => height.value / 2 + 10)
const travel = computed(() => Math.max(width.value - height.value - 20, 0))
const trackEnd = computed(() => Math.max(width.value - inset.value, inset.value))
const fillEnd = computed(() => inset.value + fraction.value * travel.value)
const markerX = computed(() => fraction.value * travel.value)
const markerScale = computed(() => height.value / 24)

// Rendering an SVG before the first measurement would draw a zero-width bar and
// then jump; hold it back for the one frame that takes.
const measured = computed(() => width.value > 0)

function measure() {
  if (wrapper.value) width.value = wrapper.value.clientWidth
  height.value = window.innerWidth <= MOBILE_BREAKPOINT ? MOBILE_HEIGHT : DESKTOP_HEIGHT
}

onMounted(() => {
  measure()
  if (typeof ResizeObserver !== 'undefined' && wrapper.value) {
    observer = new ResizeObserver(measure)
    observer.observe(wrapper.value)
  }
  window.addEventListener('resize', measure)
})

onBeforeUnmount(() => {
  observer?.disconnect()
  window.removeEventListener('resize', measure)
})
</script>

<template>
  <div
    ref="wrapper"
    class="cd-bar"
    role="progressbar"
    :aria-valuenow="Math.min(percent, 100)"
    aria-valuemin="0"
    aria-valuemax="100"
    :aria-label="label"
    data-testid="progress-bar"
  >
    <svg
      v-if="measured"
      class="cd-bar__svg"
      :viewBox="`0 0 ${width} ${height}`"
      :width="width"
      :height="height"
      aria-hidden="true"
    >
      <line
        class="cd-bar__track"
        :x1="inset"
        y1="50%"
        :x2="trackEnd"
        y2="50%"
      />
      <line
        class="cd-bar__fill"
        :x1="inset"
        y1="50%"
        :x2="fillEnd"
        y2="50%"
        data-testid="progress-bar-fill"
      />
      <g
        class="cd-bar__marker"
        :transform="`translate(${markerX}, 0) scale(${markerScale})`"
        data-testid="progress-bar-marker"
      >
        <path :d="HEART_PATH" />
      </g>
    </svg>
  </div>
</template>

<style scoped>
/* The bar bleeds 30px past its column on each side, which is what lets the
   round caps sit outside the text block rather than inside it (D-11a). */
.cd-bar {
  width: calc(100% + 60px);
  margin: 4px -30px 16px;
}

.cd-bar__svg {
  display: block;
  overflow: visible;
}

.cd-bar__track {
  stroke: var(--cd-grey-500);
  stroke-width: 20px;
  stroke-linecap: round;
}

/* The fill draws itself in over 4.5s and the heart fades in at 2s, so the marker
   arrives while the bar is still filling (D-11a). The dash length only has to
   exceed the longest line this bar can be. */
.cd-bar__fill {
  stroke: var(--cd-green-dark);
  stroke-width: 20px;
  stroke-linecap: round;
  stroke-dasharray: 2000;
  stroke-dashoffset: 2000;
  animation: cd-bar-draw 4.5s linear forwards;
}

.cd-bar__marker {
  fill: var(--cd-accent);
  opacity: 0;
  animation: cd-bar-marker-in 1.5s 2s forwards;
}

@keyframes cd-bar-draw {
  to {
    stroke-dashoffset: 0;
  }
}

@keyframes cd-bar-marker-in {
  to {
    opacity: 1;
  }
}

/* Motion is decoration here — the bar's final state is the information. */
@media (prefers-reduced-motion: reduce) {
  .cd-bar__fill {
    stroke-dashoffset: 0;
    animation: none;
  }

  .cd-bar__marker {
    opacity: 1;
    animation: none;
  }
}
</style>
