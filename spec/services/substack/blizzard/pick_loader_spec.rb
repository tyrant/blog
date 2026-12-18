# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::Blizzard::PickLoader do

  let!(:site) { create :site }
  let!(:post) { create :post, site: site }
  let!(:category) { create :category, site: site, label: 'Substack' }
  let(:note_url) { 'https://substack.com/@mikeyclarke/note/c-5' }
  let(:entry) { { 'uid' => 'e0', 'text' => 'g0', 'body_json' => { 'type' => 'doc' }, 'notes' => [{ 'url' => note_url }] } }
  let!(:categorization) do
    create :categorization, category: category, categorized: post, url: 'https://mikeyclarke.substack.com/p/x', data: { 'blizzard' => [entry] }
  end

  describe '.find' do
    it 'rebuilds a text group pick' do
      expect(described_class.find(categorization_id: categorization.id, uid: 'e0')).to include(
        'categorization_id' => categorization.id, 'uid' => 'e0', 'body_json' => { 'type' => 'doc' },
        'post_url' => 'https://mikeyclarke.substack.com/p/x', 'template_url' => note_url
      )
    end

    it 'rebuilds an unattached note pick' do
      BlizzardScheduleConfig.instance.update!(data: { 'blizzard' => [entry.merge('uid' => 'u0', 'post_url' => 'https://a.substack.com/p/y')] })
      expect(described_class.find(uid: 'u0')).to include('categorization_id' => nil, 'uid' => 'u0', 'post_url' => 'https://a.substack.com/p/y')
    end

    it 'rebuilds a quotation pick' do
      quotation = SubstackQuotation.create!(quotation: 'a gem', comment_url: 'https://x/comment/1', notes: [{ 'url' => note_url }])
      allow(Substack::Blizzard::QuotationNote).to receive(:build).with(quotation).and_return('type' => 'doc', 'content' => [])
      expect(described_class.find(quotation_id: quotation.id)).to include('quotation_id' => quotation.id, 'template_url' => note_url)
    end

    it { expect(described_class.find(categorization_id: categorization.id, uid: 'gone')).to be_nil }
    it { expect(described_class.find(quotation_id: 0)).to be_nil }
    it { expect(described_class.find).to be_nil }
  end
end
