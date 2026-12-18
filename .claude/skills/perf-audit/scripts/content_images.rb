# frozen_string_literal: true

# Surveys the images inside published posts' HTML, from the database alone (no
# network): how many are ActiveStorage originals served at full size, their
# formats and weights, inline data: images, and external hotlinks.
#
#   bin/rails runner .claude/skills/perf-audit/scripts/content_images.rb
#
# Post pages serve each content image as its original upload, so these are the
# bytes a reader downloads. The local database may be older than production's.

HEAVY = 300 * 1024

Rails.application.reload_routes_unless_loaded

rows = []
inline = []
external = Hash.new(0)

Comfy::Blog::Post.published.find_each do |post|
  html = post.content_cache.to_s
  Nokogiri::HTML.fragment(html).css("img").each_with_index do |img, index|
    src = img["src"].to_s
    if src.start_with?("data:")
      inline << [post, src.bytesize]
    elsif Comfy::Blog::Post.active_storage_url?(src)
      blob_id = Comfy::Blog::Post.blob_id_from_src(src: src) rescue nil
      blob = blob_id && ActiveStorage::Blob.find_by(id: blob_id)
      rows << [post, index.zero?, blob, img["width"].present? && img["height"].present?, img["loading"]] if blob
    else
      external[(URI.parse(src).host rescue "?") || "relative"] += 1
    end
  end
end

kb = ->(bytes) { format("%.0f KB", bytes / 1024.0) }
blobs = rows.map { _1[2] }
puts "ActiveStorage images in published posts: #{rows.size} (#{kb.(blobs.sum(&:byte_size))} in all)"
blobs.group_by(&:content_type).sort_by { -_2.size }.each do |type, list|
  sizes = list.map(&:byte_size).sort
  puts format("  %-12s %4d  median %7s  max %8s  over 300 KB: %d", type.sub("image/", ""), list.size,
              kb.(sizes[sizes.size / 2]), kb.(sizes.last), sizes.count { _1 > HEAVY })
end
first = rows.select { _1[1] }
puts "First image in each post (shown at the top of its page): #{first.size}, " \
     "#{first.count { _1[2].byte_size > HEAVY }} over 300 KB"
puts "Content images with width+height: #{rows.count { _1[3] }} of #{rows.size}; " \
     "with loading=lazy: #{rows.count { _1[4] == "lazy" }}"

puts "\nHeaviest content images:"
rows.sort_by { -_1[2].byte_size }.first(10).each do |post, is_first, blob, *|
  puts format("  %8s  %-10s %s  %s", kb.(blob.byte_size), blob.content_type.sub("image/", ""),
              is_first ? "first" : "     ", post.url(relative: true).truncate(80))
end

if inline.any?
  puts "\nInline data: images (in the HTML itself, and in every card that shows the post):"
  inline.each { |post, bytes| puts format("  %8s  %s", kb.(bytes), post.url(relative: true)) }
end

puts "\nExternal image hosts: #{external.sort_by { -_2 }.map { "#{_1} ×#{_2}" }.join(", ")}" if external.any?
