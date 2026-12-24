# frozen_string_literal: true

# Latency of the main session operations with the Redis store, by the number of keys in the Redis database,
# for sessions without a namespace and with one. Results of a run are at the bottom of the file.
#
#   redis-server --port 6379 --save ""            # a throwaway Redis
#   bundle exec ruby -Ilib benchmark/sessions.rb  # -Ilib measures the code of this checkout
#
# Settings (env):
#   REDIS_URL   an empty Redis database, flushed at the end (default redis://127.0.0.1:6379/15)
#   DB_SIZES    numbers of keys in the database to measure at (default 0,10000,100000)
#   RUNS        measured runs per operation (default 50)
#   SCAN_COUNT  the scan_count option of the Redis store (default 1000)

require "jwt_sessions"

REDIS_URL = ENV.fetch("REDIS_URL", "redis://127.0.0.1:6379/15")
DB_SIZES = ENV.fetch("DB_SIZES", "0,10000,100000").split(",").map { |size| Integer(size) }.sort
RUNS = Integer(ENV.fetch("RUNS", "50"))
SCAN_COUNT = Integer(ENV.fetch("SCAN_COUNT", "1000"))
WARMUP_RUNS = 5
NAMESPACES = [nil, "account-1"].freeze # without a namespace, and with one

abort "RUNS must be positive" unless RUNS.positive?

JWTSessions.signing_key = "benchmark-signing-key-of-at-least-32-bytes"
JWTSessions.token_store = :redis, { redis_url: REDIS_URL, scan_count: SCAN_COUNT }

# A controller on a stub request, the way a Rails or Sinatra app uses the authorization helpers
class Controller
  include JWTSessions::Authorization

  def initialize(namespace:, headers: {}, cookies: {})
    @namespace = namespace
    @headers = headers
    @cookies = cookies
  end

  def request_headers
    @headers
  end

  def request_cookies
    @cookies
  end

  def request_method
    "POST"
  end

  def access
    authorize_access_request!
  end

  def refresh
    authorize_refresh_request!
    # the payload of the new access token, as `access_payload` in the README refresh controller
    JWTSessions::Session.new(payload: { "user_id" => 1 }, namespace: @namespace).refresh(found_token)
  end

  def refresh_by_access_header
    authorize_refresh_by_access_header!
    refresh_by_access_session.refresh_by_access_payload
  end

  def refresh_by_access_cookie
    authorize_refresh_by_access_cookie!
    refresh_by_access_session.refresh_by_access_payload
  end

  private

  def refresh_by_access_session
    JWTSessions::Session.new(payload: claimless_payload, refresh_by_access_allowed: true, namespace: @namespace)
  end
end

def login(namespace, **options)
  session_options = { payload: { "user_id" => 1 }, namespace: namespace, refresh_by_access_allowed: true }
  JWTSessions::Session.new(**session_options, **options).login
end

def header(token_type, token)
  { JWTSessions.header_by(token_type) => "Bearer #{token}" }
end

# setup: creates the session for one run (not measured); run: the measured operation
Operation = Struct.new(:name, :setup, :run, keyword_init: true)

OPERATIONS = [
  Operation.new(
    name: "login",
    setup: ->(_namespace) {},
    run: ->(namespace, _tokens) { login(namespace) }
  ),
  Operation.new(
    name: "access request",
    setup: ->(namespace) { login(namespace) },
    run: lambda { |namespace, tokens|
      Controller.new(namespace: namespace, headers: header(:access, tokens[:access])).access
    }
  ),
  Operation.new(
    name: "refresh",
    setup: ->(namespace) { login(namespace) },
    run: lambda { |namespace, tokens|
      Controller.new(namespace: namespace, headers: header(:refresh, tokens[:refresh])).refresh
    }
  ),
  Operation.new(
    name: "refresh by access (header)",
    setup: ->(namespace) { login(namespace, access_exp: -60) },
    run: lambda { |namespace, tokens|
      Controller.new(namespace: namespace, headers: header(:access, tokens[:access])).refresh_by_access_header
    }
  ),
  Operation.new(
    name: "refresh by access (cookie)",
    setup: ->(namespace) { login(namespace, access_exp: -60) },
    run: lambda { |namespace, tokens|
      Controller.new(
        namespace: namespace,
        cookies: { JWTSessions.cookie_by(:access) => tokens[:access] },
        headers: { JWTSessions.csrf_header => tokens[:csrf] }
      ).refresh_by_access_cookie
    }
  )
].freeze

def elapsed_ms
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  yield
  (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000
end

# Milliseconds of each measured run, sorted
def measure(operation, namespace)
  WARMUP_RUNS.times { operation.run.call(namespace, operation.setup.call(namespace)) }

  Array.new(RUNS) do
    tokens = operation.setup.call(namespace)
    elapsed_ms { operation.run.call(namespace, tokens) }
  end.sort
end

def percentile(sorted, fraction)
  sorted[((sorted.size - 1) * fraction).round]
end

# Adds keys unrelated to the sessions until the database holds `size` keys
def fill_database(redis, size)
  missing = size - redis.call("DBSIZE")
  (0...missing).each_slice(10_000) do |slice|
    redis.pipelined { |pipeline| slice.each { |i| pipeline.call("SET", "benchmark_filler_#{size}_#{i}", "x") } }
  end
end

redis = RedisClient.new(url: REDIS_URL)
abort "#{REDIS_URL} is not empty, use an empty database" unless redis.call("DBSIZE").zero?

begin
  puts "jwt_sessions #{JWTSessions::VERSION}, Ruby #{RUBY_VERSION}, scan_count #{SCAN_COUNT}, #{RUNS} runs, times in ms"
  puts format("%-28s %-10s %10s %10s %10s", "operation", "namespace", "keys", "median", "p90")

  DB_SIZES.each do |size|
    fill_database(redis, size)
    puts

    NAMESPACES.each do |namespace|
      OPERATIONS.each do |operation|
        times = measure(operation, namespace)
        puts format(
          "%-28s %-10s %10d %10.1f %10.1f",
          operation.name, namespace || "-", size, percentile(times, 0.5), percentile(times, 0.9)
        )
      end
    end
  end
ensure
  redis.call("FLUSHDB")
end

# Results (December 24, 2026): jwt_sessions 3.5.0, Ruby 4.0.1, Redis 7.2.5 on localhost, Apple M1 Pro,
# default settings (scan_count 1000, 50 runs). Times in ms. Absolute times vary between runs on the same machine,
# compare the rows of one run.
#
#   operation                    namespace        keys     median        p90
#
#   login                        -                   0        0.2        0.3
#   access request               -                   0        0.1        0.2
#   refresh                      -                   0        0.4        0.5
#   refresh by access (header)   -                   0        0.4        0.5
#   refresh by access (cookie)   -                   0        0.4        0.5
#   login                        account-1           0        0.2        0.2
#   access request               account-1           0        0.1        0.1
#   refresh                      account-1           0        0.6        0.7
#   refresh by access (header)   account-1           0        0.6        0.7
#   refresh by access (cookie)   account-1           0        0.7        0.7
#
#   login                        -               10000        0.1        0.2
#   access request               -               10000        0.1        0.1
#   refresh                      -               10000        0.4        0.9
#   refresh by access (header)   -               10000        0.4        0.5
#   refresh by access (cookie)   -               10000        0.4        0.5
#   login                        account-1       10000        0.1        0.2
#   access request               account-1       10000        0.1        0.1
#   refresh                      account-1       10000        1.1        1.7
#   refresh by access (header)   account-1       10000        1.2        1.8
#   refresh by access (cookie)   account-1       10000        1.2        1.5
#
#   login                        -              100000        0.3        0.4
#   access request               -              100000        0.1        0.1
#   refresh                      -              100000        0.4        0.5
#   refresh by access (header)   -              100000        0.4        0.5
#   refresh by access (cookie)   -              100000        0.4        0.5
#   login                        account-1      100000        0.2        0.2
#   access request               account-1      100000        0.1        0.1
#   refresh                      account-1      100000        8.3       14.0
#   refresh by access (header)   account-1      100000        7.1       14.0
#   refresh by access (cookie)   account-1      100000        8.3       14.1
