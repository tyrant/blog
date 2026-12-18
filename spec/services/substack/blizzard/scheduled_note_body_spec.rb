# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Substack::Blizzard::ScheduledNoteBody do

  def text(string, href: nil)
    node = { 'type' => 'text', 'text' => string }
    node['marks'] = [{ 'type' => 'link', 'attrs' => { 'href' => href } }] if href
    node
  end

  def paragraph(*nodes) = { 'type' => 'paragraph', 'content' => nodes }

  let(:post_url) { 'https://mikeyclarke.substack.com/p/on-217' }

  context 'with a text group' do
    let(:body) { { 'type' => 'doc', 'content' => [paragraph(text('Read on: '), text(post_url, href: post_url))] } }
    let(:result) { described_class.build('categorization_id' => 7, 'uid' => 'e0', 'body_json' => body, 'post_url' => post_url) }

    it('keeps the stored body as is') { expect(result.body_json).to eq body }
    it('shows its post as a card') { expect(result.attachment_urls).to eq [post_url] }
  end

  context 'with an unattached note that has no post' do
    let(:result) { described_class.build('uid' => 'u0', 'body_json' => { 'type' => 'doc', 'content' => [] }, 'post_url' => nil) }

    it { expect(result.attachment_urls).to eq [] }
  end

  context 'with a quotation' do
    let(:review_url) { 'https://mikeyclarke.substack.com/p/reviews-page-20?open=false#%C2%A7385' }
    let(:author_post) { 'https://amp2020.substack.com/p/i-feel-so-sorry' }
    let(:mention) { { 'type' => 'substack_mention', 'attrs' => { 'id' => 392316013, 'label' => 'A.M.P', 'mentionType' => 'user', 'url' => nil } } }
    let(:attribution) { paragraph(text('Oceans of thanks to the '), mention, text(", they're great. Here's one you may like: "), text(author_post, href: author_post)) }
    let(:body) do
      { 'type' => 'doc', 'attrs' => { 'schemaVersion' => 'v1' }, 'content' => [
        paragraph(text('Sexyverse Advice IMMACULATE review #385:')),
        { 'type' => 'blockquote', 'content' => [paragraph(text('"a gem"'))] },
        paragraph(text('🔗 — '), text(described_class::PLACEHOLDER, href: review_url), text('.')),
        attribution,
        paragraph(text('Enjoy all 540 reviews at my Reviews Pages: '),
                  text(described_class::PLACEHOLDER, href: Substack::Blizzard::QuotationNote::REVIEWS_URL), text('.'))
      ] }
    end
    let(:pick) { { 'quotation_id' => 3, 'body_json' => body } }
    let(:result) { described_class.build(pick) }

    it 'drops the "all N reviews" paragraph, which the Reviews page card replaces' do
      expect(Substack::NoteParser.plaintext(result.body_json)).not_to include 'reviews at my Reviews Pages'
    end

    it('keeps the rest') { expect(result.body_json['content'].size).to eq 4 }
    it('shows each link as its URL') { expect(result.body_json['content'][2]['content'][1]['text']).to eq review_url }
    it('keeps the @mention') { expect(result.body_json['content'][3]['content']).to include mention }
    it('cards the author’s post and the Reviews page') { expect(result.attachment_urls).to eq [author_post, Substack::Blizzard::QuotationNote::REVIEWS_URL] }
    it('leaves the pick’s body untouched') { expect { result }.not_to(change { body.to_json }) }

    context 'when the thanks don’t end with a post' do
      let(:attribution) { paragraph(text('Bags of thanks to '), text('Ann', href: 'https://substack.com/@ann'), text('.')) }

      it { expect(result.attachment_urls).to eq [Substack::Blizzard::QuotationNote::REVIEWS_URL] }
    end
  end
end
