# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Placeholder page' do
  it 'renders the Placeholder Inertia component with its props' do
    get root_path

    expect(response).to have_http_status(:ok)
    expect(inertia).to render_component('Placeholder')
    # `errors` is always present — config.always_include_errors_hash in
    # config/initializers/inertia_rails.rb.
    expect(inertia).to have_exact_props(errors: {}, message: 'Phase 0 bootstrap OK', phase: 0)
  end
end
