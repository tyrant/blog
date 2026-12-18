# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PostThumbnailsJob, type: :job do
  let!(:site) { create :site }
  let!(:layout) { create :layout, site: site }
  let!(:post) { create :post, site: site, layout: layout }

  context 'with a post' do
    before do
      allow(Comfy::Blog::Post).to receive(:find_by).with(id: post.id).and_return(post)
      allow(post).to receive(:process_thumbnails)
      allow(post).to receive(:process_content_images)
      described_class.perform_now(post.id)
    end

    it { expect(post).to have_received(:process_thumbnails) }
    it { expect(post).to have_received(:process_content_images) }
  end

  it 'does nothing for a deleted post' do
    expect { described_class.perform_now(-1) }.not_to raise_error
  end
end
