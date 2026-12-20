# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'PostsController', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:category1) { Tag.create!(name: 'Shite Advice') }
  let!(:category2) { Tag.create!(name: 'Whimsy') }
  let!(:nsfw_category) { Tag.create!(name: 'NSFW') }
  let!(:post1) { create :post, site: site, layout: layout, published_at: 2.days.ago }
  let!(:post2) { create :post, site: site, layout: layout, published_at: 1.day.ago }
  let!(:post3) { create :post, site: site, layout: layout, published_at: Time.current }

  before do
    allow_any_instance_of(PostsController).to receive(:load_cms_site) do |controller|
      controller.instance_variable_set(:@cms_site, site)
    end
    allow(site).to receive(:blog_posts).and_return(Comfy::Blog::Post.where(site: site))
  end

  describe 'GET /blog' do
    before { get '/blog' }

    it { expect(response).to have_http_status :success }

    context 'with category filter' do
      let!(:categorization) { BlogPostTag.without_mirror { post1.tags << category1 } }

      before { get '/blog', params: { category: category1.name } }

      it { expect(response).to have_http_status :success }
    end

    context 'with year filter' do
      before { get '/blog', params: { year: Time.current.year } }

      it { expect(response).to have_http_status :success }
    end

    context 'with year and month filter' do
      before { get '/blog', params: { year: Time.current.year, month: Time.current.month } }

      it { expect(response).to have_http_status :success }
    end
  end

  describe 'the sidebar’s random post from each year' do
    include ActiveSupport::Testing::TimeHelpers

    let!(:post1) { create :post, site: site, layout: layout, published_at: Time.utc(2025, 6, 1) }
    let!(:post2) { create :post, site: site, layout: layout, published_at: Time.utc(2025, 7, 1) }
    let!(:post3) { create :post, site: site, layout: layout, published_at: Time.utc(2024, 6, 1) }
    let!(:draft) { create :post, site: site, layout: layout, published_at: Time.utc(2023, 6, 1), is_published: false }
    let(:picks) { Nokogiri::HTML(response.body).css('.rd-picks li a').map { it['href'] } }

    before do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      get post1.url(relative: true)
    end

    it { expect(picks).to eq [post2, post3].map { it.url(relative: true) } }

    it 'keeps its draw for the next page, without that page’s own post' do
      allow_any_instance_of(Array).to receive(:shuffle).and_raise('drawn again')
      get post3.url(relative: true)
      expect(picks).to contain_exactly(post1.url(relative: true)).or contain_exactly(post2.url(relative: true))
    end

    it 'drops a post unpublished since the draw' do
      post3.update!(is_published: false)
      get post1.url(relative: true)
      expect(picks).to eq [post2.url(relative: true)]
    end

    it 'draws again after ten minutes' do
      newest = create :post, site: site, layout: layout, published_at: Time.utc(2026, 6, 1)
      travel(11.minutes) { get post1.url(relative: true) }
      expect(picks.first).to eq newest.url(relative: true)
    end
  end

  describe 'GET /posts/:id/prev_nek' do
    let!(:categorization1) { BlogPostTag.without_mirror { post1.tags << category1 } }
    let!(:categorization2) { BlogPostTag.without_mirror { post2.tags << category2 } }

    before { get "/posts/#{post1.id}/prev_nek" }

    it { expect(response).to have_http_status :success }
    it { expect(response.body).to include category1.name }
    it { expect(response.body).to include category2.name }

    context 'with NSFW banish setting' do
      before { get "/posts/#{post1.id}/prev_nek", headers: { 'Cookie' => 'banish_nsfw_completely=true' } }

      it { expect(response).to have_http_status :success }
    end

    context 'when post does not exist' do
      before { get '/posts/999999/prev_nek' }

      it { expect(response).to have_http_status :not_found }
    end
  end

  describe 'NSFW filtering integration' do
    let!(:nsfw_post) { create :post, site: site, layout: layout }
    let!(:nsfw_categorization) { BlogPostTag.without_mirror { nsfw_post.tags << nsfw_category } }

    context 'with banish false' do
      before { get '/blog', headers: { 'Cookie' => 'banish_nsfw_completely=false' } }

      it { expect(response).to have_http_status :success }
    end

    context 'with banish true' do
      before { get '/blog', headers: { 'Cookie' => 'banish_nsfw_completely=true' } }

      it { expect(response).to have_http_status :success }
    end
  end

  describe 'pagination' do
    before do
      10.times { |i| create :post, site: site, layout: layout, published_at: i.days.ago }
      get '/blog'
    end

    it { expect(response).to have_http_status :success }
  end

  describe 'GET /blog.rss' do
    before { get '/blog.rss' }

    it { expect(response).to have_http_status :success }
    it { expect(response.body).to include post1.title }
    it { expect(response.body).to include '<pubDate>' }
  end
end
