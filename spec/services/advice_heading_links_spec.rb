# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AdviceHeadingLinks do
  let(:site) { create :site, hostname: 'mikeyclarke.co.nz' }
  let(:layout) { create :layout, site: site }
  let(:asks_href) { 'https://www.facebook.com/groups/393804108644865/posts/625395595485714/' }
  let(:answer_href) { 'https://www.facebook.com/groups/393804108644865/posts/625395595485714/?comment_id=6254&amp;x=1' }
  let(:advice) do
    <<~HTML
      <p>Intro, citing <a href="#{asks_href}">the thread</a>.</p>
      <h2>
      <a href="#{asks_href}">Tóta asks</a><br>
      </h2>
      <p>Why do chickens &amp; ducks…?</p>
      <h2><a href="#{answer_href}">My answer</a></h2>
      <p>Because.</p>
    HTML
  end

  def advice_post(html = advice, **attrs)
    post = create(:post, site: site, layout: layout, custom_slug: 'chicken-cloacas',
                         published_at: Time.zone.local(2021, 11, 8, 14), **attrs)
    create(:fragment, record: post, content: html)
    post.reload.tap(&:content_cache)
  end

  def result_for(post) = described_class.scan(Comfy::Blog::Post.where(id: post.id)).first

  let(:home) { 'https://mikeyclarke.co.nz/blog/2021/11/chicken-cloacas' }
  # The advice HTML with just the two headings' hrefs swapped: the intro's link
  # to the same thread comes first and stays.
  let(:edited) do
    advice.sub(%(<a href="#{asks_href}">Tóta), %(<a href="#{home}">Tóta)).sub(answer_href, home)
  end

  describe '.scan' do
    it 'picks out a post in the format, both links to Facebook' do
      result = result_for(advice_post)
      expect(result.status).to eq :edit
      expect(result.changes).to eq [[asks_href, home], [answer_href, home]]
    end

    it 'changes only the two headings’ hrefs, leaving the rest byte for byte' do
      expect(result_for(advice_post).html).to eq edited
    end

    it 'leaves alone a post whose links go elsewhere' do
      quora = advice.gsub('https://www.facebook.com/groups/393804108644865', 'https://www.quora.com/q')
      expect(result_for(advice_post(quora))).to have_attributes(status: :skip, reason: :elsewhere, detail: 'www.quora.com')
    end

    it 'leaves alone a post with only its question linked' do
      one = advice.sub(%(<a href="#{answer_href}">My answer</a>), 'My answer')
      expect(result_for(advice_post(one))).to have_attributes(reason: :one_link, detail: 'Tóta asks')
    end

    it 'leaves alone a heading that is only partly a link' do
      part = advice.sub(%(<a href="#{asks_href}">Tóta asks</a>), %(<a href="#{asks_href}">Tóta</a> asks))
      expect(result_for(advice_post(part)).reason).to eq :part_link
    end

    it 'leaves alone headings in other words' do
      reply = advice.sub('My answer', 'My reply')
      expect(result_for(advice_post(reply))).to have_attributes(reason: :other_headings, detail: 'Tóta asks / My reply')
    end

    it 'leaves alone a post without linked headings' do
      expect(result_for(advice_post('<p>Just a post.</p>')).reason).to eq :no_links
    end

    it 'leaves alone a draft, whose address could change' do
      expect(result_for(advice_post(is_published: false)).reason).to eq :draft
    end

    it 'knows a post already pointing home' do
      expect(result_for(advice_post(edited)).status).to eq :done
    end

    it 'notes where else the post lives' do
      post = advice_post
      create :categorization, category: create(:category, label: 'Medium', site: site), categorized: post, url: 'https://m/x'
      expect(result_for(post).mirrors).to eq %w[Medium]
    end
  end

  describe '.apply and .restore' do
    let(:dir) { Dir.mktmpdir }
    let!(:post) { advice_post }
    let!(:other) { advice_post('<p>Just a post.</p>', custom_slug: 'other') }
    let(:fragment_content) { post.fragments.find_by!(identifier: 'content').reload.content }

    before { @edits, @path = described_class.apply(dir: dir) }

    after { FileUtils.remove_entry(dir) }

    it 'edits the post’s content and its cached page' do
      expect(@edits.map(&:post)).to eq [post]
      expect(fragment_content).to eq edited
      expect(post.reload.read_attribute(:content_cache)).to eq post.render
      expect(Nokogiri::HTML(post.content_cache).css('h2 a').map { it['href'] }).to eq [home, home]
    end

    it 'leaves the intro’s own link to Facebook' do
      expect(Nokogiri::HTML(post.reload.content_cache).at_css('p a')['href']).to eq asks_href
    end

    it 'writes a backup first' do
      entry = JSON.parse(File.read(@path)).sole
      expect(entry.slice('post_id', 'old_content')).to eq('post_id' => post.id, 'old_content' => advice)
    end

    it 'is done after' do
      expect(result_for(post).status).to eq :done
    end

    it 'puts it all back on restore' do
      expect(described_class.restore(@path)).to eq [[post.id], []]
      expect(fragment_content).to eq advice
      expect(post.reload.read_attribute(:content_cache)).to eq post.render
      expect(result_for(post).status).to eq :edit
    end

    it 'skips a post changed since the edit on restore' do
      post.fragments.find_by!(identifier: 'content').update_columns(content: '<p>Rewritten.</p>')
      expect(described_class.restore(@path)).to eq [[], [post.id]]
      expect(fragment_content).to eq '<p>Rewritten.</p>'
    end
  end
end
