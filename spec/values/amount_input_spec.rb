# frozen_string_literal: true

require "rails_helper"

# The donation form submits a string, and this is what turns it into money.
#
# The rejections are the point of the file. `Money.from_major` raises on a Float
# rather than rounding one and there is deliberately no `#to_f` in the money
# layer, so the only way a Float could get in is through a parser that reached
# for `to_f` — which is why every input `to_f` would happily and wrongly swallow
# is asserted here to be refused instead.
RSpec.describe AmountInput do
  describe ".parse" do
    describe "what it accepts" do
      it "reads whole major units" do
        result = described_class.parse("180", "ILS")

        expect(result).to be_valid
        expect(result.money).to eq(Money.from_minor(18_000, "ILS"))
      end

      it "pads a single decimal place" do
        expect(described_class.parse("180.5", "ILS").amount_minor).to eq(18_050)
      end

      it "reads two decimal places exactly" do
        expect(described_class.parse("180.50", "ILS").amount_minor).to eq(18_050)
        expect(described_class.parse("0.01", "ILS").amount_minor).to eq(1)
      end

      # A paste out of a spreadsheet or an email, not a different number.
      it "tolerates surrounding whitespace" do
        expect(described_class.parse(" 180 ", "ILS").amount_minor).to eq(18_000)
      end

      it "parses in the currency it is given" do
        result = described_class.parse("50.25", "GBP")

        expect(result.money).to eq(Money.from_minor(5_025, "GBP"))
      end

      # Exact on the way in, so there is nothing to refuse.
      it "accepts an Integer" do
        expect(described_class.parse(180, "ILS").amount_minor).to eq(18_000)
      end

      # 18_000 agorot is not 18_000.000000000001 agorot. Asserted rather than
      # assumed, because this is the number that gets charged.
      it "produces an Integer, never a Float" do
        expect(described_class.parse("180.07", "ILS").amount_minor).to be_a(Integer)
      end
    end

    describe "what it refuses, and why each one matters" do
      # `"180.005".to_f * 100` is 18000.499999999996. Rounding that gives ₪180,
      # truncating gives ₪180, and both are an app deciding for a donor what
      # they meant by a number it cannot represent.
      it "refuses more decimal places than the currency has" do
        result = described_class.parse("180.005", "ILS")

        expect(result).not_to be_valid
        expect(result.reason).to eq(:malformed)
        expect(result.money).to be_nil
      end

      # `"1,800".to_f` is 1.0. This is the input where a silent parser is not
      # merely imprecise but off by three orders of magnitude — and the comma is
      # a decimal separator in much of the world, so there is no safe guess.
      it "refuses a thousands separator" do
        expect(described_class.parse("1,800", "ILS").reason).to eq(:malformed)
      end

      it "refuses a trailing decimal point" do
        expect(described_class.parse("180.", "ILS").reason).to eq(:malformed)
      end

      it "refuses a leading decimal point" do
        expect(described_class.parse(".5", "ILS").reason).to eq(:malformed)
      end

      it "refuses a negative amount" do
        expect(described_class.parse("-180", "ILS").reason).to eq(:malformed)
      end

      # `"1e3".to_f` is 1000.0 — a number no donor typed.
      it "refuses scientific notation" do
        expect(described_class.parse("1e3", "ILS").reason).to eq(:malformed)
      end

      it "refuses anything that is not a number at all" do
        expect(described_class.parse("one hundred", "ILS").reason).to eq(:malformed)
        expect(described_class.parse("180 ₪", "ILS").reason).to eq(:malformed)
        expect(described_class.parse("١٨٠", "ILS").reason).to eq(:malformed)
      end

      it "refuses zero, in either spelling" do
        expect(described_class.parse("0", "ILS").reason).to eq(:not_positive)
        expect(described_class.parse("0.00", "ILS").reason).to eq(:not_positive)
      end

      it "refuses an empty or missing amount" do
        expect(described_class.parse("", "ILS").reason).to eq(:blank)
        expect(described_class.parse("   ", "ILS").reason).to eq(:blank)
        expect(described_class.parse(nil, "ILS").reason).to eq(:blank)
      end

      it "refuses an absurd amount rather than writing it to a bigint" do
        expect(described_class.parse("100000001", "ILS").reason).to eq(:too_large)
        expect(described_class.parse(described_class::MAX_MAJOR_UNITS.to_s, "ILS")).to be_valid
      end

      # The house rule, stated as an example: a Float is refused at every door
      # in the money layer, and this is one of the doors.
      it "refuses a Float outright" do
        expect(described_class.parse(180.0, "ILS").reason).to eq(:malformed)
      end
    end

    it "has a message on file for every reason it can give" do
      described_class::REASONS.each do |reason|
        expect(I18n.exists?("donations.errors.amount.#{reason}")).to be(true), "missing en message for #{reason}"
        expect(I18n.exists?("donations.errors.amount.#{reason}", :he)).to be(true), "missing he message for #{reason}"
      end
    end
  end
end
