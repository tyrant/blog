# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SubstackTagMirrorJob do
  subject(:mirror) { described_class.perform_now(change, post.id, tag.id) }

  let(:post) { create :post }
  let(:tag) { Tag.create!(name: 'sharks') }
  let(:tagger) { instance_double(Substack::PostTagger, add: {}, remove: {}) }
  let(:change) { 'add' }

  before do
    create :categorization, category: create(:category, label: 'Substack', site: post.site), categorized: post, data: { 'id' => 900 }
    allow(Substack::PostTagger).to receive(:new).with(post: post, substack_post_id: 900).and_return(tagger)
  end

  it 'adds the tag' do
    mirror
    expect(tagger).to have_received(:add).with(tag)
  end

  context 'with a removal' do
    let(:change) { 'remove' }

    it 'removes the tag' do
      mirror
      expect(tagger).to have_received(:remove).with(tag)
    end
  end

  context 'with anything else' do
    let(:change) { 'delete_draft' }

    it { expect { mirror }.to raise_error(ArgumentError, /delete_draft/) }
  end

  context 'when the post has no copy on its publication' do
    before { Comfy::Cms::Categorization.delete_all }

    it 'does nothing' do
      mirror
      expect(tagger).to_not have_received(:add)
    end
  end

  context 'when Substack errors' do
    before do
      allow(tagger).to receive(:add).and_raise(Substack::Client::Error, 'boom')
      allow(Rails.logger).to receive(:warn)
      mirror
    end

    it { expect(Rails.logger).to have_received(:warn).with(/boom/) }
  end
end
