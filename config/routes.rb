Rails.application.routes.draw do
  # Vite's dev server is bound to localhost, so send 127.0.0.1 to the same host
  # to keep the asset origin consistent. Development only — in test this would
  # swallow Capybara's requests, which are served from 127.0.0.1.
  if Rails.env.development?
    constraints(host: "127.0.0.1") do
      get "(*path)", to: redirect { |params, req| "#{req.protocol}localhost:#{req.port}/#{params[:path]}" }
    end
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Phase 0 placeholder. Phase 4 replaces this with
  # /:locale/:currency/campaigns/:slug (D-05).
  root "pages#placeholder"
end
