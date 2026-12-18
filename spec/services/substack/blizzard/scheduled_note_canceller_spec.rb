# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::Blizzard::ScheduledNoteCanceller do

  let(:url) { 'https://substack.com/note/c-777' }
  let!(:quotation) do
    SubstackQuotation.create!(quotation: 'a gem', comment_url: 'https://x/comment/1',
                              notes: [{ 'url' => url, 'timestamp' => '2027-01-17T23:00:00Z', 'likes' => 0 }])
  end
  let!(:note) do
    BlizzardScheduledNote.create!(kind: 'quotation', quotation_id: quotation.id, substack_id: 777, url: url,
                                  trigger_at: Time.zone.parse('2027-01-18 12:00'))
  end
  let!(:delete) { stub_request(:delete, 'https://substack.com/api/v1/comment/777').to_return(status: 200, body: '') }

  before { SubstackSyncConfig.instance.update!(session_cookie: 'sess') }

  context 'when cancelled from Blizzard' do
    before { described_class.execute(scheduled_note: note) }

    it('deletes it on Substack') { expect(delete).to have_been_requested }
    it('takes it out of the history') { expect(quotation.reload.notes).to be_empty }
    it { expect(note.reload.status).to eq 'cancelled' }
  end

  context 'when it was already deleted on Substack' do
    before { described_class.execute(scheduled_note: note, delete_on_substack: false) }

    it { expect(delete).not_to have_been_requested }
    it { expect(note.reload.status).to eq 'cancelled' }
  end

  context 'when Substack no longer has it' do
    let!(:delete) { stub_request(:delete, 'https://substack.com/api/v1/comment/777').to_return(status: 404, body: '{}') }

    it { expect { described_class.execute(scheduled_note: note) }.to change { note.reload.status }.to('cancelled') }
  end

  context 'when it has already gone out' do
    before do
      note.update!(status: 'live')
      described_class.execute(scheduled_note: note)
    end

    it { expect(delete).not_to have_been_requested }
    it { expect(quotation.reload.notes.size).to eq 1 }
  end
end
