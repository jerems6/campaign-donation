<script setup lang="ts">
/**
 * The hero: the campaign's cover images, one at a time, dots only.
 *
 * The reference site drives this with react-slick, and D-11a records the
 * settings it is configured with — 6s between slides, a 1s slide transition,
 * infinite, no arrows, magenta dots. This is those settings without the library.
 *
 * "Infinite" is the only part that costs anything to reproduce honestly. A track
 * that simply resets its index would sweep backwards through every slide on the
 * wrap, so the first slide is **cloned onto the end**: the track slides forward
 * into the clone as usual and then, once that transition has finished, jumps
 * back to the real first slide with transitions off. The jump is between two
 * identical frames, so nothing is visible.
 *
 * The clone is also why `slideCount` and the dot list are computed from
 * `images`, not from the rendered track.
 */
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import type { CoverImage } from '@/types'
import { t } from '@/lib/strings'

const props = defineProps<{
  images: CoverImage[]
  locale: string
  title: string
}>()

// The reference's react-slick settings (D-11a). The 1000ms transition itself is
// in the stylesheet, where the browser can run it off the main thread.
const AUTOPLAY_MS = 6000

const position = ref(0)
const sliding = ref(true)
let timer: ReturnType<typeof setInterval> | undefined

const looping = computed(() => props.images.length > 1)

// The rendered track: every image, plus a copy of the first when there is more
// than one to move between.
const slides = computed(() =>
  looping.value ? [...props.images, props.images[0]] : props.images,
)

// Which real image is showing — the clone at the end *is* the first one.
const activeIndex = computed(() => position.value % Math.max(props.images.length, 1))

function goTo(index: number) {
  position.value = index
  restartAutoplay()
}

function advance() {
  if (!looping.value) return
  position.value += 1
}

/**
 * Fires when the slide into the cloned first image has finished. Turning
 * transitions off, snapping to 0 and turning them back on has to span two
 * frames, or the browser coalesces the whole thing into one style change and
 * animates the snap.
 */
function onTransitionEnd() {
  if (position.value < props.images.length) return

  sliding.value = false
  position.value = 0
  requestAnimationFrame(() => requestAnimationFrame(() => { sliding.value = true }))
}

function restartAutoplay() {
  stopAutoplay()
  if (looping.value) timer = setInterval(advance, AUTOPLAY_MS)
}

function stopAutoplay() {
  if (timer) clearInterval(timer)
  timer = undefined
}

onMounted(restartAutoplay)
onBeforeUnmount(stopAutoplay)

// A partial reload never touches `campaign`, but a locale or currency switch is
// a fresh visit with a different set of cover images; start over rather than
// leaving the track parked past the end of the new list.
watch(() => props.images, () => {
  position.value = 0
  restartAutoplay()
})
</script>

<template>
  <section v-if="images.length" class="cd-hero" data-testid="hero-carousel">
    <div
      class="cd-hero__track"
      :class="{ 'cd-hero__track--sliding': sliding }"
      :style="{ transform: `translateX(-${position * 100}%)` }"
      @transitionend="onTransitionEnd"
    >
      <div v-for="(image, index) in slides" :key="`${image.id}-${index}`" class="cd-hero__slide">
        <img
          :src="image.url"
          :alt="title"
          :fetchpriority="index === 0 ? 'high' : 'low'"
          data-testid="hero-slide"
        >
      </div>
    </div>

    <ul v-if="looping" class="cd-hero__dots" data-testid="hero-dots">
      <li v-for="(image, index) in images" :key="image.id">
        <button
          type="button"
          class="cd-hero__dot"
          :class="{ 'cd-hero__dot--active': index === activeIndex }"
          :aria-label="t('slideTo', locale, { number: index + 1 })"
          :aria-current="index === activeIndex ? 'true' : undefined"
          data-testid="hero-dot"
          @click="goTo(index)"
        />
      </li>
    </ul>
  </section>
</template>

<style scoped>
.cd-hero {
  position: relative;
  overflow: hidden;
}

.cd-hero__track {
  display: flex;
  width: 100%;
}

.cd-hero__track--sliding {
  transition: transform 1000ms ease;
}

.cd-hero__slide {
  flex: 0 0 100%;
  /* 27.083vw at desktop, 65.625vw below 576px — the reference's own ratios. */
  height: 27.083vw;
}

.cd-hero__slide img {
  display: block;
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.cd-hero__dots {
  position: absolute;
  inset-inline: 0;
  bottom: 1rem;
  display: flex;
  justify-content: center;
  gap: 6px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.cd-hero__dot {
  display: block;
  width: 11px;
  height: 11px;
  padding: 0;
  border: 1px solid var(--cd-magenta);
  border-radius: 50%;
  background: transparent;
  cursor: pointer;
}

.cd-hero__dot--active {
  background: var(--cd-magenta);
}

@media (max-width: 575px) {
  .cd-hero__slide {
    height: 65.625vw;
  }

  .cd-hero__dot {
    width: 9px;
    height: 9px;
  }
}

@media (prefers-reduced-motion: reduce) {
  .cd-hero__track--sliding {
    transition: none;
  }
}
</style>
