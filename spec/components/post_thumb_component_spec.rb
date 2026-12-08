# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PostThumbComponent, type: :component do
  include ViewComponent::TestHelpers

  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let(:post) { create :post, site: site, layout: layout }
  let(:tags) { [] }
  let(:nsfw_mode) { 'blur' }

  before do
    BlogPostTag.without_mirror { tags.each { post.tags << Tag.create!(name: _1) } }
    render_inline described_class.new(post: Comfy::Blog::Post.includes(:tags).find(post.id), nsfw_mode: nsfw_mode)
  end

  it 'shows the post rows’ thumbnail size' do
    expect(page).to have_css '.rd-thumb img[width="512"][height="512"][loading="lazy"]'
  end

  it { expect(page).to have_no_css '.rd-nsfw' }

  context 'when NSFW and blurring' do
    let(:tags) { %w[NSFW] }

    it { expect(page).to have_css '.rd-thumb.rd-nsfw' }
    it { expect(page).to have_css '.rd-nsfw__label', text: 'NSFW' }
  end

  context 'when NSFW and showing' do
    let(:tags) { %w[NSFW] }
    let(:nsfw_mode) { 'show' }

    it { expect(page).to have_no_css '.rd-nsfw' }
  end
end
