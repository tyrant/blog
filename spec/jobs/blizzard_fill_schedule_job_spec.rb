# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BlizzardFillScheduleJob do

  let(:eleven) { Time.zone.parse('2026-12-19 11:00') }
  let(:slots) { [[eleven, 'text'], [eleven + 1.minute, 'quotation'], [eleven + 2.minutes, 'quotation']] }
  let(:finder) { instance_double(Substack::Blizzard::SlotFinder, free_slots: slots) }
  let(:text_pick) { { 'categorization_id' => 1, 'uid' => 'e0' } }
  let(:quotation_pick) { { 'quotation_id' => 2 } }

  before do
    stub_const("#{described_class}::PACING", 0)
    allow(Substack::Blizzard::SlotFinder).to receive(:new).and_return(finder)
    allow(Substack::Blizzard::WeightedPicker).to receive(:execute).with(dry_run: true, kind: 'text').and_return(text_pick)
    allow(Substack::Blizzard::WeightedPicker).to receive(:execute).with(dry_run: true, kind: 'quotation').and_return(quotation_pick)
    allow(Substack::Blizzard::NoteScheduler).to receive(:execute)
  end

  it 'schedules a fresh pick into every free slot' do
    described_class.perform_now(6)
    expect(Substack::Blizzard::NoteScheduler).to have_received(:execute).with(hash_including(pick: text_pick, trigger_at: eleven))
    expect(Substack::Blizzard::NoteScheduler).to have_received(:execute).with(hash_including(pick: quotation_pick, trigger_at: eleven + 2.minutes))
  end

  it 'looks no further than 48 hours' do
    described_class.perform_now(500)
    expect(finder).to have_received(:free_slots).with(hours: 48)
  end

  it 'reports its progress' do
    described_class.perform_now(6)
    expect(JobProgress.find_by(key: 'blizzard_fill_schedule')).to have_attributes(total: 3, completed: 3, status: 'finished')
  end

  context 'when no text group is eligible' do
    let(:unattached_pick) { { 'uid' => 'u0' } }

    before do
      allow(Substack::Blizzard::WeightedPicker).to receive(:execute).with(dry_run: true, kind: 'text').and_return(nil)
      allow(Substack::Blizzard::WeightedPicker).to receive(:execute).with(dry_run: true, kind: 'unattached').and_return(unattached_pick)
      described_class.perform_now(6)
    end

    it 'gives its slot to an unattached note' do
      expect(Substack::Blizzard::NoteScheduler).to have_received(:execute).with(hash_including(pick: unattached_pick, trigger_at: eleven))
    end
  end

  context 'with an unattached slot' do
    let(:slots) { [[eleven + 1.hour + 3.minutes, 'unattached']] }
    let(:unattached_pick) { { 'uid' => 'u0' } }

    it 'schedules a fresh unattached pick into it' do
      allow(Substack::Blizzard::WeightedPicker).to receive(:execute).with(dry_run: true, kind: 'unattached').and_return(unattached_pick)
      described_class.perform_now(6)
      expect(Substack::Blizzard::NoteScheduler).to have_received(:execute).with(hash_including(pick: unattached_pick, trigger_at: eleven + 1.hour + 3.minutes))
    end

    it 'leaves it empty when no unattached note is eligible' do
      allow(Substack::Blizzard::WeightedPicker).to receive(:execute).with(dry_run: true, kind: 'unattached').and_return(nil)
      described_class.perform_now(6)
      expect(Substack::Blizzard::NoteScheduler).not_to have_received(:execute)
    end
  end

  context 'when one Note fails' do
    before do
      allow(Substack::Blizzard::NoteScheduler).to receive(:execute).with(hash_including(trigger_at: eleven)).and_raise(Substack::Client::Error, 'nope')
      described_class.perform_now(6)
    end

    it 'carries on with the rest' do
      expect(Substack::Blizzard::NoteScheduler).to have_received(:execute).with(hash_including(trigger_at: eleven + 2.minutes))
    end
  end

  context 'when three fail in a row' do
    let(:slots) { (0..4).map { |i| [eleven + i.hours, 'text'] } }

    before { allow(Substack::Blizzard::NoteScheduler).to receive(:execute).and_raise(Substack::Client::Error, 'stale cookie') }

    it 'stops, and says so' do
      expect { described_class.perform_now(6) }.to raise_error(RuntimeError, /3 failures in a row/)
      expect(Substack::Blizzard::NoteScheduler).to have_received(:execute).exactly(3).times
      expect(JobProgress.find_by(key: 'blizzard_fill_schedule').status).to eq 'failed'
    end
  end
end
