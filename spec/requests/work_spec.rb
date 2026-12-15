# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'The tech blog at /work', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:tech) { Tag.create!(name: 'Tech') }
  let!(:work) do
    SubstackPublication.create!(key: 'work', name: 'Why won’t it just WORK?', category_label: 'Substack WORK',
                                publication_host: 'work.substack.com')
  end

  def tech_post(title, slug, days_ago, content: "<p>#{title} text.</p>")
    create(:post, site: site, layout: layout, published_at: days_ago.days.ago, custom_title: title, custom_slug: slug).tap do |post|
      post.update_column(:content_cache, content)
      BlogPostTag.without_mirror { post.tags << tech }
    end
  end

  let!(:older) { tech_post('HTML buttons', 'html-buttons', 3) }
  let!(:newer) { tech_post('Code-Fi', 'code-fi', 1) }
  let!(:advice) do
    create(:post, site: site, layout: layout, published_at: 2.days.ago, custom_title: 'Lemonade advice', custom_slug: 'lemonade')
      .tap { it.update_column(:content_cache, '<p>Advice.</p>') }
  end

  def page = Nokogiri::HTML(response.body)
  def path_for(post) = "/work/#{post.year}/#{post.month}/#{post.slug}"

  describe 'GET /work' do
    before { get '/work' }

    it 'lists the tech posts, newest first, and nothing else' do
      expect(page.css('.wk-item__title').map { it.text.squish }).to eq ['Code-Fi', 'HTML buttons']
    end

    it 'links each to its /work page' do
      expect(page.at_css('.wk-item__title a')['href']).to eq path_for(newer)
    end

    it 'shows an excerpt' do
      expect(page.at_css('.wk-item__excerpt').text).to eq 'Code-Fi text.'
    end

    it 'uses its own layout, linking nowhere else on the site' do
      expect(page.at_css('html')['class']).to include 'work'
      internal = page.css('a[href^="/"]').map { it['href'] }
      expect(internal).to all(start_with('/work'))
    end

    # The main site's layout carries a different marker, so a Turbo click from
    # it into /work does a full load and /work gets its own <html> class.
    it 'marks its layout for Turbo, apart from the main site' do
      marker = page.at_css('meta[name="site-layout"]')
      expect(marker['content']).to eq 'work'
      expect(marker['data-turbo-track']).to eq 'reload'
    end

    it 'offers a subscription to its own Substack' do
      expect(page.at_css('.wk-subscribe__form')['action']).to eq 'https://work.substack.com/subscribe'
    end
  end

  describe 'a tech post' do
    before { get path_for(older) }

    it 'shows it' do
      expect(response).to have_http_status :ok
      expect(page.at_css('h1').text).to eq 'HTML buttons'
      expect(page.at_css('.wk-prose').text).to include 'HTML buttons text.'
    end

    it 'links only to newer tech posts, skipping the advice in between' do
      expect(page.css('.wk-postnav a').map { it['href'] }).to eq [path_for(newer)]
    end

    it 'links nowhere else on the site' do
      expect(page.css('a[href^="/"]').map { it['href'] }).to all(start_with('/work'))
    end

    it 'gives its canonical address' do
      expect(page.at_css('link[rel=canonical]')['href']).to end_with path_for(older)
    end
  end

  it 'links a tech post’s published copies' do
    create :categorization, category: create(:category, label: 'Substack WORK', site: site), categorized: older,
                            url: 'https://work.substack.com/p/html-buttons'
    create :categorization, category: create(:category, label: 'Medium', site: site), categorized: older, url: 'https://medium.com/x'
    get path_for(older)
    expect(page.css('.wk-also a').map { it['href'] }).to eq ['https://work.substack.com/p/html-buttons', 'https://medium.com/x']
  end

  it 'moves a tech post’s old /blog address to /work' do
    get "/blog/#{older.year}/#{older.month}/html-buttons"
    expect(response).to have_http_status(:moved_permanently)
    expect(response).to redirect_to path_for(older)
  end

  it 'moves any other post’s /work address back to /blog' do
    get path_for(advice)
    expect(response).to redirect_to "/blog/#{advice.year}/#{advice.month}/lemonade"
  end

  it 'says when a post isn’t there' do
    get '/work/2020/1/nope'
    expect(response).to have_http_status :not_found
    expect(page.at_css('h1').text).to eq 'That page isn’t here'
  end

  it 'finds its posts however the Tech tag is cased' do
    tech.update!(name: 'tech')
    get '/work'
    expect(page.css('.wk-item__title').size).to eq 2
  end

  it 'has an RSS feed of the tech posts' do
    get '/work/feed'
    feed = Nokogiri::XML(response.body)
    expect(feed.css('item title').map(&:text)).to eq ['Code-Fi', 'HTML buttons']
    expect(feed.at_css('item link').text).to end_with path_for(newer)
  end

  describe 'the rest of the site' do
    it 'links each tech post to /work from the blog' do
      get '/blog', params: { category: 'Tech' }
      expect(response.body).to include path_for(newer)
    end

    it 'points readers of other posts to the tech blog' do
      get "/blog/#{advice.year}/#{advice.month}/lemonade"
      expect(page.css('.rd-endbox a').map { it['href'] }).to include '/work'
    end

    it 'gives a tech post’s Substack copy its /work address' do
      expect(older.url).to end_with path_for(older)
    end
  end
end
