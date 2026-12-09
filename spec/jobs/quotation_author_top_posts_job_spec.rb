# frozen_string_literal: true

require 'rails_helper'

RSpec.describe QuotationAuthorTopPostsJob, type: :job do
  let(:client) { instance_double(Substack::Client) }
  let(:top) { [{ 'url' => 'https://kathy.substack.com/p/one', 'title' => 'One' }] }
  let!(:kathy) { create :substack_user, handle: 'kathy', name: 'Kathy' }
  let!(:gone) { create :substack_user, handle: 'gone', name: 'Gone' }
  let!(:flaky) { create :substack_user, handle: 'flaky', name: 'Flaky' }
  let!(:fresh) { create :substack_user, handle: 'fresh', name: 'Fresh', top_posts_checked_at: 2.days.ago }
  let!(:offsite) { create :substack_user, handle: 'offsite', name: 'Offsite' }

  before do
    [kathy, gone, flaky, fresh].each_with_index do |user, i|
      SubstackQuotation.create!(quotation: "q#{i}", comment_url: "https://x/comment/#{i}", substack_user: user)
    end
    SubstackQuotation.create!(quotation: 'on Medium', platform: 'medium', comment_url: 'https://medium.com/r/1',
                              substack_user: offsite)
    allow(Substack::Client).to receive(:new).and_return(client)
    allow(Substack::AuthorTopPosts).to receive(:fetch).with(kathy, client: client).and_return(top)
    allow(Substack::AuthorTopPosts).to receive(:fetch).with(gone, client: client).and_raise(Substack::Client::NotFound, 'gone')
    allow(Substack::AuthorTopPosts).to receive(:fetch).with(flaky, client: client).and_raise(Substack::Client::Error, 'HTTP 500')
    allow_any_instance_of(described_class).to receive(:pause)
  end

  context 'when run' do
    before { described_class.perform_now }

    it { expect(kathy.reload.top_posts).to eq top }
    it { expect(kathy.reload.top_posts_checked_at).to be_within(1.minute).of(Time.current) }
    it { expect(gone.reload.top_posts).to eq [] }
    it { expect(gone.reload.top_posts_checked_at).to be_present }
    it { expect(flaky.reload.top_posts_checked_at).to be_nil }
    it { expect(Substack::AuthorTopPosts).to_not have_received(:fetch).with(fresh, anything) }
    it { expect(Substack::AuthorTopPosts).to_not have_received(:fetch).with(offsite, anything) }
  end

  context 'a week after an author was checked' do
    before do
      fresh.update_columns(top_posts_checked_at: 8.days.ago)
      allow(Substack::AuthorTopPosts).to receive(:fetch).with(fresh, client: client).and_return(top)
      described_class.perform_now
    end

    it { expect(fresh.reload.top_posts).to eq top }
  end

  context 'when the session cookie has died' do
    before do
      allow(Substack::AuthorTopPosts).to receive(:fetch).with(kathy, client: client).and_raise(Substack::Client::AuthError, 'dead')
    end

    it { expect { described_class.perform_now }.to raise_error Substack::Client::AuthError }
  end
end
