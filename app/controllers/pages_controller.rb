# frozen_string_literal: true

# Phase 0 placeholder only — proves the Rails → Inertia → Vue round trip.
# Phase 4 owns the real CampaignsController.
class PagesController < InertiaController
  def placeholder
    render inertia: "Placeholder", props: {
      message: "Phase 0 bootstrap OK",
      phase: 0
    }
  end
end
