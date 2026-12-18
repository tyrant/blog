# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BlizzardScheduledNoteCheckJob do
  include ActiveSupport::Testing::TimeHelpers

  let(:url) { 'https://substack.com/note/c-777' }
  let(:trigger_at) { Time.zone.parse('2027-01-18 12:00') }
  let!(:quotation) do
    SubstackQuotation.create!(quotation: 'a gem', comment_url: 'https://x/comment/1',
                              notes: [{ 'url' => url, 'timestamp' => trigger_at.utc.iso8601, 'likes' => 0 }])
  end
  let!(:note) do
    BlizzardScheduledNote.create!(kind: 'quotation', quotation_id: quotation.id, substack_id: 777, url: url, trigger_at: trigger_at)
  end
  let(:drafts) { [] }

  before do
    SubstackSyncConfig.instance.update!(session_cookie: 'sess')
    stub_request(:get, %r{https://substack.com/api/v1/feed/drafts})
      .to_return(status: 200, body: { 'drafts' => drafts, 'hasMore' => false }.to_json)
  end

  def check(at:)
    travel_to(at) { described_class.perform_now(note.id) }
  end

  context 'when the Note is live' do
    before do
      stub_request(:get, 'https://substack.com/api/v1/reader/comment/777').to_return(status: 200, body: { 'comment' => { 'id' => 777 } }.to_json)
      check(at: trigger_at + 10.minutes)
    end

    it { expect(note.reload.status).to eq 'live' }
    it { expect(quotation.reload.notes.size).to eq 1 }
  end

  context 'when it isn’t out yet' do
    before { stub_request(:get, 'https://substack.com/api/v1/reader/comment/777').to_return(status: 404, body: '{}') }

    context 'and is still a draft, moved to 13:00 in Substack’s composer' do
      let(:drafts) { [{ 'id' => 777, 'trigger_at' => '2027-01-18T00:00:00.000Z' }] }

      it 'follows the new time' do
        expect { check(at: trigger_at + 10.minutes) }.to have_enqueued_job(described_class).at(Time.zone.parse('2027-01-18 13:10'))
        expect(note.reload).to have_attributes(status: 'scheduled', trigger_at: Time.zone.parse('2027-01-18 13:00'))
      end
    end

    context 'and isn’t a draft, but Substack may still be catching up' do
      it 'looks again in ten minutes' do
        expect { check(at: trigger_at + 10.minutes) }.to have_enqueued_job(described_class)
        expect(note.reload.status).to eq 'scheduled'
      end
    end

    context 'and half an hour later still isn’t anywhere' do
      before { check(at: trigger_at + 31.minutes) }

      it('counts it as cancelled on Substack') { expect(note.reload.status).to eq 'cancelled' }
      it('takes it out of the history') { expect(quotation.reload.notes).to be_empty }
    end
  end

  context 'when it was already settled' do
    before { note.update!(status: 'cancelled') }

    it 'asks Substack nothing' do
      check(at: trigger_at + 10.minutes)
      expect(a_request(:get, %r{reader/comment})).not_to have_been_made
    end
  end
end
