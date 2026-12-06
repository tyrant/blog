# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ReadingSettings do
  subject(:settings) { described_class.from_cookie(raw) }

  describe '.from_cookie' do
    context 'with no cookie' do
      let(:raw) { nil }

      it { expect(settings.theme).to eq 'auto' }
      it { expect(settings.font).to eq 'site' }
      it { expect(settings.scale).to eq 1.0 }
      it { expect(settings.flags).to eq [] }
    end

    context 'with valid settings' do
      let(:raw) { { theme: 'dark', font: 'easy', scale: 1.3, flags: %w[roomy still] }.to_json }

      it { expect(settings.theme).to eq 'dark' }
      it { expect(settings.font).to eq 'easy' }
      it { expect(settings.scale).to eq 1.3 }
      it { expect(settings.flags).to eq %w[roomy still] }
    end

    context 'with unknown values' do
      let(:raw) { { theme: 'neon', font: 'comic-sans', scale: 'huge', flags: %w[roomy sparkles] }.to_json }

      it { expect(settings.theme).to eq 'auto' }
      it { expect(settings.font).to eq 'site' }
      it { expect(settings.scale).to eq 1.0 }
      it { expect(settings.flags).to eq %w[roomy] }
    end

    context 'with a scale out of range' do
      let(:raw) { { scale: 9 }.to_json }

      it { expect(settings.scale).to eq 1.5 }
    end

    context 'with malformed JSON' do
      let(:raw) { '{not json' }

      it { expect(settings.theme).to eq 'auto' }
    end

    context 'with JSON that is not an object' do
      let(:raw) { '[1, 2]' }

      it { expect(settings.theme).to eq 'auto' }
    end
  end

  describe '#html_classes' do
    context 'with defaults' do
      let(:raw) { nil }

      it { expect(settings.html_classes).to eq %w[redesign] }
    end

    context 'with dark, a font and flags' do
      let(:raw) { { theme: 'dark', font: 'hyper', flags: %w[contrast underline] }.to_json }

      it { expect(settings.html_classes).to eq %w[redesign dark rs-font-hyper rs-contrast rs-underline] }
    end
  end

  describe '#html_style' do
    let(:raw) { { scale: 1.2 }.to_json }

    it { expect(settings.html_style).to eq '--rs-scale: 1.2' }
  end
end
