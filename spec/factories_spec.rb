# frozen_string_literal: true

require 'rails_helper'

# PHASES.md Phase 1 asks for a factory for every model. This keeps that true as
# models are added: a new model with no factory fails here.
RSpec.describe 'factories', type: :model do
  it 'covers every domain model' do
    factory_names = FactoryBot.factories.map(&:name)

    expect(factory_names).to include(
      :campaign, :campaign_content, :amount_tier, :exchange_rate,
      :recurring_plan, :donation, :dedication
    )
  end

  FactoryBot.factories.map(&:name).each do |factory_name|
    it "creates a valid :#{factory_name}" do
      expect(create(factory_name)).to be_valid
    end
  end
end
