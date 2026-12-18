# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::Blizzard::NoteScheduler do
  include ActiveSupport::Testing::TimeHelpers

  let!(:site) { create :site }
  let!(:post) { create :post, site: site }
  let!(:category) { create :category, site: site, label: 'Substack' }
  let(:post_url) { 'https://mikeyclarke.substack.com/p/on-217' }
  let!(:categorization) do
    create :categorization, category: category, categorized: post, url: post_url,
                            data: { 'blizzard' => [{ 'uid' => 'e0', 'text' => 'g0', 'body_json' => body, 'notes' => [] }] }
  end
  let(:body) { { 'type' => 'doc', 'content' => [{ 'type' => 'paragraph', 'content' => [{ 'type' => 'text', 'text' => 'hello' }] }] } }
  let(:pick) do
    { 'categorization_id' => categorization.id, 'uid' => 'e0', 'body_json' => body, 'post_url' => post_url,
      'template_url' => 'https://substack.com/@mikeyclarke/note/c-111' }
  end
  let(:trigger_at) { Time.zone.parse('2027-01-18 12:00') }

  let!(:attachment) do
    stub_request(:post, 'https://substack.com/api/v1/comment/attachment')
      .with(body: hash_including('url' => post_url))
      .to_return(status: 200, body: { 'id' => 'att-1' }.to_json)
  end
  let!(:draft) do
    stub_request(:post, 'https://substack.com/api/v1/comment/draft')
      .with(body: hash_including('bodyJson' => body, 'trigger_at' => '2027-01-17T23:00:00.000Z', 'attachmentIds' => ['att-1'], 'surface' => 'profile'))
      .to_return(status: 200, body: { 'id' => 777, 'status' => 'draft' }.to_json)
  end

  before { SubstackSyncConfig.instance.update!(session_cookie: 'sess') }

  around { |example| travel_to(Time.zone.parse('2026-12-19 10:00')) { example.run } }

  subject(:scheduled) { described_class.execute(pick: pick, trigger_at: trigger_at) }

  it 'schedules the Note on Substack with its post card, in UTC' do
    scheduled
    expect(draft).to have_been_requested
  end

  it 'records it with the URL it will have' do
    expect(scheduled).to have_attributes(kind: 'text', substack_id: 777, trigger_at: trigger_at, status: 'scheduled',
                                         url: 'https://substack.com/@mikeyclarke/note/c-777', text: 'hello')
  end

  it 'adds it to the history at its time, so the cooldown counts it' do
    scheduled
    expect(categorization.reload.data['blizzard'][0]['notes']).to eq [
      { 'url' => 'https://substack.com/@mikeyclarke/note/c-777', 'timestamp' => '2027-01-17T23:00:00Z', 'likes' => 0 }
    ]
  end

  it 'checks on it ten minutes after its time' do
    expect { scheduled }.to have_enqueued_job(BlizzardScheduledNoteCheckJob).at(trigger_at + 10.minutes)
  end

  context 'with a quotation' do
    let!(:quotation) { SubstackQuotation.create!(quotation: 'a gem', comment_url: 'https://x/comment/1') }
    let(:pick) { { 'quotation_id' => quotation.id, 'body_json' => body, 'post_url' => 'https://x.substack.com/p/q' } }
    let!(:attachment) do
      stub_request(:post, 'https://substack.com/api/v1/comment/attachment').to_return(status: 200, body: { 'id' => 'att-1' }.to_json)
    end

    it 'adds it to the quotation’s own history' do
      scheduled
      expect(quotation.reload.notes.map { it['url'] }).to eq ['https://substack.com/note/c-777']
    end

    it { expect(scheduled.kind).to eq 'quotation' }

    it 'cards the Reviews page' do
      scheduled
      expect(a_request(:post, 'https://substack.com/api/v1/comment/attachment')
        .with(body: hash_including('url' => Substack::Blizzard::QuotationNote::REVIEWS_URL))).to have_been_made.once
    end
  end

  context 'with a time less than a minute away' do
    let(:trigger_at) { 30.seconds.from_now }

    it { expect { scheduled }.to raise_error(ArgumentError, /at least a minute/) }

    it 'asks Substack for nothing' do
      scheduled rescue nil
      expect(draft).not_to have_been_requested
    end
  end

  context 'when recording fails after Substack scheduled it' do
    let!(:delete) { stub_request(:delete, 'https://substack.com/api/v1/comment/777').to_return(status: 200, body: '') }

    before { allow(BlizzardScheduledNote).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, 'db down') }

    it 'takes the draft back, so nothing goes out untracked' do
      expect { scheduled }.to raise_error(ActiveRecord::StatementInvalid)
      expect(delete).to have_been_requested
    end
  end
end
