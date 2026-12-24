# frozen_string_literal: true

require 'rails_helper'

# A post's revision history: the sidebar on its edit page, a revision against
# the current body, and restoring one.
RSpec.describe 'Comfy::Admin::Blog::Revisions::PostController', type: :request do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:post_record) do
    create :post, site: site, layout: layout,
                  fragments_attributes: [{ identifier: 'content', tag: 'wysiwyg', content: '<p>First draft</p>' }]
  end

  # Saving a new body keeps the old one as a revision.
  let!(:revision) do
    post_record.update!(fragments_attributes: [{ identifier: 'content', tag: 'wysiwyg', content: '<p>Second draft</p>' }])
    post_record.revisions.sole
  end

  def body = post_record.reload.fragments.find_by(identifier: 'content').content

  before { reset_cms_config }

  describe 'GET index' do
    it 'opens the latest revision' do
      get comfy_admin_blog_post_revisions_path(site, post_record), headers: admin_headers
      expect(response).to redirect_to comfy_admin_blog_post_revision_path(site, post_record, revision)
    end

    it 'goes back to the post when it has none' do
      post_record.revisions.delete_all
      get comfy_admin_blog_post_revisions_path(site, post_record), headers: admin_headers
      expect(response).to redirect_to edit_comfy_admin_blog_post_path(site, post_record)
    end

    it 'needs signing in' do
      get comfy_admin_blog_post_revisions_path(site, post_record)
      expect(response).to redirect_to comfy_admin_sign_in_path
    end
  end

  describe 'GET show' do
    def shown_previous
      get comfy_admin_blog_post_revision_path(site, post_record, revision), headers: admin_headers
      Nokogiri::HTML(response.body).at_css('.revision .content').text.strip
    end

    it 'shows the revision beside the current body' do
      get comfy_admin_blog_post_revision_path(site, post_record, revision), headers: admin_headers
      expect(response).to have_http_status :success
      expect(CGI.unescapeHTML(response.body)).to include('<p>Second draft</p>')
    end

    it 'shows a revision stored as JSON, with string keys' do
      expect(shown_previous).to eq '<p>First draft</p>'
    end

    it 'shows an older revision stored as YAML, with symbol keys' do
      yaml = { 'fragments_attributes' => [{ identifier: 'content', tag: 'wysiwyg', content: '<p>First draft</p>' }] }.to_yaml
      # Straight into the column: going through the model would store it as JSON.
      Comfy::Cms::Revision.connection.exec_update(
        'UPDATE comfy_cms_revisions SET data = $1 WHERE id = $2', 'SQL', [yaml, revision.id]
      )
      expect(shown_previous).to eq '<p>First draft</p>'
    end
  end

  describe 'a revision that’s gone' do
    before { get comfy_admin_blog_post_revision_path(site, post_record, 0), headers: admin_headers }

    it { expect(response).to redirect_to edit_comfy_admin_blog_post_path(site, post_record) }
    it { expect(flash[:danger]).to be_present }
  end

  describe 'a post that’s gone' do
    before { get comfy_admin_blog_post_revisions_path(site, 0), headers: admin_headers }

    it { expect(response).to redirect_to comfy_admin_blog_posts_path(site) }
    it { expect(flash[:danger]).to be_present }
  end

  describe 'PATCH revert' do
    before { patch revert_comfy_admin_blog_post_revision_path(site, post_record, revision), headers: admin_headers }

    it { expect(response).to redirect_to edit_comfy_admin_blog_post_path(site, post_record) }
    it { expect(body).to eq '<p>First draft</p>' }

    it 'keeps the body it replaced as a revision in turn' do
      expect(post_record.revisions.order(:id).last.data['fragments_attributes'].sole['content']).to eq '<p>Second draft</p>'
    end
  end
end
