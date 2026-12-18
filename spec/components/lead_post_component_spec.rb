# frozen_string_literal: true

require 'rails_helper'

RSpec.describe LeadPostComponent, type: :component do
  include ViewComponent::TestHelpers

  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let(:published_at) { 2.days.ago }
  let(:post) { create :post, site: site, layout: layout, published_at: published_at, custom_title: 'Lemonade advice' }
  let(:picture) { '' }
  let(:img) { page.find('.rd-lead__pic img') }

  before do
    post.update_column(:content_cache, "#{picture}<p>Image source: https://example.com/x</p><p>There is an AI mind-worm.</p>")
    render_inline described_class.new(post: Comfy::Blog::Post.includes(:tags).find(post.id), nsfw_mode: 'blur')
  end

  it { expect(page).to have_css '.rd-lead__title a', text: 'Lemonade advice' }
  it { expect(page).to have_css '.rd-lead__excerpt', text: 'There is an AI mind-worm.' }
  it { expect(page).to have_no_text 'Image source' }
  it { expect(page).to have_css '.rd-sticker', text: 'NEW!' }

  it 'asks for its picture first, as the largest thing on the home page' do
    expect(page).to have_css '.rd-lead__pic img[fetchpriority="high"]'
  end

  context 'with an uploaded picture' do
    let(:blob) { create :active_storage_blob }
    let(:picture) { "<img src=\"http://localhost:3000/rails/active_storage/blobs/redirect/#{blob.signed_id}/x.jpg\">" }
    let(:candidates) { img[:srcset].split(', ').map(&:split) }

    it { expect(img[:src]).to start_with '/rails/active_storage/representations/redirect/' }
    it { expect(candidates.map(&:last)).to eq %w[800w 1100w] }
    it { expect(candidates.last.first).to eq img[:src] }
    it { expect(candidates.first.first).not_to eq img[:src] }
    it { expect(img[:sizes]).to eq described_class::SIZES }
  end

  context 'with a hotlinked picture' do
    let(:picture) { '<img src="https://example.com/cat.jpg">' }

    it { expect(img[:src]).to eq 'https://example.com/cat.jpg' }
    it { expect(img[:srcset]).to be_nil }
    it { expect(img[:sizes]).to be_nil }
  end

  context 'when the newest post is two months old' do
    let(:published_at) { 2.months.ago }

    it { expect(page).to have_css '.rd-sticker', text: 'Latest' }
  end
end
