# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Placeholder page' do
  it 'renders the Vue component in the browser' do
    visit root_path

    # Text only exists once Vue has mounted and rendered the Inertia page.
    expect(page).to have_css('[data-testid="placeholder-heading"]', text: 'Phase 0 bootstrap OK')
    expect(page).to have_css('[data-testid="placeholder-phase"]', text: 'Phase 0')
  end
end
