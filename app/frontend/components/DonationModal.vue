<script setup lang="ts">
/**
 * The two-step donation modal (D-06), and the only thing in this app that
 * writes.
 *
 * **It is routed, not toggled.** `donationStep` is a prop, so `/donate/amount`
 * and `/donate/details` are real places: the browser's back button steps back
 * through them, a reload reopens the modal where it was, and — the reason that
 * matters most here — a validation failure has a URL for the server to redirect
 * to. Stepping is `router.get(..., { only: ['donationStep'] })`: a partial
 * reload of one string, so nothing behind the overlay is rebuilt (D-13).
 *
 * **The form's state outlives the round trip.** Both step navigations and the
 * submit pass `preserveState`, so this component is never remounted and the
 * `useForm` state — every field of step 1 included — survives. That is the whole
 * of "a failure on step 2 cannot discard step 1's amount": there is no second
 * copy of the data to lose, and `always_include_errors_hash` means the errors
 * arrive as a prop on the page it lands on.
 *
 * **The amount leaves here as a string.** `purposeAmount` is typed by the donor
 * or written by a tier button, and it crosses as text for `AmountInput` to parse
 * into integer minor units. Nothing on this side turns it into a number to send;
 * `lib/amount.ts` parses it only to draw the live total and to disable the
 * button, and the server's parse is the one that decides.
 */
import { computed, onBeforeUnmount, onMounted, watch } from 'vue'
import { router, useForm } from '@inertiajs/vue3'
import type { AmountTier, DonationFormData, DonationStep } from '@/types'
import DonationAmountStep from '@/components/DonationAmountStep.vue'
import DonationDetailsStep from '@/components/DonationDetailsStep.vue'
import { parseAmountMinor } from '@/lib/amount'
import { campaignPath, donatePath, donationsPath } from '@/lib/urls'
import { t } from '@/lib/strings'

const props = defineProps<{
  step: DonationStep
  locale: string
  currency: string
  slug: string
  campaignTitle: string
  amountTiers: AmountTier[]
  /**
   * The tier the donor clicked on the page, as the string `purposeAmount`
   * carries, or null for the plain DONATE button. Applied when the modal opens
   * and not while it is open, so it cannot overwrite something the donor typed.
   */
  preselectAmount: string | null
}>()

const form = useForm<DonationFormData>({
  recurring: false,
  // What the URL already established (D-04, D-05). Carried because D-06 lists
  // the field; the server charges in the URL's currency regardless.
  currency: props.currency,
  purposeAmount: '',
  months: 12,
  comment: '',
  privacy: 'public_donation',
  dedication: {
    hasDedication: false,
    dedicationType: 'honor',
    name: '',
    recipientName: '',
    email: '',
    personalMessage: '',
  },
  donor: { email: '', firstName: '', lastName: '', phone: '' },
  receipt: { differs: false, name: '', idNumber: '', foreignEntity: false },
})

const open = computed(() => props.step !== null)
const amountMinor = computed(() => parseAmountMinor(form.purposeAmount))

/**
 * `form.errors` is keyed by the form's own field paths, and the server keys its
 * errors by the same names on purpose (`DonationSubmission`), so the two line
 * up — but `base` is not a field, and a dotted path is not a property. One cast,
 * here, rather than a cast at every field that renders a message.
 */
const errors = computed(() => form.errors as unknown as Record<string, string | undefined>)

// Escape closes, as the localisation menu does. Bound to the document rather
// than to the dialog, because a modal should close from wherever focus happens
// to be inside it.
function onKeydown(event: KeyboardEvent) {
  if (event.key === 'Escape' && open.value) close()
}

onMounted(() => document.addEventListener('keydown', onKeydown))
onBeforeUnmount(() => document.removeEventListener('keydown', onKeydown))

watch(open, (isOpen, wasOpen) => {
  if (isOpen && !wasOpen && props.preselectAmount !== null) {
    form.purposeAmount = props.preselectAmount
  }
})

/**
 * A deep link straight to `/donate/details` — or a back button that lands there
 * after the modal was closed — arrives with no amount. Rather than render a step
 * 2 whose submit could only fail, send the donor to step 1.
 */
watch(
  () => [props.step, amountMinor.value] as const,
  ([step, minor]) => {
    if (step === 'details' && minor === null && !form.processing) goToStep('amount')
  },
  { immediate: true },
)

function visit(url: string) {
  router.get(
    url,
    {},
    { only: ['donationStep'], preserveState: true, preserveScroll: true },
  )
}

function goToStep(step: 'amount' | 'details') {
  visit(donatePath(props.locale, props.currency, props.slug, step))
}

function close() {
  visit(campaignPath(props.locale, props.currency, props.slug))
}

function submit() {
  form
    .transform((data) => ({
      ...data,
      // `recipientName` is only meaningful for a memory dedication (D-06), and
      // an honour dedication carrying one is invalid (D-02). A donor who filled
      // it in and then switched type would otherwise submit a value the field
      // no longer shows.
      dedication: {
        ...data.dedication,
        recipientName:
          data.dedication.dedicationType === 'memory' ? data.dedication.recipientName : '',
      },
    }))
    // Deliberately a plain visit with no `only`, `except` or `reset`.
    //
    // D-13 says a new paid donation shifts the feed's offset pagination by one,
    // so the pages a donor had already appended into `donations.items` are stale
    // the moment this succeeds and the feed has to be reset rather than appended
    // to. `reset: ['donations']` looks like the way to say that and is the wrong
    // tool here: Inertia's client treats any visit carrying `only`, `except` or
    // `reset` as a **partial reload** and sends the reset keys as the `only`
    // list, so the redirect would come back carrying `donations` alone — no
    // `flash`, no `donationStep`, and a modal that never closes.
    //
    // It is also unnecessary. `mergeProps` is applied only when the response is
    // a partial reload; on a full visit the incoming feed replaces the rendered
    // one outright. The redirect this submit follows is a full visit, so the
    // reset is what already happens.
    .post(donationsPath(props.locale, props.currency, props.slug), {
      preserveState: true,
      preserveScroll: true,
    })
}
</script>

<template>
  <div
    v-if="open"
    class="cd-modal"
    data-testid="donation-modal"
    @click.self="close"
  >
    <div
      class="cd-modal__dialog"
      role="dialog"
      aria-modal="true"
      aria-labelledby="cd-modal-title"
    >
      <header class="cd-modal__head">
        <div>
          <h2 id="cd-modal-title" class="cd-modal__title">
            {{ t('donationFormTitle', locale, { campaign: campaignTitle }) }}
          </h2>
          <p class="cd-modal__step" data-testid="donation-step">
            {{ t('stepOf', locale, { current: step === 'details' ? 2 : 1, total: 2 }) }}
          </p>
        </div>

        <button
          type="button"
          class="cd-modal__close"
          :aria-label="t('close', locale)"
          data-testid="donation-close"
          @click="close"
        >
          ×
        </button>
      </header>

      <!--
        `novalidate` on purpose. The email and phone inputs keep their types so a
        phone offers the right keyboard, but the browser's own validation is
        turned off: it silently blocks the submit with a tooltip that varies by
        browser, and it would mean two validators disagreeing about the same
        field. The server is the only authority on whether a donation is valid,
        and its messages are the ones the form renders.
      -->
      <form class="cd-modal__body" novalidate @submit.prevent="submit">
        <DonationAmountStep
          v-show="step === 'amount'"
          :form="form"
          :errors="errors"
          :locale="locale"
          :currency="currency"
          :amount-tiers="amountTiers"
          :amount-minor="amountMinor"
        />

        <DonationDetailsStep
          v-show="step === 'details'"
          :form="form"
          :errors="errors"
          :locale="locale"
        />

        <p v-if="errors.base" class="cd-modal__error" data-testid="donation-error-base">
          {{ errors.base }}
        </p>

        <footer class="cd-modal__foot">
          <button
            v-if="step === 'details'"
            type="button"
            class="cd-modal__secondary"
            data-testid="donation-back"
            @click="goToStep('amount')"
          >
            {{ t('back', locale) }}
          </button>

          <button
            v-if="step === 'amount'"
            type="button"
            class="cd-modal__primary"
            :disabled="amountMinor === null"
            data-testid="donation-continue"
            @click="goToStep('details')"
          >
            {{ t('continue', locale) }}
          </button>

          <button
            v-else
            type="submit"
            class="cd-modal__primary"
            :disabled="form.processing"
            data-testid="donation-submit"
          >
            {{ form.processing ? t('submitting', locale) : t('submitDonation', locale) }}
          </button>
        </footer>

        <p class="cd-modal__note" data-testid="donation-pending-note">
          {{ t('pendingNote', locale) }}
        </p>
      </form>
    </div>
  </div>
</template>

<style scoped>
.cd-modal {
  position: fixed;
  inset: 0;
  z-index: 60;
  display: flex;
  align-items: flex-start;
  justify-content: center;
  padding: 24px 16px;
  overflow-y: auto;
  background: rgba(0, 0, 0, 0.5);
}

.cd-modal__dialog {
  width: 100%;
  max-width: 520px;
  border-radius: 8px;
  background: var(--cd-white);
  box-shadow: 0 12px 40px rgba(0, 0, 0, 0.25);
}

.cd-modal__head {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 16px;
  padding: 20px 24px 12px;
  border-bottom: 1px solid var(--cd-grey-300);
}

.cd-modal__title {
  margin: 0;
  color: var(--cd-black);
  font-size: 18px;
  font-weight: 700;
}

.cd-modal__step {
  margin: 4px 0 0;
  color: var(--cd-grey-700);
  font-size: 13px;
}

.cd-modal__close {
  border: 0;
  background: none;
  color: var(--cd-grey-700);
  font-size: 26px;
  line-height: 1;
  cursor: pointer;
}

.cd-modal__body {
  padding: 20px 24px 24px;
}

.cd-modal__foot {
  display: flex;
  justify-content: flex-end;
  gap: 12px;
  margin-top: 24px;
}

.cd-modal__primary {
  padding: 12px 28px;
  border: 0;
  border-radius: var(--cd-radius-pill);
  background: var(--cd-magenta-light);
  color: var(--cd-white);
  font-family: inherit;
  font-size: 15px;
  font-weight: 500;
  cursor: pointer;
}

.cd-modal__primary:disabled {
  background: var(--cd-grey-400);
  cursor: default;
}

.cd-modal__secondary {
  padding: 12px 24px;
  border: 1px solid var(--cd-grey-300);
  border-radius: var(--cd-radius-pill);
  background: var(--cd-white);
  color: var(--cd-grey-800);
  font-family: inherit;
  font-size: 15px;
  cursor: pointer;
}

.cd-modal__error {
  margin: 16px 0 0;
  color: var(--cd-error);
  font-size: 13px;
}

.cd-modal__note {
  margin: 16px 0 0;
  color: var(--cd-grey-600);
  font-size: 12px;
  line-height: 1.5;
}
</style>
