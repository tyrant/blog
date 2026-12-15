# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'PagesController', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }

  %w[/about /press /newsletter /faq].each do |path|
    describe "GET #{path}" do
      context 'as a visitor' do
        before { get path }

        it { expect(response).to have_http_status :success }
      end

      context 'as the admin' do
        before do
          admin_headers
          get path
        end

        it { expect(response).to have_http_status :success }
      end
    end
  end

  describe 'GET /about' do
    before do
      admin_headers
      get '/about'
    end

    it { expect(response.body).to include 'the windiest city in the world' }
    it { expect(response.body).to include 'mailto:omg@sexyverse.email' }
  end

  describe 'GET /faq' do
    let(:answer) { Nokogiri::HTML(response.body).css('.rd-faq .rd-box').find { it.at_css('dt').text.include?('other parts') }.at_css('dd') }

    before { get '/faq' }

    it 'marks the main layout for Turbo, apart from /work' do
      expect(Nokogiri::HTML(response.body).at_css('meta[name="site-layout"][data-turbo-track="reload"]')['content']).to eq 'redesign'
    end

    it 'says which parts are in stores, linking each to its page' do
      expect(answer.text.squish).to eq 'Parts 2, 3 and 4 are out now on Amazon Kindle.'
      expect(answer.css('a').map { [it.text, it['href']] }).to eq [
        ['2', '/the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-two-the-soviet-sluts-superb'],
        ['3', '/the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-three-the-cervical-supremacy'],
        ['4', '/the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-four-the-praetorian-prostitutes']
      ]
    end

    it 'says which parts are still to come back' do
      take_out_of_stores('praetorian')
      get '/faq'
      expect(answer.text.squish).to eq 'Parts 2 and 3 are out now on Amazon Kindle. Part 4 is moving to new stores and will be back on ' \
                                       'Amazon, Apple Books and Google Play soon. Join the newsletter to hear when.'
    end

    it 'links a part straight to its store when no other part shares its stores' do
      superb = BookPart.find('superb')
      allow(BookPart).to receive(:all).and_return(BookPart.all.reject { it.key.in?(%w[supremacy praetorian]) })
      get '/faq'
      expect(answer.text.squish).to start_with 'Part 2 is out now on Amazon Kindle.'
      expect(answer.at_css(%(a[href="#{superb.shops[:amazon]}"])).text).to eq 'Amazon Kindle'
    end
  end

  describe 'GET /press' do
    before do
      SubstackQuotation.create!(quotation: 'Witty, inventive.', platform: 'none', topics: %w[novels], author_name: 'Sarah Jane Barnett',
                                post_url: 'https://mikeyclarke.co.nz/the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-one-the-knights-of-raw-phwoar')
      admin_headers
      get '/press'
    end

    it { expect(response.body).to include '“Witty, inventive.” <span>· Sarah Jane Barnett</span>' }

    it { expect(response.body).to include 'Short bio' }
    it { expect(response.body).to include 'Download the cover (JPG)' }
  end

  describe 'GET /newsletter' do
    before do
      admin_headers
      get '/newsletter'
    end

    it { expect(response.body).to include 'href="https://mikeyclarke.substack.com/subscribe"' }
    it { expect(response.body).to include 'href="https://www.patreon.com/c/sexyverseadvice"' }
  end

  describe 'GET /contact and /privacy in the preview' do
    before { admin_headers }

    it 'shows the redesigned contact page' do
      get '/contact'
      expect(response.body).to include 'Say hi'
    end

    it 'shows the redesigned privacy page' do
      get '/privacy'
      expect(response.body).to include 'We collect personal information from you'
    end
  end
end
