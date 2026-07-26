<script setup lang="ts">
/**
 * The campaign's authored body: Action Text's sanitised HTML, rendered on the
 * server (D-13) and dropped into the page with `v-html`.
 *
 * Two things about this markup that are not obvious and that the styling here
 * has to respect.
 *
 * **It already has its own "About the Project" heading.** The seeded body opens
 * with one, because it is a copy of the reference site's authored content. This
 * component therefore renders no section heading of its own — adding one would
 * put two on the page.
 *
 * **It is hostile.** The body still carries JGive's CSS-module class names
 * (`MenuItemAbout-module__header___wpi2I`, `RichTextContent-module__…`) and
 * MUI's `mui-*` utilities, because Action Text's sanitizer keeps `class` while
 * stripping `style`, `id`, `data-*`, `target` and `rel`. Nothing this app
 * defines may share a name with any of them, and nothing may reach in except
 * deliberately: every rule below is nested under `.cd-rich-body` and reaches the
 * injected nodes through `:deep()`. There are no global element selectors
 * anywhere in this app (see `styles/base.css`).
 *
 * Sanitisation happens server-side, in Action Text, before this string is
 * serialised — this component does not re-sanitise and must not be handed
 * anything else.
 */
defineProps<{ html: string }>()
</script>

<template>
  <!-- eslint-disable-next-line vue/no-v-html -- Action Text's sanitised output -->
  <div class="cd-rich-body" data-testid="campaign-body" v-html="html" />
</template>

<style scoped>
.cd-rich-body {
  color: var(--cd-text);
  font-size: 16px;
  line-height: 1.6;
  overflow-wrap: break-word;
}

.cd-rich-body :deep(h1),
.cd-rich-body :deep(h2) {
  margin: 32px 0 12px;
  font-size: 24px;
  font-weight: 700;
  line-height: 1.25;
}

/* The body's own section heading — 18px/700, D-11's "section head". */
.cd-rich-body :deep(h3),
.cd-rich-body :deep(h4) {
  margin: 28px 0 8px;
  font-size: 18px;
  font-weight: 700;
  line-height: 1.3;
}

.cd-rich-body :deep(p) {
  margin: 0 0 16px;
}

.cd-rich-body :deep(ul),
.cd-rich-body :deep(ol) {
  margin: 0 0 16px;
  padding-inline-start: 24px;
}

.cd-rich-body :deep(li) {
  margin-bottom: 8px;
}

.cd-rich-body :deep(blockquote) {
  margin: 24px 0;
  padding: 12px 20px;
  border-inline-start: 3px solid var(--cd-accent);
  background: var(--cd-grey-100);
}

.cd-rich-body :deep(blockquote p:last-child) {
  margin-bottom: 0;
}

.cd-rich-body :deep(figure) {
  margin: 24px 0;
}

/* The images inside this body are the one place D-10 permits an external host,
   and they are large originals — constrain them here rather than globally. */
.cd-rich-body :deep(img) {
  display: block;
  max-width: 100%;
  height: auto;
  border-radius: 8px;
}

.cd-rich-body :deep(figcaption) {
  margin-top: 8px;
  color: var(--cd-grey-700);
  font-size: 14px;
}

.cd-rich-body :deep(a) {
  color: var(--cd-magenta);
}

.cd-rich-body :deep(table) {
  max-width: 100%;
  border-collapse: collapse;
}
</style>
