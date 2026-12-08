# frozen_string_literal: true

require 'rails_helper'

RSpec.describe QuotationAuthorPhotosJob, type: :job do
  let(:client) { instance_double(Substack::Client) }
  let!(:kathy) { create :substack_user, handle: 'kathy', name: 'Kathy' }
  let!(:gone) { create :substack_user, handle: 'gone', name: 'Gone' }
  let!(:flaky) { create :substack_user, handle: 'flaky', name: 'Flaky' }
  let!(:not_quoted) { create :substack_user, handle: 'lurker', name: 'Lurker' }

  before do
    [kathy, gone, flaky].each_with_index do |user, i|
      SubstackQuotation.create!(quotation: "q#{i}", comment_url: "https://x/comment/#{i}", substack_user: user)
    end
    allow(Substack::Client).to receive(:new).and_return(client)
    allow(client).to receive(:public_profile_by_handle).with('kathy').and_return('photo_url' => 'https://s3/kathy.jpg')
    allow(client).to receive(:public_profile_by_handle).with('gone').and_raise(Substack::Client::NotFound, 'gone')
    allow(client).to receive(:public_profile_by_handle).with('flaky').and_raise(Substack::Client::Error, 'HTTP 500')
    allow_any_instance_of(described_class).to receive(:pause)
    described_class.perform_now
  end

  it { expect(kathy.reload.photo_url).to eq 'https://s3/kathy.jpg' }
  it { expect(gone.reload.photo_url).to eq '' }
  it { expect(flaky.reload.photo_url).to be_nil }
  it { expect(client).not_to have_received(:public_profile_by_handle).with('lurker') }
end
