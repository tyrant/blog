# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Comfy::Admin::Blog::PostsController', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:blog_post) { create :post, site: site, layout: layout }

  before do
    reset_cms_config
    reset_blog_config
  end

  describe 'GET /admin/sites/:site_id/blog-posts' do
    context 'with authentication' do
      before { 
        get comfy_admin_blog_posts_path(site_id: site.id), headers: admin_headers
      }

      it { expect(response).to have_http_status :success }
      it { expect(response.body).to include 'Substack Blizzard' }
      it { expect(response.body).to include comfy_admin_substack_blizzard_path }
    end

    context 'without authentication' do
      before { get comfy_admin_blog_posts_path(site_id: site.id) }

      it { expect(response).to redirect_to comfy_admin_sign_in_path }
    end

    context 'with a title search' do
      let!(:match)    { create :post, site: site, layout: layout, custom_title: 'Molten Salt Ambrosia' }
      let!(:no_match) { create :post, site: site, layout: layout, custom_title: 'Unrelated Nonsense' }

      before { get comfy_admin_blog_posts_path(site_id: site.id, q: 'molten'), headers: admin_headers }

      it { expect(response.body).to include 'Molten Salt Ambrosia' }
      it { expect(response.body).to_not include 'Unrelated Nonsense' }
    end
  end

  describe 'GET /admin/sites/:site_id/blog-posts/new' do
    before {
      get new_comfy_admin_blog_post_path(site_id: site.id), headers: admin_headers
    }

    it { expect(response).to have_http_status :success }
  end

  describe 'POST /admin/sites/:site_id/blog-posts' do
    let(:valid_params) { { post: { title: 'New Blog Post', slug: 'new-blog-post', layout_id: layout.id, is_published: true } } }

    it {
      expect { post comfy_admin_blog_posts_path(site_id: site.id), params: valid_params, headers: admin_headers }
        .to change { Comfy::Blog::Post.count }
        .by 1
    }

    context 'new posts default to unpublished' do
      let(:params_without_is_published) { { post: { title: 'Draft Post', slug: 'draft-post', layout_id: layout.id } } }

      before {
        post comfy_admin_blog_posts_path(site_id: site.id), params: params_without_is_published, headers: admin_headers
      }

      it { expect(Comfy::Blog::Post.find_by(slug: 'draft-post').is_published).to be false }
    end
  end

  describe 'GET /admin/sites/:site_id/blog-posts/:id/edit' do
    before {
      get edit_comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id), headers: admin_headers
    }

    it { expect(response).to have_http_status :success }

    it 'renders a generate-subtitle-sample button carrying the config template' do
      expect(response.body).to include 'data-subtitle-sample'
    end

    it 'says the post syncs to the main publication' do
      expect(response.body).to include 'Syncs to Sexyverse Advice'
    end
  end

  describe 'GET edit for a post that syncs elsewhere' do
    def edit_page
      get edit_comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id), headers: admin_headers
      Nokogiri::HTML(response.body)
    end

    it 'names the Section a Whimsy post files into' do
      SubstackSyncConfig.instance.update!(publication_host: 'pub.substack.com', section_id: 77, section_name: 'Believe your own BS')
      BlogPostTag.without_mirror { blog_post.tags << Tag.create!(name: 'Whimsy') }
      expect(edit_page.at_css('#substack-destination').text.squish).to eq 'Syncs to Sexyverse Advice · Believe your own BS'
    end

    context 'a tech blog post' do
      before do
        SubstackPublication.create!(key: 'work', name: 'Why won’t it just WORK?', category_label: 'Substack WORK')
        BlogPostTag.without_mirror { blog_post.tags << Tag.create!(name: 'Tech') }
      end

      it 'names the tech blog and warns while it has no address' do
        expect(edit_page.at_css('#substack-destination').text.squish)
          .to eq 'Syncs to Why won’t it just WORK? (no Substack address set yet)'
      end

      it 'warns that a paywall line still cuts the post short on the site' do
        blog_post.update_column(:content_cache, '<p>Free</p><hr class="paywall"><p>Paid</p>')
        expect(edit_page.text).to include 'site still stops at the paywall line'
      end

      it 'copies for Medium without the advice banner' do
        expect(edit_page.at_css('#copy-for-medium')['data-banner-url']).to be_nil
      end
    end
  end

  describe 'GET /admin/sites/:site_id/blog-posts/:id/edit (newer/older navigation)' do
    let!(:older_post) { create :post, site: site, layout: layout, title: 'Older Post', slug: 'older', published_at: 3.days.ago }
    let!(:middle_post) { create :post, site: site, layout: layout, title: 'Middle Post', slug: 'middle', published_at: 2.days.ago }
    let!(:newer_post) { create :post, site: site, layout: layout, title: 'Newer Post', slug: 'newer', published_at: 1.day.ago }

    # Just for this block! Only have the three posts above - the other one mucks
    # up the older/newer post title presences/absences.
    before { blog_post.destroy! }

    context 'when viewing the middle post' do
      before {
        get edit_comfy_admin_blog_post_path(site_id: site.id, id: middle_post.id), headers: admin_headers
      }

      it { expect(response.body).to include('Newer Post') }
      it { expect(response.body).to include('Older Post') }
    end

    context 'when viewing the newest post' do
      before {
        get edit_comfy_admin_blog_post_path(site_id: site.id, id: newer_post.id), headers: admin_headers
      }

      it { expect(response.body).to include('Middle Post') }
      it { expect(response.body).to match(/<div class='newer-post'>\s*<\/div>/m) }
    end

    context 'when viewing the oldest post' do
      before {
        get edit_comfy_admin_blog_post_path(site_id: site.id, id: older_post.id), headers: admin_headers
      }

      it { expect(response.body).to include('Middle Post') }
      it { expect(response.body).to match(/<div class='older-post'>\s*<\/div>/m) }
    end
  end

  describe 'PATCH /admin/sites/:site_id/blog-posts/:id' do
    let(:update_params) { { post: { title: 'Updated Post Title' } } }

    before { 
      patch comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id), params: update_params, headers: admin_headers
    }

    it { expect(blog_post.reload.title).to eq 'Updated Post Title' }
  end

  describe 'PATCH /admin/sites/:site_id/blog-posts/:id (substack audience)' do
    it 'persists the selected audience' do
      patch comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id),
            params: { post: { substack_audience: 'only_paid' } }, headers: admin_headers
      expect(blog_post.reload.substack_audience).to eq 'only_paid'
    end
  end

  describe 'GET /admin/sites/:site_id/blog-posts/:id/edit (tags)' do
    let(:tag_options) { Nokogiri::HTML(response.body).css('.js-tags-select option').map(&:text) }

    context 'with tags' do
      before do
        BlogPostTag.without_mirror { blog_post.tags = [Tag.create!(name: 'writing')] }
        Tag.create!(name: 'advice')
        get edit_comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id), headers: admin_headers
      end

      it 'renders only the post’s own tags, leaving the rest to the live search' do
        expect(tag_options).to eq ['writing']
      end

      it { expect(response.body).to include %(data-tags-url="#{comfy_admin_tags_path(format: :json)}") }
    end

    context 'before any tag exists' do
      before { get edit_comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id), headers: admin_headers }

      it 'still renders the tag picker, so the first tag can be created from it' do
        expect(response.body).to include 'js-tags-select'
      end
    end
  end

  describe 'PATCH /admin/sites/:site_id/blog-posts/:id (tags)' do
    let!(:writing) { Tag.create!(name: 'writing') }
    let!(:advice)  { Tag.create!(name: 'advice') }

    before { allow(Substack::TagMirror).to receive(:assign) }

    it 'assigns the selected tags' do
      patch comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id),
            params: { post: { tag_ids: ['', writing.id.to_s, advice.id.to_s] } }, headers: admin_headers
      expect(blog_post.reload.tags).to contain_exactly(writing, advice)
    end

    it 'removes deselected tags' do
      blog_post.tags = [writing, advice]
      patch comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id),
            params: { post: { tag_ids: ['', writing.id.to_s] } }, headers: admin_headers
      expect(blog_post.reload.tags).to contain_exactly(writing)
    end

    it 'mirrors a newly-assigned tag to Substack' do
      patch comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id),
            params: { post: { tag_ids: ['', writing.id.to_s] } }, headers: admin_headers
      expect(Substack::TagMirror).to have_received(:assign)
    end

    it 'does not mirror tags on a JSON autosave' do
      blog_post.tags = [writing]
      patch "#{comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id)}.json",
            params: { post: { title: 'Autosaved', tag_ids: [''] } },
            headers: admin_headers.merge('Accept' => 'application/json')
      expect(blog_post.reload.tags).to contain_exactly(writing)
    end
  end

  describe 'PATCH /admin/sites/:site_id/blog-posts/:id (categorizations)' do
    let!(:category) { create :category, site: site, label: 'Medium' }
    let(:update_params) do
      { post: { category_ids: ['', category.id.to_s],
                categorizations_data: { category.id.to_s => { url: 'https://medium.com/x', data: '{"id":"abc"}' } } } }
    end

    before {
      patch comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id), params: update_params, headers: admin_headers
    }

    it { expect(blog_post.categorizations.first.url).to eq 'https://medium.com/x' }
    it { expect(blog_post.categorizations.first.data).to eq({ 'id' => 'abc' }) }
  end

  describe 'autosave (JSON) does not overwrite categorization data' do
    let!(:category) { create :category, site: site, label: 'Medium' }
    let!(:categorization) do
      create :categorization, category: category, categorized: blog_post,
             url: 'https://medium.com/fresh', data: { 'blizzard' => [{ 'text' => 'fresh' }] }
    end
    let(:json_headers) { admin_headers.merge('Accept' => 'application/json') }
    # Mimics a stale tab re-submitting the at-load category panel during autosave.
    let(:stale_params) do
      { post: { title: 'Autosaved', category_ids: ['', category.id.to_s],
                categorizations_data: { category.id.to_s => { url: 'https://medium.com/STALE', data: '{}' } } } }
    end

    before {
      patch "#{comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id)}.json",
            params: stale_params, headers: json_headers
    }

    it { expect(response).to have_http_status :success }
    it { expect(blog_post.reload.title).to eq 'Autosaved' }
    it { expect(categorization.reload.url).to eq 'https://medium.com/fresh' }
    it { expect(categorization.reload.data).to eq({ 'blizzard' => [{ 'text' => 'fresh' }] }) }
  end

  describe 'GET edit renders categorization fields' do
    let!(:category) { create :category, site: site, label: 'Medium' }
    let!(:categorization) { create :categorization, category: category, categorized: blog_post, url: 'https://medium.com/y' }

    before {
      get edit_comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id), headers: admin_headers
    }

    it { expect(response.body).to include 'https://medium.com/y' }
    it { expect(response.body).to include 'categorizations_data' }
    it { expect(response.body).to include 'data-cms-cm-mode="application/json"' }
  end

  describe 'PATCH /admin/sites/:site_id/blog-posts/:id.json (autosave)' do
    let(:update_params) { { post: { title: 'Autosaved Title' } } }
    let(:json_headers) { admin_headers.merge('Accept' => 'application/json') }

    context 'with valid params' do
      before {
        patch "#{comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id)}.json",
              params: update_params,
              headers: json_headers
      }

      it { expect(response).to have_http_status :success }
      it { expect(response.content_type).to include 'application/json' }
      it { expect(JSON.parse(response.body)['success']).to be true }
      it { expect(JSON.parse(response.body)['updated_at']).to be_present }
      it { expect(blog_post.reload.title).to eq 'Autosaved Title' }
    end

    context 'with invalid params' do
      let(:invalid_params) { { post: { title: '', slug: '' } } }

      before {
        patch "#{comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id)}.json",
              params: invalid_params,
              headers: json_headers
      }

      it { expect(response).to have_http_status :unprocessable_entity }
      it { expect(JSON.parse(response.body)['success']).to be false }
      it { expect(JSON.parse(response.body)['error']).to be_present }
    end
  end

  describe 'PATCH /admin/sites/:site_id/blog-posts/:id from a form opened before another edit' do
    let(:path) { comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id) }
    let(:page) { Nokogiri::HTML(response.body) }
    let(:stale_params) do
      { edit_version: opened_version, post: { title: 'Older tab', fragments_attributes: { '0' => { identifier: 'content', content: 'older words' } } } }
    end
    let!(:opened_version) { blog_post.edit_version }

    before { blog_post.update!(title: 'Newer edit') }

    context 'by autosave' do
      before { patch "#{path}.json", params: stale_params, headers: admin_headers.merge('Accept' => 'application/json') }

      it { expect(response).to have_http_status :conflict }
      it { expect(response.parsed_body['conflict']).to be true }
      it { expect(blog_post.reload.title).to eq 'Newer edit' }
    end

    context 'by the Update button' do
      before { patch path, params: stale_params, headers: admin_headers }

      it { expect(response).to have_http_status :conflict }
      it { expect(blog_post.reload.title).to eq 'Newer edit' }
      it { expect(page.text).to include 'changed somewhere else' }
      it { expect(page.at_css('textarea[name="post[title]"]').text.strip).to eq 'Older tab' }
      it { expect(page.at_css('input[name="edit_version"]')['value']).to eq blog_post.reload.edit_version }
      it { expect(page.at_css('input[name="edit_version"]')['data-autosave']).to eq 'off' }

      it 'replaces the newer edit when sent again' do
        patch path, params: stale_params.merge(edit_version: page.at_css('input[name="edit_version"]')['value']), headers: admin_headers
        expect(blog_post.reload.title).to eq 'Older tab'
      end
    end

    context 'by the Update button, with a file and categories' do
      let!(:category) { create :category, site: site, label: 'Medium' }
      let(:stale_params) do
        { edit_version: opened_version,
          post: { title: 'Older tab', category_ids: ['', category.id.to_s],
                  fragments_attributes: { '0' => { identifier: 'picture', tag: 'file', files: fixture_file_upload('test_image.jpg', 'image/jpeg') } } } }
      end

      before do
        blog_post.fragments.create!(identifier: 'picture', tag: 'file')
        patch path, params: stale_params, headers: admin_headers
      end

      it { expect(response).to have_http_status :conflict }
      it { expect(blog_post.reload.categories).to be_empty }
      it { expect(blog_post.fragments.find_by(identifier: 'picture').attachments).to be_empty }
    end
  end

  describe 'PATCH /admin/sites/:site_id/blog-posts/:id.json twice from one form' do
    let(:json_headers) { admin_headers.merge('Accept' => 'application/json') }

    def autosave(title, version)
      patch "#{comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id)}.json",
            params: { edit_version: version, post: { title: title } }, headers: json_headers
    end

    before do
      autosave('First', blog_post.reload.edit_version)
      autosave('Second', response.parsed_body['edit_version'])
    end

    it { expect(blog_post.reload.title).to eq 'Second' }
  end

  describe 'DELETE /admin/sites/:site_id/blog-posts/:id' do
    it {
      expect { delete comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id), headers: admin_headers }
        .to change { Comfy::Blog::Post.count }
        .by -1
    }
  end

  describe 'POST /admin/sites/:site_id/blog-posts/:id/sync-to-substack' do
    context 'with authentication' do
      before do
        allow(SubstackPostSyncJob).to receive(:perform_later)
        post sync_to_substack_comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id),
             headers: admin_headers
      end

      it { expect(response).to have_http_status :success }

      it 'returns JSON with success: true' do
        expect(JSON.parse(response.body)['success']).to be true
      end

      it 'enqueues the sync job for the post' do
        expect(SubstackPostSyncJob).to have_received(:perform_later).with(blog_post.id)
      end
    end

    context 'without authentication' do
      before { post sync_to_substack_comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id) }

      it { expect(response).to have_http_status :unauthorized }
    end
  end

  describe 'POST /admin/sites/:site_id/blog-posts/:id/sync-to-bluesky' do
    context 'with authentication' do
      before do
        allow(BlueskyPostSyncJob).to receive(:perform_later)
        post sync_to_bluesky_comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id),
             headers: admin_headers
      end

      it { expect(response).to have_http_status :success }

      it 'returns JSON with success: true' do
        expect(JSON.parse(response.body)['success']).to be true
      end

      it 'enqueues the sync job for the post' do
        expect(BlueskyPostSyncJob).to have_received(:perform_later).with(blog_post.id)
      end
    end

    context 'without authentication' do
      before { post sync_to_bluesky_comfy_admin_blog_post_path(site_id: site.id, id: blog_post.id) }

      it { expect(response).to have_http_status :unauthorized }
    end
  end
end
