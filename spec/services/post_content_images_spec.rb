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
      variation = described_class.variant(blob).variation
      expect(ActiveStorage::Variation.decode(variation.key).digest).to eq variation.digest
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
    end

    context 'with an uploaded picture narrower than 1400 px' do
      let(:metadata) { { 'width' => 800, 'height' => 600, 'analyzed' => true } }

      it { expect(img['width']).to eq '800' }
      it { expect(img['height']).to eq '600' }
    end

    context 'with a picture whose size is unknown' do
      let(:metadata) { {} }

      it { expect(img['src']).to start_with '/rails/active_storage/representations/redirect/' }
      it { expect(img['width']).to be_nil }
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
