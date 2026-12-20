# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SubstackTagMirrorJob do
  subject(:mirror) { described_class.perform_now(change, 900, 'tag-uuid') }

  let(:client) { instance_double(Substack::Client, add_tag: {}, remove_tag: {}) }
  let(:change) { 'add_tag' }

  before { allow(Substack::Client).to receive(:new).and_return(client) }

  it 'adds the tag' do
    mirror
    expect(client).to have_received(:add_tag).with(900, 'tag-uuid')
  end

  context 'with a removal' do
    let(:change) { 'remove_tag' }

    it 'removes the tag' do
      mirror
      expect(client).to have_received(:remove_tag).with(900, 'tag-uuid')
    end
  end

  context 'with anything else' do
    let(:change) { 'delete_draft' }

    it { expect { mirror }.to raise_error(ArgumentError, /delete_draft/) }
  end

  context 'when Substack errors' do
    before do
      allow(client).to receive(:add_tag).and_raise(Substack::Client::Error, 'boom')
      allow(Rails.logger).to receive(:warn)
      mirror
    end

    it { expect(Rails.logger).to have_received(:warn).with(/boom/) }
  end
end
