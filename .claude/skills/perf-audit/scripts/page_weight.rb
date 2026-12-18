#!/usr/bin/env ruby
# frozen_string_literal: true

# Weighs everything a browser downloads for a page: the HTML, render-blocking
# CSS and JS in <head>, fonts, and images split into eager (loaded at once) and
# lazy (loaded on scroll). Read-only GETs through curl; no gems needed.
#
#   ruby .claude/skills/perf-audit/scripts/page_weight.rb                       # home, /blog, newest post
#   ruby .claude/skills/perf-audit/scripts/page_weight.rb https://mikeyclarke.co.nz/reviews
#   VERBOSE=1 ruby .claude/skills/perf-audit/scripts/page_weight.rb URL         # every resource
#
# Font files: counts the latin files of every family the page's CSS names in a
# font-family rule, an upper bound (it includes the optional reading-settings
# fonts). browser_metrics.rb lists the faces a browser really downloads.

require "open3"
require "uri"

BASE = ENV.fetch("BASE", "https://mikeyclarke.co.nz")
CHROME_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 " \
            "(KHTML, like Gecko) Chrome/131.0 Safari/537.36"
BIG_IMAGE = 200 * 1024
THREADS = 8

Resource = Struct.new(:url, :kind, :eager, :blocking, :code, :bytes, :type, :ms, :cache, keyword_init: true)

def curl(url, accept: "*/*")
  out, = Open3.capture2("curl", "-s", "-L", "--max-time", "30", "-A", CHROME_UA, "-H", "Accept-Encoding: gzip, br",
                        "-H", "Accept: #{accept}", "-D", "-", "-o", "/dev/null",
                        "-w", "\n%{http_code} %{size_download} %{time_total} %{content_type}", url)
  status_line = out.lines.last.to_s.split(" ", 4)
  final_headers = out.split(/\r?\n\r?\n(?=HTTP\/)/).last.to_s
  cache = final_headers[/^cache-control:\s*(.+)$/i, 1].to_s.strip
  { code: status_line[0].to_i, bytes: status_line[1].to_i, ms: (status_line[2].to_f * 1000).round,
    type: status_line[3].to_s.strip.split(";").first.to_s, cache: cache }
end

def body(url)
  out, = Open3.capture2("curl", "-s", "-L", "--compressed", "--max-time", "30", "-A", CHROME_UA, url)
  out
end

def absolute(src, page)
  URI.join(page, src.gsub("&amp;", "&")).to_s
rescue URI::Error
  nil
end

def attr(tag, name)
  tag[/\s#{name}\s*=\s*"([^"]*)"/i, 1] || tag[/\s#{name}\s*=\s*'([^']*)'/i, 1]
end

def kb(bytes) = format("%.1f", bytes / 1024.0)

def total(list) = list.sum { |res| res.bytes.to_i }

def host(url) = URI(url).host.to_s.sub(/\Awww\./, "")

def default_urls
  blog = body("#{BASE}/blog")
  post = blog[%r{href="(/blog/\d{4}/\d+/[^"]+)"}, 1]
  ["#{BASE}/", "#{BASE}/blog", post && "#{BASE}#{post}"].compact
end

# Font families the page's CSS names, so @font-face files nothing names aren't counted.
def families_used(css_texts)
  css_texts.flat_map { _1.scan(/font-family\s*:\s*([^;}]+)/i) }.flatten
           .map { _1.gsub(/var\([^)]*\)?/, "") }
           .flat_map { _1.split(",") }.map { _1.strip.delete("'\"").downcase }.reject(&:empty?).uniq
end

def font_files(css, used)
  css.scan(/\/\*\s*([\w-]+)\s*\*\/\s*@font-face\s*\{([^}]*)\}/m).filter_map do |subset, rule|
    family = rule[/font-family:\s*'?"?([^;'"]+)/, 1].to_s.downcase
    next unless subset == "latin" && used.include?(family)

    rule[/url\(([^)]+\.woff2)\)/, 1]
  end.uniq
end

def weigh(page)
  html = body(page)
  html_wire = curl(page, accept: "text/html")
  head = html[%r{<head.*?</head>}m].to_s
  resources = []

  head.scan(/<link[^>]+>/i).each do |tag|
    next unless attr(tag, "rel").to_s.split.include?("stylesheet")

    url = absolute(attr(tag, "href"), page) or next
    resources << Resource.new(url: url, kind: :css, eager: true, blocking: true)
  end
  html.scan(/<script[^>]+src=[^>]*>/i).each do |tag|
    url = absolute(attr(tag, "src"), page) or next
    in_head = head.include?(tag)
    deferred = tag.match?(/\s(async|defer)\b/i) || attr(tag, "type") == "module"
    resources << Resource.new(url: url, kind: :js, eager: true, blocking: in_head && !deferred)
  end

  data_uris = html.scan(/src="data:[^"]*"/).map(&:bytesize)
  imgs = html.scan(/<img[^>]*>/i)
  no_size = imgs.count { attr(_1, "width").nil? || attr(_1, "height").nil? }
  imgs.each do |tag|
    src = attr(tag, "src")
    next if src.nil? || src.start_with?("data:")

    url = absolute(src, page) or next
    resources << Resource.new(url: url, kind: :img, eager: attr(tag, "loading") != "lazy", blocking: false)
  end
  resources.uniq!(&:url)

  # Fonts: the app's own @font-face files plus Google/third-party font CSS.
  css_texts = resources.select { _1.kind == :css }.map { [_1.url, body(_1.url)] }
  used = families_used(css_texts.map(&:last) + [html])
  font_urls = css_texts.flat_map do |url, css|
    files = font_files(css, used)
    files += css.scan(/url\(["']?([^)"']+\.(?:woff2?|otf|ttf))["']?\)/i).flatten.select do |f|
      rule = css[/@font-face\s*\{[^}]*#{Regexp.escape(f)}[^}]*\}/m].to_s
      used.include?(rule[/font-family:\s*['"]?([^;'"]+)/, 1].to_s.downcase)
    end unless css.include?("/* latin */")
    files.filter_map { |file| absolute(file, url) }
  end
  font_urls.uniq.each { resources << Resource.new(url: _1, kind: :font, eager: true, blocking: false) }

  queue = Queue.new
  resources.each { queue << _1 }
  Array.new(THREADS) do
    Thread.new do
      while (res = (queue.pop(true) rescue nil))
        accept = res.kind == :img ? "image/avif,image/webp,image/*,*/*;q=0.8" : "*/*"
        curl(res.url, accept: accept).each { |key, value| res[key] = value }
      end
    end
  end.each(&:join)

  report(page, html, html_wire, resources, data_uris, imgs.size, no_size)
end

def report(page, html, html_wire, resources, data_uris, img_count, no_size)
  puts "\n== #{page}"
  puts "HTML: #{kb(html_wire[:bytes])} KB over the wire, #{kb(html.bytesize)} KB raw, #{html_wire[:ms]} ms" \
       "#{data_uris.any? ? "  !! #{data_uris.size} inline data: image(s), #{kb(data_uris.sum)} KB" : ""}"

  blocking = resources.select(&:blocking)
  puts "Render-blocking in <head> (#{blocking.size}):"
  blocking.each { puts format("  %8s KB %6d ms  %s", kb(_1.bytes.to_i), _1.ms.to_i, _1.url.truncate_url) }

  groups = {
    "CSS" => resources.select { _1.kind == :css }, "JS" => resources.select { _1.kind == :js },
    "Fonts (upper bound)" => resources.select { _1.kind == :font },
    "Images, eager" => resources.select { _1.kind == :img && _1.eager },
    "Images, lazy" => resources.select { _1.kind == :img && !_1.eager }
  }
  puts "Totals over the wire:"
  groups.each { |label, list| puts format("  %-20s %4d files %9s KB", label, list.size, kb(total(list))) }
  first_view = total(groups.except("Images, lazy").values.flatten) + html_wire[:bytes]
  puts format("  %-20s %15s KB   (all lazy images: %s KB more)", "First view", kb(first_view),
              kb(total(groups["Images, lazy"])))

  puts "By host:"
  resources.group_by { host(_1.url) }.sort_by { |_, list| -total(list) }.each do |name, list|
    puts format("  %-36s %4d files %9s KB", name, list.size, kb(total(list)))
  end

  heaviest = resources.sort_by { -_1.bytes.to_i }
  heaviest = heaviest.first(8) unless ENV["VERBOSE"]
  puts "Heaviest:"
  heaviest.each do |res|
    flag = res.kind == :img && res.bytes.to_i > BIG_IMAGE ? " !!" : ""
    puts format("  %8s KB  %-5s %-5s %-11s %-28s %s%s", kb(res.bytes.to_i), res.kind, res.eager ? "eager" : "lazy",
                res.type.sub("image/", "").sub("application/", "").sub("text/", ""), res.cache.to_s.truncate_url(28),
                res.url.truncate_url, flag)
  end

  failed = resources.reject { (200..299).cover?(_1.code.to_i) }
  puts "Failed: #{failed.map { "#{_1.code} #{_1.url.truncate_url}" }.join(", ")}" if failed.any?
  puts "Images without width+height: #{no_size} of #{img_count}" if no_size.positive?
end

class String
  def truncate_url(max = 90) = length > max ? "#{self[0, max - 1]}…" : self
end

urls = ARGV.empty? ? default_urls : ARGV
urls.each { weigh(_1) }
