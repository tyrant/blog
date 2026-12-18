# frozen_string_literal: true

require 'rails_helper'

describe ComfyBlogPostMethods do
  let!(:site)   { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:sa)     { Tag.create!(name: 'Shite Advice') }
  let!(:whimsy) { Tag.create!(name: 'Whimsy') }
  let!(:nsfw)   { Tag.create!(name: 'NSFW') }

  def tag!(post, tag)
    BlogPostTag.without_mirror { post.tags << tag }
  end

  describe '#nsfw?' do
    let!(:post) { create :post, site: site, layout: layout }

    context 'posting without an NSFW tag' do
      it { expect(post.nsfw?).to eq false }
    end

    context 'posting with an NSFW tag' do
      before { tag!(post, nsfw) }

      it { expect(post.nsfw?).to eq true }
    end
  end

  describe '#prev_nek' do
    let!(:posts) do
      (0..5).map { |i| create :post, site: site, layout: layout, published_at: DateTime.now + (i - 8).days }
    end
    let!(:sa_posts) { [0, 2, 4].each { |i| tag!(posts[i], sa) } }
    let!(:whimsy_posts) { [1, 3, 5].each { |i| tag!(posts[i], whimsy) } }

    # Raunch: middle two. We want to return posts 2 and 3 ONLY if nsfw is truthy.
    # Otherwise they should never appear in prev/nek.
    let!(:nsfw_posts) { [2, 3].each { |i| tag!(posts[i], nsfw) } }

    describe 'No category filtering' do
      it { expect(posts[0].prev).to eq nil }
      it { expect(posts[0].nek).to eq posts[1] }
      it { expect(posts[2].prev).to eq posts[1] }
      it { expect(posts[2].nek).to eq posts[4] } # Not 3 - NSFW posts are hidden!
      it { expect(posts[5].prev).to eq posts[4] }
      it { expect(posts[5].nek).to eq nil }
    end

    describe 'Category filtering' do
      describe "filtering just Shite Advice" do
        it { expect(posts[0].prev(tag: sa)).to eq nil }
        it { expect(posts[0].nek(tag: sa)).to eq posts[4] } # 4, not 2 - 2 is NSFW

        it { expect(posts[1].prev(tag: sa)).to eq posts[0] }
        it { expect(posts[1].nek(tag: sa)).to eq posts[4] }

        it { expect(posts[2].prev(tag: sa)).to eq posts[0] }
        it { expect(posts[2].nek(tag: sa)).to eq posts[4] }

        it { expect(posts[3].prev(tag: sa)).to eq posts[0] }
        it { expect(posts[3].nek(tag: sa)).to eq posts[4] }

        it { expect(posts[4].prev(tag: sa)).to eq posts[0] }
        it { expect(posts[4].nek(tag: sa)).to eq nil }

        it { expect(posts[5].prev(tag: sa)).to eq posts[4] }
        it { expect(posts[5].nek(tag: sa)).to eq nil }
      end

      describe "filtering just Whimsy" do
        it { expect(posts[0].prev(tag: whimsy)).to eq nil }
        it { expect(posts[0].nek(tag: whimsy)).to eq posts[1] }

        it { expect(posts[1].prev(tag: whimsy)).to eq nil }
        it { expect(posts[1].nek(tag: whimsy)).to eq posts[5] }

        it { expect(posts[2].prev(tag: whimsy)).to eq posts[1] }
        it { expect(posts[2].nek(tag: whimsy)).to eq posts[5] }

        it { expect(posts[3].prev(tag: whimsy)).to eq posts[1] }
        it { expect(posts[3].nek(tag: whimsy)).to eq posts[5] }

        it { expect(posts[4].prev(tag: whimsy)).to eq posts[1] }
        it { expect(posts[4].nek(tag: whimsy)).to eq posts[5] }

        it { expect(posts[5].prev(tag: whimsy)).to eq posts[1] }
        it { expect(posts[5].nek(tag: whimsy)).to eq nil }
      end

      describe "NSFW filter: naughty posts appear only when whitelisted" do
        describe "querying post2 with nsfw filter absent" do
          it { expect(posts[1].prev(tag: sa)).to eq posts[0] }
          it { expect(posts[1].nek(tag: sa)).to eq posts[4] }
        end

        describe "querying post2 with nsfw filter manually false" do
          it { expect(posts[1].prev(tag: sa, nsfw: false)).to eq posts[0] }
          it { expect(posts[1].nek(tag: sa, nsfw: false)).to eq posts[4] }
        end

        describe "querying post2 with nsfw filter manually true" do
          it { expect(posts[1].prev(tag: sa, nsfw: true)).to eq posts[0] }
          it { expect(posts[1].nek(tag: sa, nsfw: true)).to eq posts[2] }
        end

        describe "querying post2 with category absent and nsfw absent" do
          it { expect(posts[1].prev).to eq posts[0] }
          it { expect(posts[1].nek).to eq posts[4] }
        end

        describe "querying post2 with category absent and nsfw false" do
          it { expect(posts[1].prev(nsfw: false)).to eq posts[0] }
          it { expect(posts[1].nek(nsfw: false)).to eq posts[4] }
        end

        describe "querying post1 with category absent and nsfw true" do
          it { expect(posts[0].prev(nsfw: true)).to eq nil }
          it { expect(posts[0].nek(nsfw: true)).to eq posts[1] }
        end

        describe "querying post2 with category absent and nsfw true" do
          it { expect(posts[1].prev(nsfw: true)).to eq posts[0] }
          it { expect(posts[1].nek(nsfw: true)).to eq posts[2] }
        end

        describe "querying post3 with category absent and nsfw true" do
          it { expect(posts[2].prev(nsfw: true)).to eq posts[1] }
          it { expect(posts[2].nek(nsfw: true)).to eq posts[3] }
        end

        describe "querying post4 with category absent and nsfw true" do
          it { expect(posts[3].prev(nsfw: true)).to eq posts[2] }
          it { expect(posts[3].nek(nsfw: true)).to eq posts[4] }
        end

        describe "querying post5 with category absent and nsfw true" do
          it { expect(posts[4].prev(nsfw: true)).to eq posts[3] }
          it { expect(posts[4].nek(nsfw: true)).to eq posts[5] }
        end

        describe "querying post6 with category absent and nsfw true" do
          it { expect(posts[5].prev(nsfw: true)).to eq posts[4] }
          it { expect(posts[5].nek(nsfw: true)).to eq nil }
        end
      end

      describe "Filtering"
    end
  end

  describe '.active_storage_url?' do
    context 'with ActiveStorage blob URL' do
      let(:url) { 'http://localhost:3000/rails/active_storage/blobs/redirect/xyz123/image.jpg' }

      it { expect(Comfy::Blog::Post.active_storage_url?(url)).to eq true }
    end

    context 'with external URL' do
      let(:url) { 'https://example.com/image.jpg' }

      it { expect(Comfy::Blog::Post.active_storage_url?(url)).to eq false }
    end

    context 'with relative path' do
      let(:url) { '/images/logo.png' }

      it { expect(Comfy::Blog::Post.active_storage_url?(url)).to eq false }
    end
  end

  describe '.a_bloody_emoji?' do
    context 'with emoji image' do
      let(:img) { Nokogiri::HTML.fragment('<img alt="😂">').at('img') }

      it { expect(Comfy::Blog::Post.a_bloody_emoji?(img)).to eq true }
    end

    context 'with non-emoji image' do
      let(:img) { Nokogiri::HTML.fragment('<img alt="A cute cat">').at('img') }

      it { expect(Comfy::Blog::Post.a_bloody_emoji?(img)).to eq false }
    end

    context 'with image without alt text' do
      let(:img) { Nokogiri::HTML.fragment('<img>').at('img') }

      it { expect(Comfy::Blog::Post.a_bloody_emoji?(img)).to eq false }
    end
  end

  describe '.blob_id_from_src' do
    context 'with Rails 6 format URL (Marshal-encoded)' do
      let(:blob_id) { 11 }
      let(:marshal_encoded) { Base64.strict_encode64(Marshal.dump(blob_id)) }
      let(:message) do
        Base64.urlsafe_encode64({ _rails: { message: marshal_encoded, exp: nil, pur: 'blob_id' } }.to_json, padding: false)
      end
      let(:signed_id) { "#{message}--somesignature123" }
      let(:url) { "http://localhost:3000/rails/active_storage/blobs/redirect/#{signed_id}/image.jpg" }

      it { expect(Comfy::Blog::Post.blob_id_from_src(src: url)).to eq blob_id }
    end

    context 'with Rails 8 format URL (direct data)' do
      let(:blob_id) { 1211 }
      let(:message) do
        Base64.urlsafe_encode64({ _rails: { data: blob_id, pur: 'blob_id' } }.to_json, padding: false)
      end
      let(:signed_id) { "#{message}--33788534f951b79669b0b8fb46bb3a00dfacc5c4" }
      let(:url) { "http://localhost:3000/rails/active_storage/blobs/redirect/#{signed_id}/comedian.png" }

      it { expect(Comfy::Blog::Post.blob_id_from_src(src: url)).to eq blob_id }
    end

    context 'with malformed signed_id' do
      let(:url) { 'http://localhost:3000/rails/active_storage/blobs/redirect/notbase64/image.jpg' }

      before { allow(Rails.logger).to receive(:error) }

      it { expect(Comfy::Blog::Post.blob_id_from_src(src: url)).to be_nil }
    end

    context 'with URL without signed_id' do
      let(:url) { 'http://example.com/image.jpg' }

      before { allow(Rails.logger).to receive(:error) }

      it { expect(Comfy::Blog::Post.blob_id_from_src(src: url)).to be_nil }
    end
  end

  describe '#first_img_src' do
    let!(:post) { create :post, site: site, layout: layout, content_cache: nil }

    context 'with no images in content_cache' do
      before { post.update_column(:content_cache, '<p>Just text, no images</p>') }

      it { expect(post.first_img_src).to be_nil }
    end

    context 'with only emoji images' do
      before { post.update_column(:content_cache, '<p><img alt="😂"><img alt="❤️"></p>') }

      it { expect(post.first_img_src).to be_nil }
    end

    context 'with regular images' do
      before { post.update_column(:content_cache, '<p><img src="http://example.com/cat.jpg" alt="cat"></p>') }

      it { expect(post.first_img_src).to eq 'http://example.com/cat.jpg' }
    end

    context 'with emoji images followed by regular images' do
      before { post.update_column(:content_cache, '<p><img alt="😂"><img src="http://example.com/real.jpg" alt="photo"></p>') }

      it { expect(post.first_img_src).to eq 'http://example.com/real.jpg' }
    end

    context 'with an image pasted in as a data: URI before a regular image' do
      before { post.update_column(:content_cache, '<p><img src="data:image/png;base64,iVBORw0KGgo="><img src="http://example.com/real.jpg"></p>') }

      it { expect(post.first_img_src).to eq 'http://example.com/real.jpg' }
    end

    context 'with only an image pasted in as a data: URI' do
      before { post.update_column(:content_cache, '<p><img src="data:image/png;base64,iVBORw0KGgo="></p>') }

      it { expect(post.first_img_src).to be_nil }
    end
  end

  describe '#process_content_images' do
    let!(:post) { create :post, site: site, layout: layout, content_cache: nil }
    let(:jpeg) { create :active_storage_blob, metadata: { 'analyzed' => true } }
    let(:gif) { create :active_storage_blob, content_type: 'image/gif', metadata: { 'analyzed' => true } }
    let(:variant) { instance_double(ActiveStorage::VariantWithRecord, processed: nil) }
    let(:blobs) { [jpeg, gif] }

    before do
      post.update_column(:content_cache, blobs.map { "<img src=\"http://localhost:3000/rails/active_storage/blobs/redirect/#{it.signed_id}/x\">" }.join)
      allow(PostContentImages).to receive(:variant).and_return(variant)
    end

    context 'with a JPEG and a GIF' do
      before { post.process_content_images }

      it { expect(PostContentImages).to have_received(:variant).with(jpeg, 1400).once }
      it { expect(variant).to have_received(:processed).once }
    end

    context 'with a picture wide enough for phone copies' do
      let(:jpeg) { create :active_storage_blob, metadata: { 'analyzed' => true, 'width' => 3000, 'height' => 2000 } }

      before { post.process_content_images }

      it 'makes every copy a reader might be served' do
        [800, 1200, 1400].each { expect(PostContentImages).to have_received(:variant).with(jpeg, it) }
      end
    end

    context 'when a picture fails to convert' do
      let(:blobs) { [jpeg, create(:active_storage_blob, metadata: { 'analyzed' => true })] }

      before do
        allow(variant).to receive(:processed).and_raise(StandardError, 'corrupt')
        post.process_content_images
      end

      it { expect(variant).to have_received(:processed).twice }
    end
  end

  describe '#resized_blob_or_orig_or_placeholder_url' do
    let!(:post) { create :post, site: site, layout: layout, content_cache: nil }

    context 'when post has no images' do
      before { post.update_column(:content_cache, '<p>No images here</p>') }

      it { expect(post.resized_blob_or_orig_or_placeholder_url(x: 100, y: 200)).to eq 'http://picsum.photos/100/200' }
    end

    context 'when post has external image URL' do
      before { post.update_column(:content_cache, '<img src="https://example.com/photo.jpg">') }

      it { expect(post.resized_blob_or_orig_or_placeholder_url).to eq 'https://example.com/photo.jpg' }
    end

    context 'when post has ActiveStorage image' do
      let(:blob) { create :active_storage_blob }
      let(:signed_id) { blob.signed_id }
      let(:as_url) { "http://localhost:3000/rails/active_storage/blobs/redirect/#{signed_id}/image.jpg" }

      before { post.update_column(:content_cache, "<img src=\"#{as_url}\">") }

      it { expect(post.resized_blob_or_orig_or_placeholder_url(x: 512, y: 512)).to match(%r{^/rails/active_storage/representations}) }
    end

    context 'when ActiveStorage blob cannot be found' do
      let(:invalid_as_url) { 'http://localhost:3000/rails/active_storage/blobs/redirect/invalid/image.jpg' }

      before do
        post.update_column(:content_cache, "<img src=\"#{invalid_as_url}\">")
        allow(Comfy::Blog::Post).to receive(:resized_blob_variant_from).and_return(nil)
      end

      it { expect(post.resized_blob_or_orig_or_placeholder_url(x: 100, y: 100)).to eq 'http://picsum.photos/100/100' }
    end
  end

  describe '.resized_blob_variant_from' do
    context 'with valid Rails 8 signed URL' do
      let(:blob) { create :active_storage_blob }
      let(:signed_id) { blob.signed_id }
      let(:url) { "http://localhost:3000/rails/active_storage/blobs/redirect/#{signed_id}/image.jpg" }
      let(:variant) { Comfy::Blog::Post.resized_blob_variant_from(url, x: 100, y: 100) }

      it { expect(variant).to be_present }
      it { expect(variant.blob).to eq blob }
      it { expect(variant.variation.transformations).to include(resize_to_fill: [100, 100], format: 'webp') }

      it 'is filed under the digest a request for its URL looks up, so the thumbnail made ahead is the one served' do
        expect(ActiveStorage::Variation.decode(variant.variation.key).digest).to eq variant.variation.digest
      end
    end

    context 'with Rails 6 signed URL (invalid signature in Rails 8)' do
      let(:blob) { create :active_storage_blob }
      let(:blob_id) { blob.id }
      let(:marshal_encoded) { Base64.strict_encode64(Marshal.dump(blob_id)) }
      let(:message) do
        Base64.urlsafe_encode64({ _rails: { message: marshal_encoded, exp: nil, pur: 'blob_id' } }.to_json, padding: false)
      end
      let(:signed_id) { "#{message}--oldsignature" }
      let(:url) { "http://localhost:3000/rails/active_storage/blobs/redirect/#{signed_id}/image.jpg" }
      let(:variant) { Comfy::Blog::Post.resized_blob_variant_from(url, x: 200, y: 200) }

      it { expect(variant).to be_present }
      it { expect(variant.blob.id).to eq blob_id }
    end

    context 'with completely invalid URL' do
      let(:url) { 'http://example.com/not-activestorage/invalid/image.jpg' }

      it { expect(Comfy::Blog::Post.resized_blob_variant_from(url, x: 100, y: 100)).to be_nil }
    end
  end

  describe '#process_thumbnails' do
    let!(:post) { create :post, site: site, layout: layout, content_cache: nil }
    let(:variant) { instance_double(ActiveStorage::VariantWithRecord, processed: nil) }

    before { allow(Comfy::Blog::Post).to receive(:resized_blob_variant_from).and_return(variant) }

    context 'with an ActiveStorage image' do
      before do
        post.update_column(:content_cache, '<img src="http://localhost:3000/rails/active_storage/blobs/redirect/abc/image.jpg">')
        post.process_thumbnails
      end

      it { expect(variant).to have_received(:processed).exactly(3).times }

      it 'makes the lead and row sizes' do
        Comfy::Blog::Post::CARD_IMAGE_SIZES.each do |x, y|
          expect(Comfy::Blog::Post).to have_received(:resized_blob_variant_from).with(anything, x: x, y: y)
        end
      end
    end

    context 'with an external image' do
      before do
        post.update_column(:content_cache, '<img src="https://example.com/photo.jpg">')
        post.process_thumbnails
      end

      it { expect(Comfy::Blog::Post).not_to have_received(:resized_blob_variant_from) }
    end
  end

  describe 'saving' do
    let!(:post) { create :post, site: site, layout: layout }

    it 'queues the thumbnails for a published post' do
      expect { post.update!(is_published: true, title: 'New title') }.to have_enqueued_job(PostThumbnailsJob).with(post.id)
    end

    it 'skips an unpublished post' do
      expect { post.update!(is_published: false, title: 'New title') }.not_to have_enqueued_job(PostThumbnailsJob)
    end
  end
end
