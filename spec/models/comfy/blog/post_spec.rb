# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Comfy::Blog::Post, type: :model do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }

  let(:scratchpad) { '' }
  let!(:post) { create :post, site: site, layout: layout, scratchpad: scratchpad }

  before do
    reset_cms_config
    reset_blog_config
  end

  describe 'associations' do
    it { is_expected.to belong_to(:site).class_name('Comfy::Cms::Site') }
  end

  describe 'validations' do
    it { is_expected.to validate_presence_of(:title) }
    it { is_expected.to validate_presence_of(:slug) }

    context 'year and month presence' do
      let(:new_post) { Comfy::Blog::Post.new(title: 'Test', slug: 'test', site: site) }

      before { new_post.valid? }

      it { expect(new_post.year).to be_present }
      it { expect(new_post.month).to be_present }
    end

    describe 'substack_audience' do
      it { expect(post).to allow_value('everyone', 'only_paid', 'founding').for(:substack_audience) }
      it { expect(post).to_not allow_value('vip').for(:substack_audience) }
      it { expect(create(:post, site: site, layout: layout).substack_audience).to eq 'everyone' }
    end
  end

  describe 'slug uniqueness validation' do
    context 'when same year and month' do
      let!(:existing) { create :post, site: site, layout: layout, slug: 'unique-slug-test', published_at: Time.current }
      let(:duplicate) do
        Comfy::Blog::Post.new(
          site: site, layout: layout, title: 'Duplicate',
          slug: existing.slug, year: existing.year, month: existing.month
        )
      end

      it { expect(duplicate).to_not be_valid }
      it { expect(duplicate.tap(&:valid?).errors[:slug]).to be_present }
    end

    context 'when different year' do
      let!(:old_post) { create :post, site: site, layout: layout, published_at: 1.year.ago }
      let(:new_post) { build :post, site: site, layout: layout, slug: old_post.slug, published_at: Time.current }

      it { expect(new_post).to be_valid }
    end
  end

  describe 'automatic slug assignment' do
    let(:new_post) { Comfy::Blog::Post.new(title: 'Test Post Title', site: site, layout: layout) }

    before { new_post.valid? }

    it { expect(new_post.slug).to eq 'test-post-title' }
  end

  describe 'automatic date assignment' do
    let(:new_post) { create :post, site: site, layout: layout, published_at: nil }

    it { expect(new_post.published_at).to be_present }
    it { expect(new_post.year).to eq new_post.published_at.year }
    it { expect(new_post.month).to eq new_post.published_at.month }
  end

  describe 'scopes' do
    describe '.published' do
      let!(:published_post) { create :post, site: site, layout: layout, is_published: true }
      let!(:unpublished_post) { create :post, site: site, layout: layout, is_published: false }

      it { expect(Comfy::Blog::Post.published).to include published_post }
      it { expect(Comfy::Blog::Post.published).to_not include unpublished_post }
    end

    describe '.for_year' do
      let!(:post_2023) { create :post, site: site, layout: layout, published_at: Date.new(2023, 6, 15) }
      let!(:post_2024) { create :post, site: site, layout: layout, published_at: Date.new(2024, 6, 15) }

      it { expect(Comfy::Blog::Post.for_year(2023)).to include post_2023 }
      it { expect(Comfy::Blog::Post.for_year(2023)).to_not include post_2024 }
    end

    describe '.for_month' do
      let!(:jan_post) { create :post, site: site, layout: layout, published_at: Date.new(2024, 1, 15) }
      let!(:feb_post) { create :post, site: site, layout: layout, published_at: Date.new(2024, 2, 15) }

      it { expect(Comfy::Blog::Post.for_month(1)).to include jan_post }
      it { expect(Comfy::Blog::Post.for_month(1)).to_not include feb_post }
    end

    describe '.title_matching' do
      let!(:match)    { create :post, site: site, layout: layout, custom_title: 'On Molten Salt Ambrosia' }
      let!(:no_match) { create :post, site: site, layout: layout, custom_title: 'Something Else Entirely' }

      it { expect(Comfy::Blog::Post.title_matching('molten')).to include match }
      it { expect(Comfy::Blog::Post.title_matching('molten')).to_not include no_match }
      it { expect(Comfy::Blog::Post.title_matching('MOLTEN')).to include match }
      it { expect(Comfy::Blog::Post.title_matching('')).to include(match, no_match) }
      it { expect(Comfy::Blog::Post.title_matching(nil)).to include(match, no_match) }
      it 'escapes LIKE wildcards' do
        expect(Comfy::Blog::Post.title_matching('%')).to_not include match
      end
    end

    describe '.text_matching' do
      subject(:found) { ->(query) { Comfy::Blog::Post.text_matching(query).to_a } }

      let!(:lemons) { create :post, site: site, layout: layout, custom_title: 'How to sup sweet lemonade' }
      let!(:salt) { create :post, site: site, layout: layout, custom_title: 'On molten salt' }

      before do
        # Set as the CMS does, with update_column; Postgres keeps the search column current regardless.
        lemons.update_column(:content_cache, '<p>Squeeze the <em>bitchy</em> lemons &amp; advise your enemies.</p>')
        salt.update_column(:content_cache, '<p>Free salty bit.</p><div><hr class="paywall"></div><p>Secret volcano recipe.</p>')
      end

      it { expect(found.call('lemonade')).to eq [lemons] }
      it { expect(found.call('squeeze')).to eq [lemons] }
      it('matches other forms of a word') { expect(found.call('advising enemy')).to eq [lemons] }
      it('matches a phrase') { expect(found.call('"bitchy lemons"')).to eq [lemons] }
      it('leaves out an excluded word') { expect(found.call('lemons -squeeze')).to be_empty }
      it('still matches part of a title word') { expect(found.call('molt')).to eq [salt] }
      it('matches the free part') { expect(found.call('salty')).to eq [salt] }
      it('never matches the paid part') { expect(found.call('volcano')).to be_empty }
      it('ignores markup') { expect(found.call('paywall')).to be_empty }
      it { expect(Comfy::Blog::Post.text_matching('')).to include(lemons, salt) }
    end
  end

  describe '#edit_version' do
    let(:blog_post) { create :post }
    let!(:version) { blog_post.edit_version }
    let(:version_now) { Comfy::Blog::Post.find(blog_post.id).edit_version }

    it { expect(version_now).to eq version }

    it 'changes with the title' do
      blog_post.update!(title: 'Another title')
      expect(version_now).to_not eq version
    end

    it 'changes with the text' do
      blog_post.update!(fragments_attributes: [{ identifier: 'content', tag: 'wysiwyg', content: '<p>New words</p>' }])
      expect(version_now).to_not eq version
    end

    it 'stays the same when a background job records likes' do
      blog_post.update!(substack_likes: 5)
      expect(version_now).to eq version
    end
  end

  describe '#url' do
    it { expect(post.url).to include "//#{site.hostname}" }
    it { expect(post.url).to include "/blog/#{post.year}/#{post.month}/#{post.slug}" }
    it { expect(post.url(relative: true)).to start_with '/blog/' }

    context 'with custom blog path' do
      before { ComfyBlog.config.public_blog_path = 'test-blog' }

      it { expect(post.url).to include '/test-blog/' }
    end
  end

  describe '#is_published?' do
    context 'when published' do
      before { post.update(is_published: true) }

      it { expect(post.is_published?).to be true }
    end

    context 'when not published' do
      before { post.update(is_published: false) }

      it { expect(post.is_published?).to be false }
    end
  end

  describe '#categorizations_data=' do

    let!(:category) { create :category, site: site, label: 'Medium' }

    before do
      post.category_ids = [category.id]
      post.categorizations_data = { category.id.to_s => { url: 'https://medium.com/x', data: data } }
    end

    context 'valid JSON data' do
      let(:data) { '{"id":"abc123"}' }

      before { post.save! }

      it { expect(post.categorizations.first.url).to eq 'https://medium.com/x' }
      it { expect(post.categorizations.first.data).to eq({ 'id' => 'abc123' }) }
    end

    context 'blank data' do
      let(:data) { '' }

      before { post.save! }

      it { expect(post.categorizations.first.data).to eq({}) }
    end

    context 'invalid JSON data' do
      let(:data) { 'not json' }

      it { expect(post).to_not be_valid }
      it { expect { post.save! }.to raise_error(ActiveRecord::RecordInvalid) }
    end
  end

  describe '#socials_url_for' do

    let(:platform) { 'medium' }
    subject { post.socials_url_for(platform: platform) }

    context "Post has zero categories" do
      it { is_expected.to eq '' }
    end

    context "Post has categories" do
          
      let!(:category) { create :category, label: platform.capitalize }
      let!(:categorization) { create :categorization,
                                    category: category,
                                    categorized: post,
                                    url: url }
      let(:url) { nil }

      context "Post's category list doesn't include :platform" do
        let(:platform) { 'twitter' }
        it { is_expected.to eq '' }
      end

      context "Post's category list includes :platform" do

        context "categorization has no url" do
          it { is_expected.to eq '' }
        end

        context "categorization carries a url" do
          let(:url) { 'https://medium.com/@pi_neutrino' }
          it { is_expected.to eq 'https://medium.com/@pi_neutrino' }
        end
      end
    end

  end

  describe '#paywalled?' do
    subject { post.paywalled? }

    context 'without a paywall marker' do
      before { post.update_column(:content_cache, '<p>Free</p><hr><p>Still free</p>') }
      it { is_expected.to be false }
    end

    context 'with a paywall marker' do
      before { post.update_column(:content_cache, '<p>Free</p><hr class="paywall"><p>Paid</p>') }
      it { is_expected.to be true }
    end
  end

  describe '#public_content_html' do
    subject { post.public_content_html }

    context 'without a paywall marker' do
      before { post.update_column(:content_cache, '<p>Free</p><hr><p>Still free</p>') }
      it { is_expected.to eq '<p>Free</p><hr><p>Still free</p>' }
    end

    context 'with a top-level paywall marker' do
      before { post.update_column(:content_cache, '<p>Free</p><hr class="paywall"><p>Paid</p><p>More paid</p>') }
      it { is_expected.to eq '<p>Free</p>' }
    end

    context 'with the marker inside a wrapper' do
      before { post.update_column(:content_cache, '<div><p>Free</p><hr class="paywall"><p>Paid</p></div><p>More paid</p>') }
      it { is_expected.to eq '<div><p>Free</p></div>' }
    end

    context 'with no content' do
      before { post.update_column(:content_cache, '') }
      it { is_expected.to eq '' }
    end
  end

  describe '#effective_substack_audience' do
    subject { post.effective_substack_audience }

    context 'for a free post without a paywall' do
      before { post.update_column(:content_cache, '<p>Free</p>') }
      it { is_expected.to eq 'everyone' }
    end

    context 'for a free post with a paywall' do
      before { post.update_column(:content_cache, '<p>Free</p><hr class="paywall"><p>Paid</p>') }
      it { is_expected.to eq 'only_paid' }
    end

    context 'for a founding post with a paywall' do
      before do
        post.update_columns(content_cache: '<p>Free</p><hr class="paywall"><p>Paid</p>', substack_audience: 'founding')
      end
      it { is_expected.to eq 'founding' }
    end
  end

  describe '#substack_url' do
    subject { post.substack_url }

    def categorize(label, url)
      create :categorization, category: create(:category, label: label, site: site), categorized: post, url: url
    end

    it { is_expected.to be_nil }

    context 'with a published /p/ url' do
      before { categorize('Substack', 'https://mikeyclarke.substack.com/p/hi') }
      it { is_expected.to eq 'https://mikeyclarke.substack.com/p/hi' }
    end

    context 'with an unpublished draft editor url' do
      before { categorize('Substack', 'https://mikeyclarke.substack.com/publish/post/123') }
      it { is_expected.to be_nil }
    end
  end

  describe '.mirrored_on_substack_at' do
    let(:url) { 'https://mikeyclarke.substack.com/p/hi' }

    before { create :categorization, category: create(:category, label: 'Substack', site: site), categorized: post, url: url }

    it { expect(described_class.mirrored_on_substack_at(url)).to eq post }
    it { expect(described_class.mirrored_on_substack_at('https://mikeyclarke.substack.com/p/bye')).to be_nil }
    it { expect(described_class.mirrored_on_substack_at(nil)).to be_nil }
  end

  describe '#medium_url' do
    subject { post.medium_url }

    it { is_expected.to be_nil }

    context 'with a Medium url' do
      before { create :categorization, category: create(:category, label: 'Medium', site: site), categorized: post, url: 'https://mikey-clarke.medium.com/x' }
      it { is_expected.to eq 'https://mikey-clarke.medium.com/x' }
    end
  end

  describe '#patreon_url' do
    subject { post.patreon_url }

    it { is_expected.to be_nil }

    context 'with a Patreon url' do
      before { create :categorization, category: create(:category, label: 'Patreon', site: site), categorized: post, url: 'https://www.patreon.com/posts/x' }
      it { is_expected.to eq 'https://www.patreon.com/posts/x' }
    end
  end

  describe '#bluesky_url' do
    subject { post.bluesky_url }

    it { is_expected.to be_nil }

    context 'with a Bluesky url' do
      before { create :categorization, category: create(:category, label: 'Bluesky', site: site), categorized: post, url: 'https://bsky.app/profile/me/post/rk1' }
      it { is_expected.to eq 'https://bsky.app/profile/me/post/rk1' }
    end
  end
end
