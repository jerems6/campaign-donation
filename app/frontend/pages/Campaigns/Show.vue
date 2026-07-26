<script setup lang="ts">
/**
 * The campaign page (D-00: Project Info + Recent donations, nothing else).
 *
 * It composes the props and holds none of its own state. Two things about it
 * are load-bearing rather than incidental:
 *
 * **No component reads a prop through another.** A partial reload can resolve
 * `donations` and leave `campaign`, `progress` and `amountTiers` unbuilt
 * (D-13), so every piece takes exactly what it needs from the payload and
 * nothing derives one prop from another.
 *
 * **This page renders no "About the Project" heading.** The authored body
 * already opens with one — see RichBody.vue.
 *
 * The campaign's `accentColor` is set as `--cd-accent` on the page root rather
 * than passed down, because the only thing that uses it is the progress bar's
 * heart marker and a custom property is how a per-campaign colour reaches a
 * scoped stylesheet without a prop chain.
 */
import { ref } from 'vue'
import { router } from '@inertiajs/vue3'
import type { CampaignPageProps } from '@/types'
import AppLayout from '@/layouts/AppLayout.vue'
import HeroCarousel from '@/components/HeroCarousel.vue'
import ProgressBlock from '@/components/ProgressBlock.vue'
import DonateSection from '@/components/DonateSection.vue'
import TabStrip from '@/components/TabStrip.vue'
import RichBody from '@/components/RichBody.vue'
import DonationList from '@/components/DonationList.vue'
import DonationModal from '@/components/DonationModal.vue'
import { donatePath } from '@/lib/urls'
import { t } from '@/lib/strings'

const props = defineProps<CampaignPageProps>()

/**
 * Opening the modal is a navigation to `/donate/amount` (D-06), asking for
 * `donationStep` alone — a partial reload of one string, so nothing on the page
 * behind the overlay is rebuilt.
 *
 * The clicked tier is held here rather than sent in the URL: it is a starting
 * value for a field, not a fact about the page, and putting it in the path would
 * make two URLs for the same step.
 */
const preselectAmount = ref<string | null>(null)

function openDonationForm(amount: string | null) {
  preselectAmount.value = amount

  router.get(
    donatePath(props.locale, props.currency, props.campaign.slug, 'amount'),
    {},
    { only: ['donationStep'], preserveState: true, preserveScroll: true },
  )
}
</script>

<template>
  <AppLayout
    :locale="locale"
    :currency="currency"
    :available-locales="availableLocales"
    :available-currencies="availableCurrencies"
    :slug="campaign.slug"
  >
    <div class="cd-campaign" :style="{ '--cd-accent': campaign.accentColor }">
      <!--
        Shown after a successful submit, and worded to match what actually
        happened: the donation exists as `pending` and is not in the feed below
        until the worker settles it (D-03, D-08).
      -->
      <p v-if="flash?.notice" class="cd-campaign__flash" role="status" data-testid="flash-notice">
        {{ flash.notice }}
      </p>

      <HeroCarousel :images="campaign.coverImages" :locale="locale" :title="campaign.title" />

      <div class="cd-campaign__banner">
        <h1 class="cd-campaign__title" data-testid="campaign-title">{{ campaign.title }}</h1>
        <p
          v-if="campaign.subtitle"
          class="cd-campaign__subtitle"
          data-testid="campaign-subtitle"
        >
          {{ campaign.subtitle }}
        </p>

        <ProgressBlock :progress="progress" :locale="locale" />

        <DonateSection :amount-tiers="amountTiers" :locale="locale" @donate="openDonationForm" />

        <a
          v-if="campaign.videoUrl"
          class="cd-campaign__video"
          :href="campaign.videoUrl"
          target="_blank"
          rel="noopener noreferrer"
          data-testid="campaign-video"
        >
          {{ t('watchVideo', locale) }}
        </a>
      </div>

      <TabStrip :locale="locale" />

      <div class="cd-campaign__columns">
        <div class="cd-campaign__content">
          <RichBody :html="campaign.body" />
        </div>

        <aside class="cd-campaign__aside">
          <DonationList :donations="donations" :locale="locale" />
        </aside>
      </div>
    </div>

    <!--
      Outside `.cd-campaign` deliberately. That element carries `overflow-x:
      clip` so the progress bar's 30px bleed does not widen the document, and a
      `position: fixed` overlay nested inside a clipping ancestor is clipped by
      it in some browsers. The modal belongs to the page, not to the column
      layout, so hanging it off the layout slot costs nothing.
    -->
    <DonationModal
      :step="donationStep"
      :locale="locale"
      :currency="currency"
      :slug="campaign.slug"
      :campaign-title="campaign.title"
      :amount-tiers="amountTiers"
      :preselect-amount="preselectAmount"
    />
  </AppLayout>
</template>

<style scoped>
/*
 * The progress bar bleeds 30px past its column on each side so its round caps
 * sit outside the text block (D-11a), which means the page has content wider
 * than the page. The reference contains that with `overflow-x: hidden` on its
 * own page root; this uses `clip` instead, which does the same visually but —
 * unlike `hidden` — does not turn this element into a scroll container, and so
 * does not silently break the `position: sticky` on the donations column
 * inside it.
 *
 * Without it the whole document is 60px wider than the viewport on a phone, and
 * everything from the nav to the blockquotes runs off the right edge.
 */
.cd-campaign {
  overflow-x: clip;
}

.cd-campaign__banner,
.cd-campaign__columns {
  max-width: var(--cd-page-width);
  margin: 0 auto;
  padding: 0 16px;
}

.cd-campaign__flash {
  max-width: var(--cd-page-width);
  margin: 16px auto 0;
  padding: 12px 16px;
  border: 1px solid var(--cd-green-mid);
  border-radius: var(--cd-radius-tier);
  background: var(--cd-green-bg);
  color: var(--cd-green-dark);
  font-size: 14px;
  line-height: 1.5;
}

.cd-campaign__banner {
  padding-top: 32px;
  padding-bottom: 24px;
}

.cd-campaign__title {
  margin: 0 0 8px;
  color: var(--cd-black);
  font-size: 32px;
  font-weight: 700;
  line-height: 1.2;
}

.cd-campaign__subtitle {
  margin: 0 0 24px;
  color: var(--cd-grey-700);
  font-size: 18px;
}

.cd-campaign__video {
  display: inline-block;
  color: var(--cd-magenta);
  font-size: 14px;
  font-weight: 500;
}

.cd-campaign__columns {
  display: grid;
  grid-template-columns: minmax(0, 1fr) 320px;
  gap: 40px;
  padding-top: 32px;
  padding-bottom: 60px;
}

@media (max-width: 900px) {
  .cd-campaign__columns {
    grid-template-columns: minmax(0, 1fr);
    gap: 32px;
  }

  .cd-campaign__title {
    font-size: 26px;
  }
}
</style>
