# frozen_string_literal: true

require 'rails_helper'

RSpec.describe LeadPostComponent, type: :component do
  include ViewComponent::TestHelpers

  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let(:published_at) { 2.days.ago }
  let(:post) { create :post, site: site, layout: layout, published_at: published_at, custom_title: 'Lemonade advice' }

  before do
    post.update_column(:content_cache, '<p>Image source: https://example.com/x</p><p>There is an AI mind-worm.</p>')
    render_inline described_class.new(post: Comfy::Blog::Post.includes(:tags).find(post.id), nsfw_mode: 'blur')
  end

  it { expect(page).to have_css '.rd-lead__title a', text: 'Lemonade advice' }
  it { expect(page).to have_css '.rd-lead__excerpt', text: 'There is an AI mind-worm.' }
  it { expect(page).to have_no_text 'Image source' }
  it { expect(page).to have_css '.rd-sticker', text: 'NEW!' }

  it 'asks for its picture first, as the largest thing on the home page' do
    expect(page).to have_css '.rd-lead__pic img[fetchpriority="high"]'
  end

  context 'when the newest post is two months old' do
    let(:published_at) { 2.months.ago }

    it { expect(page).to have_css '.rd-sticker', text: 'Latest' }
  end
end
