# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PostRowComponent, type: :component do
  include ViewComponent::TestHelpers

  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let(:post) do
    create :post, site: site, layout: layout, published_at: Time.zone.local(2026, 10, 13, 12),
                  custom_title: 'Lemonade advice', custom_slug: 'lemonade-advice'
  end
  let(:tags) { [] }
  let(:nsfw_mode) { 'blur' }

  before do
    BlogPostTag.without_mirror { tags.each { post.tags << Tag.create!(name: _1) } }
    render_inline described_class.new(post: Comfy::Blog::Post.includes(:tags).find(post.id), nsfw_mode: nsfw_mode)
  end

  it { expect(page).to have_link 'Lemonade advice', href: '/blog/2026/10/lemonade-advice' }
  it { expect(page).to have_css 'time[datetime="2026-10-13"]', text: '13 Oct 2026' }
  it { expect(page).to have_no_css '.rd-nsfw' }

  context 'with a public topic and a private tag' do
    let(:tags) { %w[Whimsy cats] }

    it { expect(page).to have_link 'Whimsy', href: '/blog?category=Whimsy', class: 'rd-chip' }
    it { expect(page).to have_no_css '.rd-chip', text: 'cats' }
  end

  context 'when NSFW and blurring' do
    let(:tags) { %w[NSFW] }

    it { expect(page).to have_css '.rd-row__pic.rd-nsfw' }
    it { expect(page).to have_link 'NSFW', href: '/blog?category=NSFW', class: 'rd-chip--nsfw' }
  end

  context 'when NSFW and showing' do
    let(:tags) { %w[NSFW] }
    let(:nsfw_mode) { 'show' }

    it { expect(page).to have_no_css '.rd-nsfw' }
  end
end
