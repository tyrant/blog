# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::PostTagger do
  subject(:tagger) { described_class.new(post: post, substack_post_id: 900, destination: destination, client: client) }

  let(:post) { create :post }
  let(:destination) { SubstackSyncConfig.instance }
  let(:client) { instance_double(Substack::Client, add_tag: {}, remove_tag: {}, post_tag_ids: ['u-advice'], publication_tags: remote) }
  let(:remote) { [{ 'id' => 'u-advice', 'name' => 'advice' }, { 'id' => 'u-sharks', 'name' => 'Sharks' }] }

  def tag!(name, **attrs)
    Tag.create!(name: name, **attrs).tap { |tag| BlogPostTag.without_mirror { post.tags << tag } }
  end

  before { allow(client).to receive(:create_publication_tag) { |name| { 'id' => "u-#{name}", 'name' => name } } }

  describe '#add_missing' do
    it 'adds a tag the publication has, whatever its capitals' do
      tag!('sharks')
      tagger.add_missing
      expect(client).to have_received(:add_tag).with(900, 'u-sharks').once
    end

    it 'creates a tag the publication lacks, then adds it' do
      tag!('ligers')
      tagger.add_missing
      expect(client).to have_received(:add_tag).with(900, 'u-ligers')
    end

    it 'records the new tag’s Substack id' do
      tag = tag!('ligers')
      tagger.add_missing
      expect(tag.reload.substack_tag_id).to eq 'u-ligers'
    end

    it 'leaves a tag already there alone' do
      tag!('advice')
      tagger.add_missing
      expect(client).to_not have_received(:add_tag)
    end

    it 'never removes one found only on Substack' do
      tagger.add_missing
      expect(client).to_not have_received(:remove_tag)
    end

    ['Whimsy', 'NSFW', 'Shite Advice', 'Tech'].each do |name|
      it "keeps #{name} on the site" do
        tag!(name)
        tagger.add_missing
        expect(client).to_not have_received(:create_publication_tag)
      end
    end

    it 'finds a tag renamed here by its recorded id' do
      tag!('great whites', substack_tag_id: 'u-sharks')
      tagger.add_missing
      expect(client).to have_received(:add_tag).with(900, 'u-sharks')
    end

    context 'on another publication' do
      let(:destination) { instance_double(SubstackPublication, category_label: 'Substack WORK') }

      it 'goes by name, leaving the main publication’s id alone' do
        tag = tag!('ligers', substack_tag_id: 'main-id')
        tagger.add_missing
        expect(client).to have_received(:add_tag).with(900, 'u-ligers')
        expect(tag.reload.substack_tag_id).to eq 'main-id'
      end
    end
  end

  describe '#remove' do
    it 'removes the tag' do
      tagger.remove(tag!('sharks'))
      expect(client).to have_received(:remove_tag).with(900, 'u-sharks')
    end

    it 'does nothing for a tag the publication lacks' do
      tagger.remove(tag!('ligers'))
      expect(client).to_not have_received(:remove_tag)
    end

    it 'does nothing for a site-only tag' do
      tagger.remove(tag!('Whimsy'))
      expect(client).to_not have_received(:remove_tag)
    end
  end

  describe '#add' do
    it 'does nothing for a site-only tag' do
      tagger.add(tag!('Tech'))
      expect(client).to_not have_received(:add_tag)
    end
  end
end
