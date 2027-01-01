# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::SubscribeBack do
  subject(:run) { service.execute }

  let(:service) { described_class.new(client: client, config: config) }
  let(:client) { instance_double(Substack::Client, subscribe: {}) }
  let(:config) { SubstackSyncConfig.instance }
  let(:last_scan) { 1.hour.ago }
  let(:items) { [item('free_subscription', [11])] }
  let(:publication) { { 'id' => 900, 'name' => 'Eva Writes', 'subdomain' => 'evawrites', 'author_id' => 11 } }
  let(:subscribed) { { 'is_subscribed' => false, 'is_free_subscribed' => true } }
  let(:not_subscribed) { { 'is_subscribed' => false, 'is_free_subscribed' => false } }
  let(:eva) { SubstackSubscribeBack.find_by(user_id: 11) }

  def item(type, ids, at: 5.minutes.ago, count: ids.size)
    { 'type' => type, 'recent_sender_ids' => ids, 'sender_count' => count, 'updated_at' => at.utc.iso8601(3) }
  end

  def page(items, more: false)
    { 'activityItems' => items, 'more' => more,
      'users' => [{ 'id' => 11, 'name' => 'Eva', 'handle' => 'eva' }, { 'id' => 1, 'name' => 'Me', 'handle' => 'me' }] }
  end

  before do
    config.update!(author_id: 1, subscribe_back_enabled: true, subscribe_back_scanned_at: last_scan)
    allow(service).to receive(:sleep)
    allow(client).to receive(:activity_page).and_return(page(items))
    allow(client).to receive(:public_profile).with(11, 'eva').and_return('primaryPublication' => publication)
    allow(client).to receive(:publication_subscription).with('evawrites').and_return(not_subscribed, subscribed)
  end

  it 'subscribes back to a new subscriber' do
    run
    expect(client).to have_received(:subscribe).with(900).once
  end

  it 'records who, and the outcome' do
    run
    expect(eva).to have_attributes(name: 'Eva', handle: 'eva', status: 'subscribed', publication_name: 'Eva Writes')
  end

  it 'stamps the scan' do
    expect { run }.to(change { config.reload.subscribe_back_scanned_at })
  end

  it 'never subscribes back to the same person twice' do
    run
    allow(client).to receive(:publication_subscription).and_return(not_subscribed)
    described_class.new(client: client).execute
    expect(client).to have_received(:subscribe).once
  end

  context 'when switched off' do
    before { config.update!(subscribe_back_enabled: false) }

    it 'asks Substack nothing' do
      run
      expect(client).to_not have_received(:activity_page)
    end
  end

  context 'on the first scan after switching on' do
    let(:last_scan) { nil }

    it 'leaves existing subscribers alone' do
      run
      expect(client).to_not have_received(:subscribe)
    end

    it 'notes them, so they stay left alone' do
      run
      expect(eva.status).to eq 'existing'
    end
  end

  context 'with other notifications' do
    let(:items) { [item('follow', [11]), item('note_like', [11]), item('referred_free_subscription', [11])] }

    it { expect { run }.to_not change(SubstackSubscribeBack, :count) }
  end

  context 'with the owner among the senders' do
    let(:items) { [item('free_subscription', [1])] }

    it { expect { run }.to_not change(SubstackSubscribeBack, :count) }
  end

  context 'when Substack names fewer people than it counts' do
    let(:items) { [item('free_subscription', [11], count: 9)] }

    before { allow(Rails.logger).to receive(:warn) }

    it 'logs the gap' do
      run
      expect(Rails.logger).to have_received(:warn).with(/only 1 of 9/)
    end
  end

  context 'when the feed runs over several pages' do
    let(:first_at) { 5.minutes.ago.floor(3) }

    before do
      allow(client).to receive(:activity_page).with(nil).and_return(page([item('note_like', [2], at: first_at)], more: true))
      allow(client).to receive(:activity_page).with(first_at - 0.001).and_return(page([item('free_subscription', [11], at: 27.hours.ago)], more: true))
    end

    it 'reads on until it reaches the last scan, then stops' do
      run
      expect(client).to have_received(:activity_page).twice
    end

    it 'finds subscribers on the later page' do
      run
      expect(eva.status).to eq 'subscribed'
    end
  end

  context 'when someone joins an item stamped hours before the last scan' do
    before do
      allow(client).to receive(:activity_page).with(nil).and_return(page([item('note_like', [2], at: 3.hours.ago)], more: true))
      allow(client).to receive(:activity_page).with(kind_of(Time)).and_return(page([item('free_subscription', [11], at: 24.hours.ago)]))
    end

    it 'still finds them' do
      run
      expect(eva.status).to eq 'subscribed'
    end
  end

  context 'when the feed is empty' do
    let(:items) { [] }

    it { expect { run }.to_not change(SubstackSubscribeBack, :count) }
  end

  context 'when already subscribed to them' do
    before { allow(client).to receive(:publication_subscription).and_return(subscribed) }

    it 'does not subscribe again' do
      run
      expect(client).to_not have_received(:subscribe)
    end

    it 'says so' do
      run
      expect(eva.status).to eq 'already'
    end
  end

  context 'when they have no publication' do
    let(:publication) { nil }

    it 'says so' do
      run
      expect(eva.status).to eq 'no_publication'
    end
  end

  context 'when their main publication is someone else’s' do
    let(:publication) { { 'id' => 900, 'name' => 'Big Paper', 'subdomain' => 'evawrites', 'author_id' => 77 } }

    it 'does not subscribe to it' do
      run
      expect(client).to_not have_received(:subscribe)
    end
  end

  context 'when the feed does not include their details' do
    let(:items) { [item('free_subscription', [12])] }

    before do
      allow(client).to receive(:handle_for).with(12).and_return('bob')
      allow(client).to receive(:public_profile).with(12, 'bob').and_return({})
    end

    it 'looks their handle up' do
      run
      expect(SubstackSubscribeBack.find_by(user_id: 12).status).to eq 'no_publication'
    end

    it 'records a failure when they have no profile' do
      allow(client).to receive(:handle_for).and_return(nil)
      run
      expect(SubstackSubscribeBack.find_by(user_id: 12).error).to eq 'No Substack profile found'
    end
  end

  context 'when Substack does not confirm the subscription' do
    before { allow(client).to receive(:publication_subscription).and_raise(Substack::Client::NotFound, '404') }

    it 'leaves them waiting for another try' do
      run
      expect(eva).to have_attributes(status: 'pending', attempts: 1, error: /didn’t confirm/)
    end
  end

  context 'when Substack refuses to subscribe' do
    before { allow(client).to receive(:subscribe).and_raise(Substack::Client::AuthError, 'refused (Cloudflare)') }

    let(:items) { [item('free_subscription', [11, 12])] }

    it 'switches itself off, saying why' do
      run
      expect(config.reload).to have_attributes(subscribe_back_enabled: false, subscribe_back_error: 'refused (Cloudflare)')
    end

    it 'does not press on with the next person' do
      run
      expect(client).to have_received(:public_profile).once
    end
  end

  context 'when the session is dead' do
    before { allow(client).to receive(:public_profile).and_raise(Substack::Client::AuthError, 'expired') }

    it { expect { run }.to raise_error(Substack::Client::AuthError) }
  end
end
