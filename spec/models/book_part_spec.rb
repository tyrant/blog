# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BookPart do
  describe '#status' do
    it { expect(described_class.new(number: 1, title: 'A', pitch: 'p', free: true).status).to eq 'Free' }
    it { expect(described_class.new(number: 2, title: 'B', pitch: 'p').status).to eq 'Back in stores soon' }
    it { expect(described_class.new(number: 2, title: 'B', pitch: 'p', shops: { amazon: 'https://a' }).status).to eq 'Out now' }
    it { expect(described_class.new(number: 5, title: 'E', pitch: 'p', coming: '2027').status).to eq 'Coming 2027' }
  end

  describe '#shop_links' do
    subject { described_class.new(number: 2, title: 'B', pitch: 'p', shops: { google: 'https://g', amazon: 'https://a' }).shop_links }

    it { is_expected.to eq [['Amazon Kindle', 'https://a'], ['Google Play Books', 'https://g']] }
  end

  describe '#blurb_partial' do
    it { expect(described_class.find('superb').blurb_partial).to eq 'application/blurbs/superb' }
    it { expect(described_class.all.last.blurb_partial).to be_nil }
  end

  describe '.all' do
    it { expect(described_class.all.map(&:number)).to eq [1, 2, 3, 4, 5] }
    it { expect(described_class.all.count(&:free?)).to eq 1 }
    it { expect(described_class.all.last.coming?).to be true }
  end

  describe '.find' do
    it { expect(described_class.find('superb').number).to eq 2 }
    it { expect { described_class.find('nope') }.to raise_error ActiveRecord::RecordNotFound }
  end
end
