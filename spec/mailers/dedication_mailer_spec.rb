# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DedicationMailer do
  # Never delivered while config.x.deliver_dedication_emails is false (D-09), so
  # these examples build the message directly. That is the point: the mailer is
  # a real, renderable message rather than a placeholder the flag hides.
  def notification_for(donation) = described_class.with(donation: donation).notification

  let(:campaign) { create(:campaign, :with_contents) }

  describe 'an honour dedication' do
    let(:donation) do
      create(:donation, :paid, campaign: campaign, donor_first_name: 'Dana', donor_last_name: 'Levi')
    end

    let!(:dedication) do
      create(:dedication, dedicatable: donation, dedicatee_name: 'Sarah Cohen',
                          recipient_email: 'sarah@example.com',
                          personal_message: 'Thinking of you today.')
    end

    subject(:mail) { notification_for(donation.reload) }

    it 'is addressed to the recipient the donor named' do
      expect(mail.to).to eq([ 'sarah@example.com' ])
    end

    it 'says who gave and who it honours' do
      expect(mail.subject).to eq('Dana Levi made a donation in honour of Sarah Cohen')
    end

    it 'names the campaign and carries the personal message' do
      body = mail.text_part.decoded

      expect(body).to include('Dana Levi', 'Sarah Cohen', campaign.content_for(:en).title)
      expect(body).to include('Thinking of you today.')
    end

    it 'never states the amount' do
      # A dedication notification does not need the sum, and leaving it out
      # means D-07's privacy modes — which govern cards on the page — never have
      # to be reinterpreted for a private message.
      [ mail.text_part.decoded, mail.html_part.decoded ].each do |body|
        expect(body).not_to include('₪')
        expect(body).not_to include('180')
      end
    end

    it 'greets the recipient generically when the donor named no one' do
      expect(dedication.recipient_name).to be_nil
      expect(mail.text_part.decoded).to include('Hello,')
    end
  end

  describe 'a memory dedication' do
    let(:donation) { create(:donation, :paid, campaign: campaign) }

    before do
      create(:dedication, :memory, dedicatable: donation,
                                   dedicatee_name: 'Yosef Levi', recipient_name: 'Ruth Levi')
    end

    subject(:mail) { notification_for(donation.reload) }

    it 'says in memory of, not in honour of' do
      expect(mail.subject).to include('in memory of Yosef Levi')
      expect(mail.subject).not_to include('honour')
    end

    it 'greets the recipient by the name the donor gave (D-06)' do
      expect(mail.text_part.decoded).to include('Hello Ruth Levi,')
    end
  end

  describe 'an installment of a recurring plan' do
    it "renders from the plan's dedication, which the installment does not carry (D-02)" do
      plan = create(:recurring_plan, campaign: campaign, donor_first_name: 'Noa', donor_last_name: 'Bar')
      create(:dedication, dedicatable: plan, dedicatee_name: 'Miriam Bar')
      installment = plan.generate_installments!.first
      installment.mark_paid!

      mail = notification_for(installment)

      expect(installment.dedication).to be_nil
      expect(mail.subject).to eq('Noa Bar made a donation in honour of Miriam Bar')
    end
  end

  describe 'in Hebrew' do
    it 'renders from the he locale (Phase 7 owns the wording)' do
      donation = create(:donation, :paid, campaign: campaign,
                                          donor_first_name: 'דנה', donor_last_name: 'לוי')
      create(:dedication, dedicatable: donation, dedicatee_name: 'שרה כהן')

      # `.message` forces the mail to render *inside* the block: a MessageDelivery
      # is lazy, and asking it for a subject afterwards renders in `en` again.
      mail = I18n.with_locale(:he) { notification_for(donation.reload).message }

      expect(mail.subject).to include('לכבוד שרה כהן')
    end
  end
end
