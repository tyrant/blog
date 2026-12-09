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
    before { get series }

    it { expect(response.body).to include 'rd-parts' }
    it { expect(response.body).to include 'What people say' }
    it { expect(response.body).to include 'A total blast to read!' }
  end

  describe 'a part waiting to go back into stores' do
    before { get "#{series}/part-two-the-soviet-sluts-superb" }

    it { expect(response.body).to include 'The Soviet Sluts Superb' }
    it { expect(response.body).to include 'Back in stores soon' }
    it { expect(response.body).to include 'Tell me when it’s back' }
    it { expect(response.body).to include 'Charlie instead falls in love' }
    it { expect(response.body).to include 'A total blast to read!' }
    it { expect(response.body).to include 'All reviews of the novels' }
    it { expect(response.body).to_not include 'B0CNXPRP6R' }
  end

  describe 'the free part' do
    before { get "#{series}/part-one-the-knights-of-raw-phwoar" }

    it { expect(response.body).to include 'Read it free' }
    it { expect(response.body).to_not include 'Tell me when it’s back' }
  end

  describe "a part's review" do
    let(:html) { Nokogiri::HTML(response.body) }
    let(:blast) { SubstackQuotation.find_by!(quotation: 'A total blast to read!') }
    let!(:later) do
      SubstackQuotation.create!(quotation: 'Holy balls, a Sex Commando!', platform: 'none', topics: %w[novels])
    end

    before do
      SubstackQuotation.create!(quotation: 'Terrible advice.', platform: 'none', topics: %w[advice])
      get "#{series}/part-four-the-praetorian-prostitutes"
    end

    it 'shows one review of the novels, whichever part it is about' do
      expect(html.css('turbo-frame#novel-review blockquote').size).to eq 1
      expect(html.at_css('turbo-frame#novel-review blockquote').text).to match(/A total blast|Holy balls/)
    end

    it { expect(response.body).to_not include 'Terrible advice.' }
    it { expect(html.at_css('turbo-frame#novel-review')['target']).to eq '_top' }
    it { expect(html.at_css('turbo-frame#novel-review .rd-review-steps a:not([rel])').text).to eq 'All reviews of the novels' }
    it { expect(html.css('turbo-frame#novel-review .rd-review-steps a[rel]').map { it['data-turbo-frame'] }).to eq ['novel-review'] }

    it 'steps to the review either side of it' do
      steps = html.css('turbo-frame#novel-review .rd-review-steps a[rel]').to_h { [it['rel'], it['href']] }
      expect(steps).to eq('next' => "/reviews/#{later.id}").or eq('prev' => "/reviews/#{blast.id}")
    end
  end

  describe 'the next review, asked for by the panel' do
    let(:html) { Nokogiri::HTML(response.body) }
    let(:blast) { SubstackQuotation.find_by!(quotation: 'A total blast to read!') }
    let!(:later) do
      SubstackQuotation.create!(quotation: 'Holy balls, a Sex Commando!', platform: 'none', topics: %w[novels])
    end

    before { get "/reviews/#{later.id}", headers: { 'Turbo-Frame' => 'novel-review' } }

    it { expect(html.at_css('turbo-frame#novel-review blockquote').text).to eq '“Holy balls, a Sex Commando!”' }
    it { expect(html.at_css('turbo-frame#novel-review .rd-review-steps a[rel="prev"]')['href']).to eq "/reviews/#{blast.id}" }
    it { expect(html.at_css('h1')).to be_nil }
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
