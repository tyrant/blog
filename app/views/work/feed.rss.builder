# frozen_string_literal: true

xml.instruct! :xml, version: "1.0"
xml.rss version: "2.0" do
  xml.channel do
    xml.title work_title
    xml.description "Mikey Clarke on web development."
    xml.link work_url

    @posts.each do |post|
      url = work_post_url(year: post.year, month: post.month, slug: post.slug)

      xml.item do
        xml.title post.title
        xml.description work_excerpt(post, length: 400)
        xml.pubDate post.published_at.to_fs(:rfc822)
        xml.link url
        xml.guid url
      end
    end
  end
end
