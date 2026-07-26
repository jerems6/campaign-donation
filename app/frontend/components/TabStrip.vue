<script setup lang="ts">
/**
 * The campaign's tab strip.
 *
 * All five tabs render, because the strip is part of the page's shape and a
 * lone "Project Info" tab would not look like the reference. Only Project Info
 * has anything behind it: Leaderboard, Teams, Non-Profit Info and Updates are
 * out of scope (D-00).
 *
 * **They are inert, not broken.** Each is a real `<button disabled>` — greyed,
 * not focusable, announcing itself as disabled to a screen reader, and carrying
 * a title that says why. The alternative, an `<a href>` to a route that does not
 * exist, would look identical until someone clicked it and got a 404; a tab that
 * plainly cannot be pressed is honest about the scope.
 */
import { t } from '@/lib/strings'
import type { StringKey } from '@/lib/strings'

const props = defineProps<{ locale: string }>()

const TABS: Array<{ id: string; key: StringKey; available: boolean }> = [
  { id: 'project-info', key: 'tabProjectInfo', available: true },
  { id: 'leaderboard', key: 'tabLeaderboard', available: false },
  { id: 'teams', key: 'tabTeams', available: false },
  { id: 'non-profit-info', key: 'tabNonProfitInfo', available: false },
  { id: 'updates', key: 'tabUpdates', available: false },
]

const unavailableTitle = t('tabUnavailable', props.locale)
</script>

<template>
  <nav class="cd-tabs" data-testid="tab-strip">
    <ul class="cd-tabs__list">
      <li v-for="tab in TABS" :key="tab.id">
        <button
          type="button"
          class="cd-tabs__tab"
          :class="{
            'cd-tabs__tab--active': tab.available,
            'cd-tabs__tab--inert': !tab.available,
          }"
          :disabled="!tab.available"
          :aria-current="tab.available ? 'page' : undefined"
          :title="tab.available ? undefined : unavailableTitle"
          :data-testid="`tab-${tab.id}`"
        >
          {{ t(tab.key, locale) }}
        </button>
      </li>
    </ul>
  </nav>
</template>

<style scoped>
.cd-tabs {
  border-bottom: 1px solid var(--cd-grey-300);
}

.cd-tabs__list {
  display: flex;
  gap: 8px;
  max-width: var(--cd-tabs-width);
  margin: 0 auto;
  padding: 0;
  overflow-x: auto;
  list-style: none;
}

.cd-tabs__tab {
  padding: 12px 16px;
  border: 0;
  border-bottom: 2px solid transparent;
  background: transparent;
  color: var(--cd-black);
  font-family: inherit;
  font-size: 14px;
  font-weight: 500;
  white-space: nowrap;
  cursor: pointer;
}

.cd-tabs__tab--active {
  border-bottom-color: var(--cd-magenta);
  color: var(--cd-magenta);
}

.cd-tabs__tab--inert {
  color: var(--cd-grey-500);
  cursor: default;
}
</style>
