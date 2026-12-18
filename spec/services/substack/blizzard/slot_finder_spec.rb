# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::Blizzard::SlotFinder do

  let(:now) { Time.zone.parse('2026-12-19 10:30') }
  let(:client) { instance_double(Substack::Client) }
  let(:drafts) { [] }
  let(:finder) { described_class.new(now: now, client: client) }

  before do
    allow(client).to receive(:note_drafts).and_return(
      'drafts' => drafts.map { |time| { 'id' => rand(1_000_000), 'trigger_at' => time && Time.zone.parse(time).utc.iso8601(3) } },
      'hasMore' => false
    )
  end

  describe '#next_free' do
    it('puts a text group on the hour') { expect(finder.next_free('text')).to eq Time.zone.parse('2026-12-19 11:00') }
    it('puts a quotation a minute past') { expect(finder.next_free('quotation')).to eq Time.zone.parse('2026-12-19 11:01') }
    it('puts an unattached note where text groups go') { expect(finder.next_free('unattached')).to eq Time.zone.parse('2026-12-19 11:00') }

    context 'when Substack already has Notes at 11:00 and 11:01, one scheduled by hand' do
      let(:drafts) { ['2026-12-19 11:00', '2026-12-19 11:01:30', nil] }

      it { expect(finder.next_free('text')).to eq Time.zone.parse('2026-12-19 12:00') }
      it { expect(finder.next_free('quotation')).to eq Time.zone.parse('2026-12-19 11:02') }
    end

    context 'when Blizzard has scheduled one Substack doesn’t list' do
      before { create_scheduled_note(trigger_at: Time.zone.parse('2026-12-19 11:00')) }

      it { expect(finder.next_free('text')).to eq Time.zone.parse('2026-12-19 12:00') }
    end

    context 'when the slot is less than five minutes away' do
      let(:now) { Time.zone.parse('2026-12-19 10:57') }

      it { expect(finder.next_free('text')).to eq Time.zone.parse('2026-12-19 12:00') }
    end

    context 'when Substack is unreachable' do
      before { allow(client).to receive(:note_drafts).and_raise(Errno::ECONNREFUSED) }

      it('still answers, from Blizzard’s own records') { expect(finder.next_free('text')).to eq Time.zone.parse('2026-12-19 11:00') }
    end
  end

  describe '#free_slots' do
    let(:drafts) { ['2026-12-19 12:01'] }

    it 'lists the free slots up to that many hours from now' do
      expect(finder.free_slots(hours: 2).map { |time, kind| [time.strftime('%H:%M'), kind] }).to eq [
        %w[11:00 text], %w[11:01 quotation], %w[11:02 quotation], %w[12:00 text], %w[12:02 quotation]
      ]
    end
  end

  def create_scheduled_note(trigger_at:)
    BlizzardScheduledNote.create!(kind: 'text', substack_id: rand(1_000_000), url: 'https://substack.com/note/c-1', trigger_at: trigger_at)
  end
end
