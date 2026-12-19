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
    it('puts an unattached note three minutes past the next third hour') { expect(finder.next_free('unattached')).to eq Time.zone.parse('2026-12-19 12:03') }
    it('treats an unknown kind as a text group') { expect(finder.next_free(nil)).to eq Time.zone.parse('2026-12-19 11:00') }

    context 'when the next unattached slot is taken' do
      let(:drafts) { ['2026-12-19 12:03'] }

      it('moves three hours on') { expect(finder.next_free('unattached')).to eq Time.zone.parse('2026-12-19 15:03') }
    end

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

    def listed(hours)
      finder.free_slots(hours: hours).map { |time, kind| [time.strftime('%H:%M'), kind] }
    end

    it 'lists the free slots up to that many hours from now, with an unattached note every third hour' do
      expect(listed(2)).to eq [
        %w[11:00 text], %w[11:01 quotation], %w[11:02 quotation], %w[12:00 text], %w[12:02 quotation], %w[12:03 unattached]
      ]
    end

    it 'puts unattached notes at midnight, 3 am, 6 am … Auckland time' do
      expect(listed(24).select { |_time, kind| kind == 'unattached' }.map(&:first))
        .to eq %w[12:03 15:03 18:03 21:03 00:03 03:03 06:03 09:03]
    end
  end

  def create_scheduled_note(trigger_at:)
    BlizzardScheduledNote.create!(kind: 'text', substack_id: rand(1_000_000), url: 'https://substack.com/note/c-1', trigger_at: trigger_at)
  end
end
