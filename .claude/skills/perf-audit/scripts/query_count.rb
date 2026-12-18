# frozen_string_literal: true

# Renders public pages in-process, without a server, and reports per page:
# status, wall time, view and DB time, SQL query count, and repeated query
# shapes (likely N+1s) with the app line that ran them.
#
#   bin/rails runner .claude/skills/perf-audit/scripts/query_count.rb            # default pages
#   bin/rails runner .claude/skills/perf-audit/scripts/query_count.rb / /blog    # chosen paths
#   VERBOSE=1 bin/rails runner .claude/skills/perf-audit/scripts/query_count.rb  # every repeat
#
# Runs in development. "dev ms" includes ~150 ms per request of Rails's dev-only
# file watcher, so read "view", "db" and "sql" for app cost, compare runs with
# each other, and take real response times from live_pages.sh instead.

REPEAT_THRESHOLD = 3 # a query shape run this often on one page is reported
RUNS = 3             # timed runs per page, after one warm-up

Rack::MiniProfiler.config.enabled = false if defined?(Rack::MiniProfiler)
Rails.application.reload_routes_unless_loaded # Post#url's "/blog" prefix comes from drawing routes

def default_paths
  posts = Comfy::Blog::Post.published.order(published_at: :desc)
  latest = posts.where.not(id: Comfy::Blog::Post.work).first
  latest_work = posts.work.first
  [
    "/", "/blog", "/blog?page=5", "/blog?category=Advice", "/blog?q=love",
    latest&.url(relative: true),
    "/reviews", "/reviews?type=advice",
    "/the-sex-commandos-thwart-the-third-vaginal-apocalypse",
    "/the-sex-commandos-thwart-the-third-vaginal-apocalypse/part-one-the-knights-of-raw-phwoar",
    "/about", "/press", "/faq", "/landing",
    "/work", latest_work&.url(relative: true)
  ].compact
end

def shape(sql)
  sql.gsub(/\$\d+/, "?").gsub(/'(?:[^']|'')*'/, "?").gsub(/\b\d+\b/, "?")
     .gsub(/\((?:\?,\s*)+\?\)/, "(…)").squish
end

def app_line
  Rails.backtrace_cleaner.clean(caller).find { !_1.include?("perf-audit") } || "(framework)"
end

def measure(session, path)
  queries = []
  action = {}
  on_sql = lambda do |_name, start, finish, _id, payload|
    next if payload[:name] == "SCHEMA" || payload[:name] == "TRANSACTION"

    cached = payload[:cached] || payload[:name] == "CACHE"
    queries << { shape: shape(payload[:sql]), cached: cached, line: (cached ? nil : app_line),
                 ms: (finish - start) * 1000 }
  end
  on_action = ->(*, payload) { action = payload }

  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  ActiveSupport::Notifications.subscribed(on_sql, "sql.active_record") do
    ActiveSupport::Notifications.subscribed(on_action, "process_action.action_controller") do
      session.get(path)
    end
  end
  wall = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000

  { status: session.response.status, wall: wall, view: action[:view_runtime].to_f,
    db: action[:db_runtime].to_f, queries: queries, bytes: session.response.body.bytesize }
end

session = ActionDispatch::Integration::Session.new(Rails.application)
session.host! "localhost:3000"

paths = ARGV.presence || default_paths
median = ->(values) { values.sort[values.size / 2] }

puts format("%-58s %4s %7s %7s %7s %5s %5s %7s", "path", "code", "dev ms", "view", "db", "sql", "cache", "html KB")
reports = paths.map do |path|
  measure(session, path) # warm-up: first render compiles templates
  runs = Array.new(RUNS) { measure(session, path) }
  last = runs.last
  live = last[:queries].reject { _1[:cached] }
  puts format("%-58s %4d %7.0f %7.0f %7.0f %5d %5d %7.1f", path.truncate(58), last[:status],
              median.(runs.map { _1[:wall] }), median.(runs.map { _1[:view] }),
              median.(runs.map { _1[:db] }), live.size, last[:queries].size - live.size, last[:bytes] / 1024.0)
  [path, live]
end

puts "\nRepeated query shapes (#{REPEAT_THRESHOLD}+ on one page; likely N+1s):"
found = false
reports.each do |path, live|
  repeats = live.group_by { _1[:shape] }.select { |_, runs| runs.size >= REPEAT_THRESHOLD }
               .sort_by { |_, runs| -runs.size }
  repeats = repeats.first(3) unless ENV["VERBOSE"]
  repeats.each do |sql, runs|
    found = true
    lines = runs.map { _1[:line] }.tally.max_by(&:last).first
    puts format("  %-28s %3d× %s\n  %-28s      at %s", path.truncate(28), runs.size, sql.truncate(150), "", lines)
  end
end
puts "  none" unless found

puts "\nSlowest query shapes (total ms on one page, from the last run):"
slow = reports.flat_map do |path, live|
  live.group_by { _1[:shape] }.map { |sql, runs| [path, sql, runs.sum { _1[:ms] }, runs.size, runs.first[:line]] }
end
slow.sort_by { -_3 }.first(ENV["VERBOSE"] ? 15 : 6).each do |path, sql, ms, count, line|
  puts format("  %-28s %6.1f ms %3d× %s\n  %-28s                at %s", path.truncate(28), ms, count, sql.truncate(140), "", line)
end
