# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Blog post autosave', type: :system do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:blog_post) { create :post, site: site, layout: layout }


  before do
    page.driver.browser.manage.window.resize_to(1280, 800)
  end

  describe 'autosave indicator' do
    context 'on edit page' do
      before do
        sign_in_admin_in_browser
        visit "http://#{Capybara.server_host}:#{Capybara.server_port}/admin/sites/#{site.id}/blog-posts/#{blog_post.id}/edit"
      end

      it { expect(page).to have_selector('form[action*="/blog-posts/"]') }

      it 'has CMS.autosave defined' do
        result = page.evaluate_script('typeof window.CMS !== "undefined" && typeof window.CMS.autosave !== "undefined"')
        expect(result).to be true
      end

      it 'creates autosave indicator after manual init' do
        # Re-run init to ensure it runs after page is fully loaded
        page.execute_script('window.CMS.autosave.init()')
        expect(page).to have_css('.autosave-indicator', wait: 2)
      end
    end

    context 'with the edit page open' do
      let(:indicator) { page.find('.autosave-indicator', visible: :all).text }

      # What the two-minute timer does.
      def autosave
        page.evaluate_async_script('CMS.autosave.save().then(arguments[0])')
      end

      def newer_edit_elsewhere
        Comfy::Blog::Post.find(blog_post.id).update!(title: 'Newer edit')
      end

      before do
        blog_post.update!(fragments_attributes: [{ identifier: 'content', tag: 'wysiwyg', content: "<p>Some <b>words</b></p>\n\n<p>More</p>" }])
        sign_in_admin_in_browser
        visit "http://#{Capybara.server_host}:#{Capybara.server_port}/admin/sites/#{site.id}/blog-posts/#{blog_post.id}/edit"
        page.has_css?('.redactor-editor')
        Timeout.timeout(5) { sleep 0.05 until page.evaluate_script('CMS.autosave.savedContents !== null') }
      end

      it 'saves nothing when nothing changed' do
        expect { autosave }.to_not(change { blog_post.reload.updated_at })
      end

      it 'saves a changed title' do
        fill_in 'post[title]', with: 'Typed title'
        autosave
        expect(blog_post.reload.title).to eq 'Typed title'
      end

      it 'saves words typed in the editor' do
        page.find('.redactor-editor').send_keys 'typed words '
        Timeout.timeout(5) { sleep 0.05 until page.evaluate_script("document.querySelector('textarea[name*=\"[content]\"]').value").include?('typed words') }
        autosave
        expect(blog_post.reload.fragments.first.content).to include 'typed words'
      end

      it 'saves a second change from the same page' do
        %w[First Second].each do |title|
          fill_in 'post[title]', with: title
          autosave
        end
        expect(blog_post.reload.title).to eq 'Second'
      end

      it 'keeps a newer edit made elsewhere' do
        fill_in 'post[title]', with: 'Older tab'
        newer_edit_elsewhere
        autosave
        expect(blog_post.reload.title).to eq 'Newer edit'
      end

      it 'says why it did not save' do
        fill_in 'post[title]', with: 'Older tab'
        newer_edit_elsewhere
        autosave
        expect(indicator).to include 'changed somewhere else'
      end

      it 'stays off after Update is refused, until the next one' do
        fill_in 'post[title]', with: 'Older tab'
        newer_edit_elsewhere
        page.find('input[type="submit"][name="commit"]').click
        page.has_text?('Not saved: this post was changed somewhere else')
        expect(page.evaluate_script('CMS.autosave.timer')).to be_nil
      end
    end

    context 'on new post page' do
      before do
        sign_in_admin_in_browser
        visit "http://#{Capybara.server_host}:#{Capybara.server_port}/admin/sites/#{site.id}/blog-posts/new"
      end

      it { expect(page).not_to have_css('.autosave-indicator') }
    end
  end
end
