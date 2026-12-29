# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SubstackSubscribeBackJob do
  before { allow(Substack::SubscribeBack).to receive(:execute) }

  it 'runs the subscribe-back' do
    described_class.perform_now
    expect(Substack::SubscribeBack).to have_received(:execute)
  end
end
