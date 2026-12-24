# frozen_string_literal: true

require 'rails_helper'

# The catch-all route: every path nothing else claims comes here, and is
# served as a CMS page when one is published at that path.
RSpec.describe 'Comfy::Cms::ContentController', type: :request do
  let!(:site) { create :site, hostname: 'test.host' }
  let!(:layout) { create :layout, site: site, app_layout: nil }

  # A site's first page is its root, "/"; every later one is a child of it,
  # its path built from its slug.
  let!(:root) { cms_page('index', content: '<p>Home</p>') }

  def cms_page(slug, content: '<p>Page body</p>', **attrs)
    create :page, site: site, layout: layout, slug: slug,
                  fragments_attributes: [{ identifier: 'content', tag: 'wysiwyg', content: content }], **attrs
  end

  before do
    reset_cms_config
    host! site.hostname
  end

  describe 'a published page' do
    before do
      cms_page('colophon', content: '<p>Set in Garamond</p>')
      get '/colophon'
    end

    it { expect(response).to have_http_status :success }
    it { expect(response.media_type).to eq 'text/html' }
    it { expect(response.body).to include '<p>Set in Garamond</p>' }
  end

  describe 'a page inside its app layout' do
    before do
      layout.update!(app_layout: 'application')
      cms_page('colophon', content: '<p>Set in Garamond</p>')
      get '/colophon'
    end

    it { expect(response).to have_http_status :success }
    it { expect(response.body).to include('<p>Set in Garamond</p>').and include('<html') }
  end

  describe 'an XHR request for a page in an app layout' do
    before do
      layout.update!(app_layout: 'application')
      cms_page('colophon', content: '<p>Set in Garamond</p>')
      get '/colophon', xhr: true
    end

    it 'leaves the app layout off' do
      expect(response.body).to include('<p>Set in Garamond</p>')
      expect(response.body).to_not include '<html'
    end
  end

  describe 'a page with a mime_type fragment' do
    before do
      create :page, site: site, layout: create(:layout, site: site, identifier: 'plain', app_layout: nil,
                                                       content: '{{ cms:text content }}{{ cms:text mime_type }}'),
                    slug: 'humans',
                    fragments_attributes: [{ identifier: 'content', tag: 'text', content: 'Hello' },
                                           { identifier: 'mime_type', tag: 'text', content: 'text/plain' }]
      get '/humans'
    end

    it { expect(response.media_type).to eq 'text/plain' }
  end

  describe 'a page that redirects to another' do
    before do
      target = cms_page('new-home')
      cms_page('old-home', target_page: target)
      get '/old-home'
    end

    it { expect(response).to redirect_to '/new-home' }
  end

  describe 'a page as JSON' do
    before do
      cms_page('colophon', content: '<p>Set in Garamond</p>')
      get '/colophon.json'
    end

    it { expect(response.media_type).to eq 'application/json' }
    it { expect(response.parsed_body['content']).to include '<p>Set in Garamond</p>' }
    it { expect(response.parsed_body).to_not have_key 'content_cache' }
  end

  describe 'an unpublished page' do
    before do
      cms_page('draft', is_published: false)
      get '/draft'
    end

    it { expect(response).to have_http_status :not_found }
  end

  describe 'a path with no page' do
    context 'without a /404 page' do
      before { get '/nothing-here' }

      it { expect(response).to have_http_status :not_found }
    end

    context 'with a /404 page' do
      before do
        cms_page('404', content: '<p>Lost?</p>')
        get '/nothing-here'
      end

      it { expect(response).to have_http_status :not_found }
      it { expect(response.body).to include '<p>Lost?</p>' }
    end
  end

  describe 'with seeds enabled' do
    before do
      ComfortableMexicanSofa.config.enable_seeds = true
      allow(ComfortableMexicanSofa::Seeds::Importer).to receive(:new).and_return(double(import!: nil))
      cms_page('colophon')
      get '/colophon'
    end

    after { ComfortableMexicanSofa.config.enable_seeds = false }

    it 'imports them for the site first' do
      expect(ComfortableMexicanSofa::Seeds::Importer).to have_received(:new).with(site.identifier)
    end
  end
end
