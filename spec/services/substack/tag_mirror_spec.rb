# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::TagMirror do
  let(:post)   { create :post }
  let(:tag)    { Tag.create!(name: 'writing', substack_tag_id: 'tag-uuid') }
  let(:join)   { BlogPostTag.new(post: post, tag: tag) }

  def substack_categorize(id)
    category = create :category, label: 'Substack', site: post.site
    create :categorization, category: category, categorized: post, data: { 'id' => id }
  end

  describe '.assign' do
    context 'when the tag is on Substack and the post is synced' do
      before { substack_categorize(900) }

      it 'queues adding the tag to the Substack post' do
        expect { described_class.assign(join) }.to have_enqueued_job(SubstackTagMirrorJob).with('add', post.id, tag.id)
      end
    end

    context 'when the tag is not on Substack yet' do
      let(:tag) { Tag.create!(name: 'brand new') }

      before { substack_categorize(900) }

      it { expect { described_class.assign(join) }.to have_enqueued_job(SubstackTagMirrorJob).with('add', post.id, tag.id) }
    end

    context 'when the tag is site-only' do
      let(:tag) { Tag.create!(name: 'shite advice') }

      before { substack_categorize(900) }

      it { expect { described_class.assign(join) }.to_not have_enqueued_job(SubstackTagMirrorJob) }
    end

    context 'when the post is not synced to Substack' do
      it { expect { described_class.assign(join) }.to_not have_enqueued_job(SubstackTagMirrorJob) }
    end
  end

  describe '.unassign' do
    before { substack_categorize(900) }

    it 'queues removing the tag from the Substack post' do
      expect { described_class.unassign(join) }.to have_enqueued_job(SubstackTagMirrorJob).with('remove', post.id, tag.id)
    end
  end
end
