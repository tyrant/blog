# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::Blizzard::NoteRemover do

  let(:url) { 'https://substack.com/@m/note/c-9' }
  let(:kept) { { 'url' => 'https://substack.com/@m/note/c-1', 'timestamp' => '2026-07-01T00:00:00Z', 'likes' => 3 } }
  let(:notes) { [kept, { 'url' => url, 'timestamp' => '2026-12-20T00:00:00Z', 'likes' => 0 }] }

  context 'with a text group' do
    let!(:site) { create :site }
    let!(:post) { create :post, site: site }
    let!(:category) { create :category, site: site, label: 'Substack' }
    let!(:categorization) do
      create :categorization, category: category, categorized: post, data: { 'blizzard' => [{ 'uid' => 'e0', 'notes' => notes }] }
    end

    before { described_class.execute(url: url, categorization_id: categorization.id, uid: 'e0') }

    it { expect(categorization.reload.data['blizzard'][0]['notes']).to eq [kept] }
  end

  context 'with an unattached note' do
    before do
      BlizzardScheduleConfig.instance.update!(data: { 'blizzard' => [{ 'uid' => 'u0', 'notes' => notes }] })
      described_class.execute(url: url, uid: 'u0')
    end

    it { expect(BlizzardScheduleConfig.instance.reload.data['blizzard'][0]['notes']).to eq [kept] }
  end

  context 'with a quotation' do
    let!(:quotation) { SubstackQuotation.create!(quotation: 'a gem', comment_url: 'https://x/comment/1', notes: notes) }

    before { described_class.execute(url: url, quotation_id: quotation.id) }

    it { expect(quotation.reload.notes).to eq [kept] }
  end

  context 'when the Note isn’t in the history' do
    let!(:quotation) { SubstackQuotation.create!(quotation: 'a gem', comment_url: 'https://x/comment/1', notes: [kept]) }

    it { expect { described_class.execute(url: url, quotation_id: quotation.id) }.not_to(change { quotation.reload.updated_at }) }
  end
end
