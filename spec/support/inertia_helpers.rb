# frozen_string_literal: true

# A partial-reload GET — what Inertia's client sends for `router.reload(only:
# [...])`, which is how "Show more" asks for the next page of donations without
# rebuilding the rest of the page.
#
# `inertia_rails` ships `inertia_reload_only`, but it sends no
# `X-Inertia-Version` header, and `InertiaRails::Middleware` answers a versioned
# GET whose version does not match with a **409** and an `X-Inertia-Location`
# telling the client to hard-reload. That is correct behaviour — it is how a
# deploy mid-session forces a fresh asset load — but it means the gem's helper
# cannot exercise a successful partial reload. Sending the configured version
# does.
#
# The other difference from the gem's helper: that one repeats
# `request.fullpath`, so it cannot vary the query string. This takes a path, so a
# spec can ask for page 2.
module InertiaPartialRequests
  def inertia_partial_get(path, only:, component:, params: {})
    get path, params: params, headers: {
      "X-Inertia" => "true",
      "X-Inertia-Version" => inertia_asset_version,
      "X-Inertia-Partial-Data" => Array(only).join(","),
      "X-Inertia-Partial-Component" => component
    }
  end

  def inertia_asset_version
    version = InertiaRails.configuration.version
    version.respond_to?(:call) ? version.call : version
  end
end

RSpec.configure do |config|
  config.include InertiaPartialRequests, type: :request
end
