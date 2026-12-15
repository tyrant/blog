# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Novel pages in the redesign preview', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let(:series) { '/the-sex-commandos-thwart-the-third-vaginal-apocalypse' }

  before do
    admin_headers
    SubstackQuotation.create!(quotation: 'A total blast to read!', platform: 'none', topics: %w[novels],
                              author_name: 'Sarah Jane Barnett', post_title: 'Part 2: The Soviet Sluts Superb',
                              post_url: "https://mikeyclarke.co.nz#{series}/part-two-the-soviet-sluts-superb/")
  end

  describe 'the series page' do
    let(:html) { Nokogiri::HTML(response.body) }

    before do
      SubstackQuotation.create!(quotation: 'Holy balls, a Sex Commando!', platform: 'none', topics: %w[novels])
      SubstackQuotation.create!(quotation: 'Terrible advice.', platform: 'none', topics: %w[advice])
      get series
    end

    it { expect(response.body).to include 'rd-parts' }

    it 'shows the reviews of the novels' do
      expect(html.css('.rd-qband .rd-quote__words').map(&:text))
        .to contain_exactly('A total blast to read!', 'Holy balls, a Sex Commando!')
    end

    it { expect(html.at_css('.rd-qband [data-carousel-target="toggle"]')).to be_present }
    it { expect(html.at_css('.rd-qband a.rd-quotes__all')['href']).to eq '/reviews?type=novels' }
  end

  describe 'a part waiting to go back into stores' do
    before do
      take_out_of_stores('praetorian')
      get "#{series}/part-four-the-praetorian-prostitutes"
    end

    it { expect(response.body).to include 'The Praetorian Prostitutes' }
    it { expect(response.body).to include 'Back in stores soon' }
    it { expect(response.body).to include 'Tell me when it’s back' }
    it { expect(response.body).to include 'Join the French Army' }
    it { expect(response.body).to include 'A total blast to read!' }
    it { expect(response.body).to_not include 'Buy ' }
  end

  describe 'a part in one shop' do
    let(:html) { Nokogiri::HTML(response.body) }

    before { get "#{series}/part-two-the-soviet-sluts-superb" }

    it { expect(response.body).to include 'Charlie instead falls in love' }
    it { expect(response.body).to include 'Out now' }
    it { expect(response.body).to_not include 'Tell me when it’s back' }
    it { expect(response.body).to_not include 'B0CNXPRP6R' }

    it 'links straight to the shop, without a menu of one' do
      link = html.at_css('.rd-buyrow a.rd-btn[href="https://www.amazon.com/dp/B0HVFNY8C8"]')
      expect(link.text.squish).to eq 'Buy on Amazon Kindle ↗'
      expect(link['target']).to eq '_blank'
      expect(html.at_css('.rd-buy')).to be_nil
    end
  end

  { 'part-three-the-cervical-supremacy' => ['B0HV4ZMH88', 'whisks your mind'],
    'part-four-the-praetorian-prostitutes' => ['B0HW7D7JNB', 'Join the French Army'] }.each do |slug, (asin, blurb)|
    describe "#{slug}, back on Amazon" do
      before { get "#{series}/#{slug}" }

      it { expect(response.body).to include blurb }
      it { expect(response.body).to include %(href="https://www.amazon.com/dp/#{asin}") }
      it { expect(response.body).to_not include 'Tell me when it’s back' }
    end
  end

  describe 'the free part' do
    before { get "#{series}/part-one-the-knights-of-raw-phwoar" }

    it { expect(response.body).to include 'Read it free' }
    it { expect(response.body).to include 'href="https://www.amazon.com/dp/B0HVBX5CS5"' }
    it { expect(response.body).to_not include 'Tell me when it’s back' }
  end

  describe "a part's quotations" do
    let(:html) { Nokogiri::HTML(response.body) }
    let(:blast) { SubstackQuotation.find_by!(quotation: 'A total blast to read!') }

    before do
      SubstackQuotation.create!(quotation: 'Holy balls, a Sex Commando!', platform: 'none', topics: %w[novels])
      SubstackQuotation.create!(quotation: 'Kept off the site.', platform: 'none', topics: %w[novels], share: false)
      SubstackQuotation.create!(quotation: 'Terrible advice.', platform: 'none', topics: %w[advice])
      get "#{series}/part-four-the-praetorian-prostitutes"
    end

    it 'shows the shared reviews of the novels, whichever part they are about' do
      expect(html.css('.rd-qband .rd-quote__words').map(&:text))
        .to contain_exactly('A total blast to read!', 'Holy balls, a Sex Commando!')
    end

    it { expect(html.at_css(%(.rd-qband a.rd-quote__num[href="/reviews/#{blast.id}"]))).to be_present }
    it { expect(html.at_css('.rd-qband [data-carousel-target="toggle"]')).to be_present }
    it { expect(html.at_css('.rd-qband a.rd-quotes__all[href="/reviews?type=novels"]').text.squish).to eq 'All book reviews ›' }

    it 'sits between the story and the whole series' do
      headings = html.css('#story-heading, .rd-qband, #series-heading').map { it['id'] || it['class'] }
      expect(headings).to eq %w[story-heading rd-qband series-heading]
    end

    it { expect(html.at_css('.rd-product blockquote')).to be_nil }
  end

  describe 'a part back in stores' do
    before do
      part = BookPart.find('superb')
      allow(part).to receive(:shops).and_return(amazon: 'https://www.amazon.com/dp/NEW', apple: 'https://books.apple.com/x')
      get "#{series}/part-two-the-soviet-sluts-superb"
    end

    it { expect(response.body).to include 'Buy the ebook' }
    it { expect(response.body).to include 'href="https://www.amazon.com/dp/NEW"' }
    it { expect(response.body).to include 'Out now' }
  end
end
