# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BookPart do
  describe '#status' do
    it { expect(described_class.new(number: 1, title: 'A', pitch: 'p', free: true).status).to eq 'Free' }
    it { expect(described_class.new(number: 2, title: 'B', pitch: 'p').status).to eq 'Back in stores soon' }
    it { expect(described_class.new(number: 2, title: 'B', pitch: 'p', shops: { amazon: 'https://a' }).status).to eq 'Out now' }
    it { expect(described_class.new(number: 5, title: 'E', pitch: 'p', coming: '2027').status).to eq 'Coming 2027' }
  end

  describe '.all' do
    it { expect(described_class.all.map(&:number)).to eq [1, 2, 3, 4, 5] }
    it { expect(described_class.all.count(&:free?)).to eq 1 }
    it { expect(described_class.all.last.coming?).to be true }
  end
end
