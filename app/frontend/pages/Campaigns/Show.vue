<script setup lang="ts">
// Phase 4 renders the props and nothing else — no layout, no styling, no
// interaction. Phase 5 owns the real page (hero carousel, progress block, tab
// strip, donation cards) and replaces this template wholesale.
//
// The one thing worth keeping when it does: the donation card branches on
// whether a key is *present*, because that is exactly what D-07's server-side
// masking produces. There is no `privacy` field to switch on, deliberately.
import type { CampaignPageProps } from '@/types'

defineProps<CampaignPageProps>()
</script>

<template>
  <main>
    <h1 data-testid="campaign-title">{{ campaign.title }}</h1>
    <p data-testid="campaign-subtitle">{{ campaign.subtitle }}</p>

    <section data-testid="progress">
      <p data-testid="progress-raised">{{ progress.raised.formatted }}</p>
      <p data-testid="progress-goal">{{ progress.goal.formatted }}</p>
      <p data-testid="progress-percent">{{ progress.percent }}%</p>
      <p data-testid="progress-donor-count">{{ progress.donorCount }}</p>
    </section>

    <!-- Action Text's own sanitised output, rendered on the server. -->
    <article data-testid="campaign-body" v-html="campaign.body" />

    <ul data-testid="amount-tiers">
      <li v-for="tier in amountTiers" :key="tier.id" data-testid="amount-tier">
        {{ tier.label }} — {{ tier.amount.formatted }}
      </li>
    </ul>

    <section data-testid="donations">
      <ul>
        <li v-for="donation in donations.items" :key="donation.id" data-testid="donation-card">
          <span v-if="donation.amount" data-testid="donation-amount">{{ donation.amount.formatted }}</span>
          <span v-if="donation.amountIls" data-testid="donation-amount-ils">≈ {{ donation.amountIls.formatted }}</span>
          <span v-if="donation.donorName" data-testid="donation-donor-name">{{ donation.donorName }}</span>
          <span v-if="donation.comment" data-testid="donation-comment">{{ donation.comment }}</span>
          <time :datetime="donation.createdAt">{{ donation.createdAt }}</time>
        </li>
      </ul>
      <p data-testid="donations-total">{{ donations.totalCount }}</p>
    </section>
  </main>
</template>
