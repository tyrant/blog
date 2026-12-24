# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SubstackPublication do
  let!(:work) { described_class.create!(key: 'work', name: 'WORK', category_label: 'Substack WORK') }
  let(:site) { create :site }
  let(:post) { create :post, site: site }

  def tag(name) = BlogPostTag.without_mirror { post.tags << Tag.find_or_create_by!(name: name) }

  describe '.for_post' do
    it 'is the tech blog for a post tagged Tech' do
      tag 'Tech'
      expect(described_class.for_post(post)).to eq work
    end

    it 'is nil for any other post' do
      tag 'Whimsy'
      expect(described_class.for_post(post)).to be_nil
    end

    it 'raises rather than letting a Tech post fall back to the main publication' do
      work.destroy!
      tag 'Tech'
      expect { described_class.for_post(post) }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe 'Comfy::Blog::Post#substack_destination' do
    it 'is the tech blog for a Tech post' do
      tag 'tech'
      expect(post.substack_destination).to eq work
    end

    it 'is the main publication otherwise' do
      expect(post.substack_destination).to eq SubstackSyncConfig.instance
    end
  end

  it 'lists every Substack categorization label, the main one first' do
    expect(described_class.category_labels).to eq ['Substack', 'Substack WORK']
  end

  it 'keeps only the host of a pasted address' do
    work.update!(publication_host: ' https://WhyWontIt.substack.com/about ')
    expect(work.publication_host).to eq 'whywontit.substack.com'
  end

  it 'links to its subscribe page once it has an address' do
    expect(work.subscribe_url).to be_nil
    work.update!(publication_host: 'w.substack.com')
    expect(work.subscribe_url).to eq 'https://w.substack.com/subscribe'
  end

  it 'shares the account’s author and goes out free with no quotations or Section' do
    SubstackSyncConfig.instance.update!(author_id: 42)
    expect(work).to have_attributes(author_id: 42, default_tags: [], 'quotations?': false, 'free_only?': true)
    expect(work.section_attrs_for(post)).to eq({})
  end

  it 'renders its own subtitle template' do
    work.update!(subtitle: 'Why {{ x }}?', subtitle_variables_json: '{"x":["not"]}')
    expect(work.subtitle_for(post)).to eq 'Why not?'
  end

  it 'needs no quotation wording in its subtitle variables, as its posts carry none' do
    work.assign_attributes(subtitle: 'Plain', subtitle_variables_json: '')
    expect(work).to be_valid
  end

  it 'still refuses a {{ variable }} in its subtitle with no values' do
    work.assign_attributes(subtitle: 'Why {{ x }}?', subtitle_variables_json: '{"y":["not"]}')
    expect(work).not_to be_valid
    expect(work.errors.full_messages).to eq ['Subtitle variables have no “x” values for the subtitle’s {{ x }}']
  end

  it 'rejects a footer that isn’t a JSON array' do
    work.footer_json_text = '{"type":"paragraph"}'
    expect(work).not_to be_valid
  end
end
