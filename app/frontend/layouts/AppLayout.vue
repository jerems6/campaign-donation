<script setup lang="ts">
/**
 * The app chrome: a sticky top bar carrying the combined language/currency
 * control, and a slot for the page.
 *
 * The bar is deliberately thin. The reference site's header also holds a
 * hamburger, a cart, a search box and a login button, all of which D-00 puts out
 * of scope — reproducing them as dead ornaments would be worse than leaving them
 * out.
 */
import LocalizationMenu from '@/components/LocalizationMenu.vue'

defineProps<{
  locale: string
  currency: string
  availableLocales: string[]
  availableCurrencies: string[]
  slug: string
}>()
</script>

<template>
  <div class="cd-app">
    <header class="cd-app__bar">
      <div class="cd-app__bar-inner">
        <span class="cd-app__wordmark">Campaign Donation</span>

        <LocalizationMenu
          :locale="locale"
          :currency="currency"
          :available-locales="availableLocales"
          :available-currencies="availableCurrencies"
          :slug="slug"
        />
      </div>
    </header>

    <main class="cd-app__main">
      <slot />
    </main>
  </div>
</template>

<style scoped>
.cd-app {
  min-height: 100vh;
}

.cd-app__bar {
  position: sticky;
  top: 0;
  z-index: 30;
  background: var(--cd-white);
  border-bottom: 1px solid var(--cd-grey-300);
}

.cd-app__bar-inner {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  max-width: var(--cd-page-width);
  margin: 0 auto;
  padding: 12px 16px;
}

.cd-app__wordmark {
  color: var(--cd-magenta);
  font-size: 20px;
  font-weight: 800;
  letter-spacing: -0.01em;
}

.cd-app__main {
  display: block;
}
</style>
