# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SubstackSubscribeBack do
  subject(:person) { described_class.create!(user_id: 5, handle: 'eva') }

  describe 'validations' do
    it { is_expected.to validate_presence_of :user_id }
    it { is_expected.to validate_uniqueness_of :user_id }
    it { is_expected.to validate_inclusion_of(:status).in_array(described_class::STATUSES.keys) }
  end

  describe '#status_label' do
    it { expect(person.status_label).to eq 'Waiting' }
  end

  describe '#profile_url' do
    it { expect(person.profile_url).to eq 'https://substack.com/@eva' }
    it { expect(described_class.new.profile_url).to be_nil }
  end

  describe '#record_failure!' do
    it 'keeps them waiting for another try' do
      person.record_failure!('oops')
      expect(person).to have_attributes(status: 'pending', attempts: 1, error: 'oops')
    end

    it 'gives up after the last attempt' do
      described_class::MAX_ATTEMPTS.times { person.record_failure!('oops') }
      expect(person.status).to eq 'failed'
    end
  end

  describe '.recent' do
    let!(:newer) { described_class.create!(user_id: 6) }

    before do
      person.update!(created_at: 1.day.ago)
      described_class.create!(user_id: 7, status: 'existing')
    end

    it { expect(described_class.recent).to eq [newer, person] }
  end
end
