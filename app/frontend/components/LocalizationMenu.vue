<script setup lang="ts">
/**
 * The reference site's combined `EN | ILS` control: one dropdown holding both
 * the language toggle and the currency chips, closed by a `Done` button.
 *
 * **Every option in here is a navigation, not client state** (D-05). Locale and
 * currency are URL path segments, so choosing `עברית` or `C$ (CAD)` means going
 * to a different URL — the server then renders the campaign in that language and
 * prices the amount tiers in that currency. There is nothing to "apply", which
 * is why each option is an Inertia `<Link>` and `Done` only closes the menu.
 *
 * The options offered come from `availableLocales` / `availableCurrencies`,
 * which the server derives from the same constants the route constraints were
 * copied from — so this control cannot produce a URL the router would redirect
 * away from.
 */
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'
import { Link } from '@inertiajs/vue3'
import { campaignPath } from '@/lib/urls'
import { t } from '@/lib/strings'

const props = defineProps<{
  locale: string
  currency: string
  availableLocales: string[]
  availableCurrencies: string[]
  slug: string
}>()

// Presentation only. The server never sends these — a currency's symbol matters
// on the server exactly once, inside the `formatted` string of an amount, and
// that already crosses in the payload (D-13).
const CURRENCY_SYMBOLS: Record<string, string> = {
  ILS: '₪',
  USD: '$',
  CAD: 'C$',
  GBP: '£',
}

const open = ref(false)
const root = ref<HTMLElement | null>(null)

const localeOptions = computed(() =>
  props.availableLocales.map((code) => ({
    code,
    label: code === 'he' ? t('languageHebrew', props.locale) : t('languageEnglish', props.locale),
    href: campaignPath(code, props.currency, props.slug),
    current: code === props.locale,
  })),
)

const currencyOptions = computed(() =>
  props.availableCurrencies.map((code) => ({
    code,
    symbol: CURRENCY_SYMBOLS[code] ?? code,
    href: campaignPath(props.locale, code, props.slug),
    current: code === props.currency,
  })),
)

function close() {
  open.value = false
}

function onDocumentPointerDown(event: MouseEvent) {
  if (!open.value) return
  if (root.value && !root.value.contains(event.target as Node)) close()
}

function onKeydown(event: KeyboardEvent) {
  if (event.key === 'Escape') close()
}

onMounted(() => {
  document.addEventListener('mousedown', onDocumentPointerDown)
  document.addEventListener('keydown', onKeydown)
})

onBeforeUnmount(() => {
  document.removeEventListener('mousedown', onDocumentPointerDown)
  document.removeEventListener('keydown', onKeydown)
})
</script>

<template>
  <div ref="root" class="cd-localization">
    <button
      type="button"
      class="cd-localization__trigger"
      :aria-expanded="open"
      aria-haspopup="true"
      :aria-label="t('localizationMenu', locale)"
      data-testid="localization-trigger"
      @click="open = !open"
    >
      {{ locale.toUpperCase() }} <span class="cd-localization__divider">|</span> {{ currency }}
      <span class="cd-localization__caret" aria-hidden="true" />
    </button>

    <div v-if="open" class="cd-localization__menu" data-testid="localization-menu">
      <ul class="cd-localization__languages">
        <li v-for="(option, index) in localeOptions" :key="option.code">
          <hr v-if="index > 0" class="cd-localization__rule" >
          <Link
            :href="option.href"
            class="cd-localization__language"
            :class="{ 'cd-localization__language--current': option.current }"
            :aria-current="option.current ? 'true' : undefined"
            :data-testid="`locale-option-${option.code}`"
          >
            {{ option.label }}
          </Link>
        </li>
      </ul>

      <p class="cd-localization__heading">{{ t('currencyHeading', locale) }}</p>

      <ul class="cd-localization__currencies">
        <li v-for="option in currencyOptions" :key="option.code">
          <Link
            :href="option.href"
            class="cd-localization__currency"
            :aria-current="option.current ? 'true' : undefined"
            :data-testid="`currency-option-${option.code}`"
          >
            <span
              class="cd-localization__symbol"
              :class="{ 'cd-localization__symbol--current': option.current }"
              aria-hidden="true"
            >{{ option.symbol }}</span>
            <span class="cd-localization__code">{{ option.code }}</span>
          </Link>
        </li>
      </ul>

      <button
        type="button"
        class="cd-localization__done"
        data-testid="localization-done"
        @click="close"
      >
        {{ t('done', locale) }}
      </button>
    </div>
  </div>
</template>

<style scoped>
.cd-localization {
  position: relative;
}

.cd-localization__trigger {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 8px 12px;
  border: 0;
  border-radius: var(--cd-radius-pill);
  background: transparent;
  color: var(--cd-black);
  font-family: inherit;
  font-size: 14px;
  font-weight: 500;
  line-height: 20px;
  cursor: pointer;
}

.cd-localization__trigger:hover {
  background: var(--cd-grey-100);
}

.cd-localization__divider {
  color: var(--cd-grey-500);
}

.cd-localization__caret {
  width: 0;
  height: 0;
  margin-inline-start: 2px;
  border-inline-start: 4px solid transparent;
  border-inline-end: 4px solid transparent;
  border-top: 5px solid currentColor;
}

/* Radius, shadow and width are the reference popover's own (D-11a). */
.cd-localization__menu {
  position: absolute;
  inset-inline-end: 0;
  top: calc(100% + 5px);
  z-index: 20;
  width: max-content;
  max-width: 279px;
  padding: 18px 20px 8px;
  border-radius: var(--cd-radius-pill);
  background: var(--cd-white);
  box-shadow: var(--cd-menu-shadow);
  color: var(--cd-grey-700);
}

.cd-localization__languages,
.cd-localization__currencies {
  margin: 0;
  padding: 0;
  list-style: none;
}

.cd-localization__rule {
  width: 85px;
  height: 1px;
  margin: 9px 0;
  border: 0;
  border-top: 1px solid var(--cd-grey-500);
}

.cd-localization__language {
  display: block;
  width: 85px;
  font-size: 16px;
  color: inherit;
  text-decoration: none;
}

.cd-localization__language--current {
  color: var(--cd-black);
  font-weight: 700;
}

.cd-localization__heading {
  margin: 14px 0 18px;
  font-size: 14px;
  white-space: normal;
}

.cd-localization__currencies {
  display: flex;
  gap: 18px;
}

.cd-localization__currency {
  display: flex;
  flex-direction: column;
  align-items: center;
  font-size: 12px;
  color: inherit;
  text-decoration: none;
}

.cd-localization__symbol {
  display: flex;
  align-items: center;
  justify-content: center;
  width: 24px;
  height: 24px;
  margin-bottom: 9px;
  border: 1px solid transparent;
  border-radius: 50%;
  box-shadow: 0 0 0 1px var(--cd-shadow);
  color: var(--cd-black);
}

.cd-localization__currency:hover .cd-localization__symbol,
.cd-localization__symbol--current {
  background: var(--cd-black);
  color: var(--cd-white);
}

.cd-localization__done {
  display: block;
  width: 100%;
  margin-top: 18px;
  padding: 10px 16px;
  border: 0;
  background: transparent;
  color: var(--cd-magenta);
  font-family: inherit;
  font-size: 14px;
  font-weight: 700;
  cursor: pointer;
}
</style>
