# frozen_string_literal: true

# Loads pages in headless Chrome and reports what a reader experiences: time to
# first byte, first and largest contentful paint (FCP, LCP, with the LCP element),
# layout shift (CLS), requests and bytes, which fonts were really downloaded,
# and a repeat view showing how many files the browser had to ask for again.
# Fonts come from document.fonts: Chrome leaves Google's font files out of its
# resource timing, and an unused @font-face costs CSS bytes but no download.
#
#   bundle exec ruby .claude/skills/perf-audit/scripts/browser_metrics.rb             # home, /blog, newest post
#   bundle exec ruby .claude/skills/perf-audit/scripts/browser_metrics.rb URL ...
#   THROTTLE=1 bundle exec ruby ...   # Lighthouse's "slow 4G" (150 ms, 1.6 Mbps) and 4× slower CPU
#   PHONE=1 bundle exec ruby ...      # 390×844 viewport instead of 1280×900
#
# Good: LCP under 2.5 s and CLS under 0.1 (Google's Core Web Vitals thresholds).
# Cross-origin files report 0 bytes unless their host sends Timing-Allow-Origin.

require "selenium-webdriver"
require "net/http"

BASE = ENV.fetch("BASE", "https://mikeyclarke.co.nz")

COLLECT = <<~JS
  const done = arguments[arguments.length - 1];
  const out = { lcp: null, lcpEl: null, cls: 0 };
  new PerformanceObserver((list) => {
    const last = list.getEntries().at(-1);
    out.lcp = last.startTime;
    const el = last.element;
    out.lcpEl = el ? `${el.tagName.toLowerCase()}${el.className ? "." + String(el.className).split(" ")[0] : ""} ${last.url || ""}` : last.url;
  }).observe({ type: "largest-contentful-paint", buffered: true });
  new PerformanceObserver((list) => {
    for (const e of list.getEntries()) if (!e.hadRecentInput) out.cls += e.value;
  }).observe({ type: "layout-shift", buffered: true });
  setTimeout(() => {
    const nav = performance.getEntriesByType("navigation")[0];
    out.ttfb = nav.responseStart;
    out.load = nav.loadEventEnd;
    out.html = nav.transferSize;
    out.fcp = (performance.getEntriesByName("first-contentful-paint")[0] || {}).startTime;
    const faces = [...document.fonts];
    out.fontsLoaded = [...new Set(faces.filter((f) => f.status === "loaded").map((f) => `${f.family} ${f.weight}`))];
    const loadedFamilies = new Set(faces.filter((f) => f.status === "loaded").map((f) => f.family));
    out.fontsUnused = [...new Set(faces.map((f) => f.family))].filter((f) => !loadedFamilies.has(f));
    out.resources = performance.getEntriesByType("resource").map((r) =>
      [r.name, r.initiatorType, r.transferSize, r.encodedBodySize, Math.round(r.duration), r.renderBlockingStatus || ""]);
    done(out);
  }, 1500);
JS

def default_urls
  blog = Net::HTTP.get(URI("#{BASE}/blog"))
  post = blog[%r{href="(/blog/\d{4}/\d+/[^"]+)"}, 1]
  ["#{BASE}/", "#{BASE}/blog", post && "#{BASE}#{post}"].compact
end

def driver
  options = Selenium::WebDriver::Chrome::Options.new
  options.add_argument("--headless=new")
  options.add_argument(ENV["PHONE"] ? "--window-size=390,844" : "--window-size=1280,900")
  options.add_argument("--disable-gpu")
  Selenium::WebDriver.for(:chrome, options: options).tap do |chrome|
    chrome.manage.timeouts.page_load = 90
    chrome.manage.timeouts.script_timeout = 30
  end
end

def throttle(chrome)
  return unless ENV["THROTTLE"]

  chrome.execute_cdp("Network.enable")
  chrome.execute_cdp("Network.emulateNetworkConditions", offline: false, latency: 150,
                                                         downloadThroughput: 1.6 * 1024 * 1024 / 8,
                                                         uploadThroughput: 750 * 1024 / 8)
  chrome.execute_cdp("Emulation.setCPUThrottlingRate", rate: 4)
end

def visit(chrome, url)
  chrome.navigate.to(url)
  chrome.execute_async_script(COLLECT)
end

def kb(bytes) = format("%.0f KB", bytes.to_f / 1024)

def ms(value) = value ? format("%d ms", value) : "n/a"

def short(url, max = 80)
  url = url.to_s.sub(%r{\Ahttps?://(www\.)?}, "")
  url.length > max ? "#{url[0, max - 1]}…" : url
end

def report(url, first, repeat)
  own_host = URI(url).host
  resources = first["resources"]
  bytes = first["html"].to_i + resources.sum { _1[2].to_i }
  hidden = resources.count { _1[2].to_i.zero? && URI(_1[0]).host != own_host }
  puts "\n== #{url}"
  puts "TTFB #{ms(first["ttfb"])}  FCP #{ms(first["fcp"])}  LCP #{ms(first["lcp"])}  " \
       "CLS #{format("%.3f", first["cls"])}  load #{ms(first["load"])}"
  puts "LCP element: #{short(first["lcpEl"], 110)}"
  puts "Requests #{resources.size + 1}, #{kb(bytes)} transferred " \
       "(#{hidden} cross-origin files without size info)"
  blocking = resources.select { _1[5] == "blocking" }
  puts "Render-blocking: #{blocking.map { "#{short(_1[0], 50)} (#{_1[4]} ms)" }.join(", ")}" if blocking.any?
  puts "Fonts used (downloaded): #{first["fontsLoaded"].join(", ")}"
  puts "Fonts declared but never downloaded: #{first["fontsUnused"].join(", ")}" if first["fontsUnused"].any?

  by_host = resources.group_by { URI(_1[0]).host }.map { |host, list| [host, list.size, list.sum { |r| r[2].to_i }] }
  puts "By host: #{by_host.sort_by { -_3 }.map { |host, count, size| "#{host} #{count}× #{kb(size)}" }.join(", ")}"

  again = repeat["resources"].select { URI(_1[0]).host == own_host && _1[2].to_i.positive? }
  puts "Repeat view: #{again.size} of #{repeat["resources"].count { URI(_1[0]).host == own_host }} own files " \
       "went back to the server (#{kb(again.sum { _1[2].to_i })}); long-cached files would be 0" \
       "#{again.any? ? ": #{again.first(4).map { short(_1[0], 40) }.join(", ")}#{again.size > 4 ? "…" : ""}" : ""}"
end

chrome = driver
throttle(chrome)
puts "Chrome #{chrome.capabilities.browser_version}, #{ENV["PHONE"] ? "390×844" : "1280×900"}, " \
     "#{ENV["THROTTLE"] ? "slow 4G + 4× CPU" : "unthrottled"}, cold cache per page"
begin
  (ARGV.empty? ? default_urls : ARGV).each do |url|
    chrome.execute_cdp("Network.clearBrowserCache")
    first = visit(chrome, url)
    repeat = visit(chrome, url)
    report(url, first, repeat)
  end
ensure
  chrome.quit
end
