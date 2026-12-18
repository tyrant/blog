# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PostContentImages do
  let(:metadata) { { 'width' => 2800, 'height' => 1400, 'analyzed' => true } }
  let(:blob) { create :active_storage_blob, metadata: metadata }
  let(:src) { "https://mikeyclarke.co.nz/rails/active_storage/blobs/redirect/#{blob.signed_id}/photo.jpg" }
  let(:html) { "<p><img src=\"#{src}\"></p>" }
  let(:images) { Nokogiri::HTML.fragment(described_class.new(html).to_html).css('img') }
  let(:img) { images.first }

  describe '.variant' do
    let(:transformations) { described_class.variant(blob).variation.transformations }

    it { expect(transformations[:resize_to_limit]).to eq [1400, nil] }
    it { expect(transformations[:format]).to eq 'webp' }

    it 'is filed under the digest a request for its URL looks up, so the copy made ahead is the one served' do
      [1400, 1200, 800].each do |width|
        variation = described_class.variant(blob, width).variation
        expect(ActiveStorage::Variation.decode(variation.key).digest).to eq variation.digest
      end
    end

    it { expect(described_class.variant(blob, 800).variation.transformations[:resize_to_limit]).to eq [800, nil] }
  end

  describe '.widths' do
    it { expect(described_class.widths(blob)).to eq [800, 1200, 1400] }

    context 'with a picture 1000 px wide' do
      let(:metadata) { { 'width' => 1000, 'height' => 500 } }

      it { expect(described_class.widths(blob)).to eq [800, 1400] }
    end

    context 'with a picture 800 px wide' do
      let(:metadata) { { 'width' => 800, 'height' => 600 } }

      it { expect(described_class.widths(blob)).to eq [1400] }
    end

    context 'with a picture whose size is unknown' do
      let(:metadata) { {} }

      it { expect(described_class.widths(blob)).to eq [1400] }
    end
  end

  describe '.blobs' do
    let(:html) { "<img src=\"#{src}\"><img src=\"https://example.com/cat.jpg\">" }

    it { expect(described_class.blobs(html)).to eq [blob] }
  end

  describe '#to_html' do
    context 'with an uploaded picture wider than 1400 px' do
      it { expect(img['src']).to start_with '/rails/active_storage/representations/redirect/' }
      it { expect(img['width']).to eq '1400' }
      it { expect(img['height']).to eq '700' }
      it { expect(img['fetchpriority']).to eq 'high' }
      it { expect(img['loading']).to be_nil }
      it { expect(img['decoding']).to eq 'async' }
      it { expect(img['srcset'].split(', ').map { it.split.last }).to eq %w[800w 1200w 1400w] }
      it { expect(img['srcset'].split(', ').last.split.first).to eq img['src'] }
      it { expect(img['sizes']).to eq described_class::SIZES }
    end

    context 'with an uploaded picture 1000 px wide' do
      let(:metadata) { { 'width' => 1000, 'height' => 500, 'analyzed' => true } }

      it { expect(img['srcset'].split(', ').map { it.split.last }).to eq %w[800w 1000w] }
    end

    context 'with an uploaded picture 800 px wide' do
      let(:metadata) { { 'width' => 800, 'height' => 600, 'analyzed' => true } }

      it { expect(img['width']).to eq '800' }
      it { expect(img['height']).to eq '600' }
      it { expect(img['srcset']).to be_nil }
      it { expect(img['sizes']).to be_nil }
    end

    context 'with a full-bleed picture' do
      let(:html) { "<img class=\"img-full\" src=\"#{src}\">" }

      it { expect(img['sizes']).to eq described_class::FULL_BLEED_SIZES }
    end

    context 'with a picture whose size is unknown' do
      let(:metadata) { {} }

      it { expect(img['src']).to start_with '/rails/active_storage/representations/redirect/' }
      it { expect(img['width']).to be_nil }
      it { expect(img['srcset']).to be_nil }
    end

    context 'with a picture sized by its own style' do
      let(:html) { "<img src=\"#{src}\" style=\"width: 66%; margin: auto;\">" }

      it { expect(img['width']).to be_nil }
      it { expect(img['style']).to eq 'width: 66%; margin: auto;' }
    end

    context 'with a GIF' do
      let(:blob) { create :active_storage_blob, content_type: 'image/gif', metadata: metadata }

      it { expect(img['src']).to eq src }
    end

    context 'with a picture from another site' do
      let(:html) { '<img src="https://example.com/cat.jpg">' }

      it { expect(img['src']).to eq 'https://example.com/cat.jpg' }
    end

    context 'with a second picture' do
      let(:html) { "<img src=\"#{src}\"><img src=\"https://example.com/cat.jpg\">" }

      it { expect(images.last['loading']).to eq 'lazy' }
      it { expect(images.last['fetchpriority']).to be_nil }
    end

    context 'with a pasted-in emoji before the picture' do
      let(:html) { "<img alt=\"😂\"><img src=\"#{src}\">" }

      it { expect(images.first['decoding']).to be_nil }
      it { expect(images.last['fetchpriority']).to eq 'high' }
    end
  end
end
