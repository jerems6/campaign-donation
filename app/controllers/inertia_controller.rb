# frozen_string_literal: true

class InertiaController < ApplicationController
  # The one shared prop (Phase 6). It exists because a successful donate is a
  # redirect — POST to the create action, 303 to the campaign page — and the page
  # it lands on has to say something about a donation that is not on it yet: the
  # row is created `pending`, and only the worker's transition to `paid` puts it
  # in the feed (D-03, D-08).
  #
  # Deliberately not a lambda. Flash is two strings already read off the session,
  # so D-13's "anything that costs a query or a render belongs in a lambda" does
  # not apply — the same reasoning as `availableLocales`.
  #
  # `compact` so the usual case is an empty hash rather than two nulls, and so a
  # component can branch on presence. A partial reload does not carry it at all:
  # Inertia filters shared props by `only` along with everything else, which is
  # why "Show more" still returns exactly `errors` and `donations`.
  inertia_share flash: -> { { notice: flash.notice, alert: flash.alert }.compact }
end
