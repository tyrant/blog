# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::Blizzard::WeightedPicker do

  # The Blizzard thank-you wording draws two distinct compliments; configured as in prod.
  before { SubstackSyncConfig.instance.update!(subtitle_variables_json: { compliment: %w[spiffy cracking], quantity: %w[bags] }.to_json) }

  let!(:site) { create :site }
  let!(:post) { create :post, site: site }
  let!(:category) { create :category, site: site, label: 'Substack' }
  let!(:categorization) { create :categorization, category: category, categorized: post, url: 'https://sub/p/a', data: data }

  def entry(uid, body_json, notes)
    { 'uid' => uid, 'text' => uid, 'body_json' => body_json, 'notes' => notes }
  end

  # e0 postable, posted long ago; e1 has no body_json (unpostable).
  let(:data) do
    { 'blizzard' => [
      entry('e0', { 'type' => 'doc' }, [{ 'url' => 'u', 'timestamp' => 90.days.ago.iso8601, 'likes' => 5 }]),
      entry('e1', {}, [])
    ] }
  end

  before { BlizzardScheduleConfig.instance.update!(cooldown_hours: 12, last_reposted_at: nil) }

  subject(:pick) { described_class.execute }

  it { expect(pick['uid']).to eq 'e0' }
  it { expect(pick['body_json']).to eq({ 'type' => 'doc' }) }
  it { expect(pick['post_url']).to eq 'https://sub/p/a' }

  it 'claims by stamping last_reposted_at' do
    pick
    expect(BlizzardScheduleConfig.instance.last_reposted_at).to be_present
  end

  describe 'always available (no due/interval gating)' do
    before { BlizzardScheduleConfig.instance.update!(last_reposted_at: 5.minutes.ago) }
    it { expect(pick).to_not be_nil }
  end

  describe 'dry_run picks without claiming' do
    subject(:pick) { described_class.execute(dry_run: true) }
    it { expect(pick['uid']).to eq 'e0' }
    it 'leaves last_reposted_at unchanged' do
      pick
      expect(BlizzardScheduleConfig.instance.last_reposted_at).to be_nil
    end
  end

  describe 'a post reposted within cooldown is excluded' do
    let(:data) { { 'blizzard' => [entry('e0', { 'type' => 'doc' }, [{ 'url' => 'u', 'timestamp' => 1.hour.ago.iso8601 }])] } }
    it { expect(pick).to be_nil }
  end

  describe 'a never-posted entry is eligible on base weight' do
    let(:data) { { 'blizzard' => [entry('e0', { 'type' => 'doc' }, [])] } }
    it { expect(pick['uid']).to eq 'e0' }
  end

  describe 'weighting favours the more-liked entry' do
    let(:data) do
      { 'blizzard' => [
        entry('e0', { 'type' => 'doc' }, [{ 'url' => 'u',  'timestamp' => 90.days.ago.iso8601, 'likes' => 5 }]),
        entry('e9', { 'type' => 'doc' }, [{ 'url' => 'u2', 'timestamp' => 90.days.ago.iso8601, 'likes' => 100 }])
      ] }
    end

    # cumulative order [e0 (weight 6), e9 (weight 101)] over a total of 107.
    it { expect(described_class.execute(random: double(rand: 3))['uid']).to eq 'e0' }
    it { expect(described_class.execute(random: double(rand: 50))['uid']).to eq 'e9' }
  end

  describe 'nothing eligible' do
    let(:data) { { 'blizzard' => [entry('e1', {}, [])] } }
    it { expect(pick).to be_nil }
  end

  describe 'quotation reposts' do
    let!(:quotation) do
      SubstackQuotation.create!(quotation: 'zing', comment_url: 'https://sub/p/z/comment/1',
                                post_url: 'https://sub/p/z', post_title: 'Z', substack_user: create(:substack_user, name: 'Eva', handle: 'eva'))
    end

    describe 'a roll under the odds picks a random quotation' do
      subject(:pick) { described_class.execute(random: double(rand: 0)) }

      it { expect(pick['text']).to eq 'zing' }
      it { expect(pick['post_url']).to eq 'https://sub/p/z' }
      it { expect(pick['categorization_id']).to be_nil }
      it { expect(pick['quotation_id']).to eq quotation.id }
      it { expect(pick['body_json']['content'].any? { |b| b['type'] == 'blockquote' }).to be true }

      it 'claims the interval' do
        pick
        expect(BlizzardScheduleConfig.instance.last_reposted_at).to be_present
      end
    end

    describe 'a roll over the odds still picks a text group' do
      subject(:pick) { described_class.execute(random: double(rand: 0.9)) }

      it { expect(pick['uid']).to eq 'e0' }
    end

    describe 'an empty pool falls back to a text group' do
      before { SubstackQuotation.delete_all }
      subject(:pick) { described_class.execute(random: double(rand: 0)) }

      it { expect(pick['uid']).to eq 'e0' }
    end

    describe 'an unshared quotation falls back to a text group' do
      before { quotation.update!(share: false) }
      subject(:pick) { described_class.execute(random: double(rand: 0)) }

      it { expect(pick['uid']).to eq 'e0' }
    end

    describe 'a quotation reposted within cooldown falls back to a text group' do
      before { quotation.update!(notes: [{ 'url' => 'u', 'timestamp' => 1.hour.ago.iso8601 }]) }
      subject(:pick) { described_class.execute(random: double(rand: 0)) }

      it { expect(pick['uid']).to eq 'e0' }
    end

    describe 'a quotation last reposted outside the cooldown window is still eligible' do
      before { quotation.update!(notes: [{ 'url' => 'u', 'timestamp' => 90.days.ago.iso8601 }]) }
      subject(:pick) { described_class.execute(random: double(rand: 0)) }

      it { expect(pick['text']).to eq 'zing' }
    end
  end

  describe 'unattached-note reposts' do
    before do
      BlizzardScheduleConfig.instance.update!(data: { 'blizzard' => [
        { 'uid' => 'u0', 'text' => 'unattached', 'body_json' => { 'type' => 'doc' },
          'notes' => [{ 'url' => 'u', 'timestamp' => 90.days.ago.iso8601, 'likes' => 3 }] }
      ] })
    end

    describe 'a roll in the unattached band picks a weighted unattached entry' do
      subject(:pick) { described_class.execute(random: double(rand: 0.25)) }

      it { expect(pick['uid']).to eq 'u0' }
      it { expect(pick['text']).to eq 'unattached' }
      it { expect(pick['categorization_id']).to be_nil }
      it { expect(pick['post_url']).to be_nil }

      it 'IS tracked — claims the interval like a text pick' do
        pick
        expect(BlizzardScheduleConfig.instance.last_reposted_at).to be_present
      end
    end

    describe 'a roll below the unattached band still picks a quotation' do
      let!(:quotation) do
        SubstackQuotation.create!(quotation: 'zing', comment_url: 'https://sub/p/z/comment/1',
                                  post_url: 'https://sub/p/z', post_title: 'Z', substack_user: create(:substack_user, name: 'Eva', handle: 'eva'))
      end
      subject(:pick) { described_class.execute(random: double(rand: 0)) }

      it { expect(pick['text']).to eq 'zing' }
    end

    describe 'a roll above the unattached band picks a text group' do
      subject(:pick) { described_class.execute(random: double(rand: 0.9)) }

      it { expect(pick['uid']).to eq 'e0' }
    end

    describe 'an unattached entry with a captured preview-card attachment' do
      before do
        BlizzardScheduleConfig.instance.update!(data: { 'blizzard' => [
          { 'uid' => 'u0', 'text' => 'unattached', 'body_json' => { 'type' => 'doc' }, 'post_url' => 'https://sub/p/carded',
            'notes' => [{ 'url' => 'u', 'timestamp' => 90.days.ago.iso8601, 'likes' => 3 }] }
        ] })
      end

      subject(:pick) { described_class.execute(random: double(rand: 0.25)) }

      it { expect(pick['post_url']).to eq 'https://sub/p/carded' }
    end

    describe 'an empty unattached pool falls back to a text group' do
      before { BlizzardScheduleConfig.instance.update!(data: {}) }
      subject(:pick) { described_class.execute(random: double(rand: 0.25)) }

      it { expect(pick['uid']).to eq 'e0' }
    end
  end

  describe 'a named kind skips the odds roll' do
    let!(:quotation) do
      SubstackQuotation.create!(quotation: 'zing', comment_url: 'https://sub/p/z/comment/1',
                                post_url: 'https://sub/p/z', post_title: 'Z', substack_user: create(:substack_user, name: 'Eva', handle: 'eva'))
    end

    before do
      BlizzardScheduleConfig.instance.update!(data: { 'blizzard' => [
        { 'uid' => 'u0', 'text' => 'unattached', 'body_json' => { 'type' => 'doc' }, 'notes' => [] }
      ] })
    end

    it { expect(described_class.execute(kind: 'quotation', random: double(rand: 0.99))['quotation_id']).to eq quotation.id }
    it { expect(described_class.execute(kind: 'unattached', random: double(rand: 0.99))['uid']).to eq 'u0' }
    it { expect(described_class.execute(kind: 'text', random: double(rand: 0))['uid']).to eq 'e0' }

    it 'has no fall-through when that pool is empty' do
      quotation.destroy!
      expect(described_class.execute(kind: 'quotation', random: double(rand: 0))).to be_nil
    end

    it { expect { described_class.execute(kind: 'bogus') }.to raise_error(ArgumentError, /Unknown repost kind/) }
  end
end
