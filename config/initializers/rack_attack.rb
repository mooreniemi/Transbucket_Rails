# Slows down a client that asks for pages faster than a person could. Every rule
# is two-sided: while Rails.configuration.x.rack_attack_enforce is off (the
# default, set RACK_ATTACK_ENFORCE=true to turn it on) a client over the limit is
# only logged, once per period ("[rack-attack] would throttle ..."), so the rates
# can be checked against real traffic before anyone is turned away.
#
# Counts live in this process's memory, so each web process counts on its own:
# a safety net against one client hammering the site, not exact accounting.
# It does not stop traffic spread over thousands of addresses; that is what the
# user agent / address recorded on content events (rake content_events:traffic_report)
# is for.
require 'openssl'

class Rack::Attack
  PAGE_REQUEST = ->(req) { (req.get? || req.head?) && !req.path.match?(%r{\A/(assets|packs|system|test_files\d*)/}) }
  # A declaration or automation hint, never proof of a crawler's identity.
  AUTOMATION_AGENT = /(?:\b(?!cubot\b)[a-z0-9_-]*bot\b|crawler|spider|HeadlessChrome|python-requests|python-urllib|Scrapy\/|Go-http-client|curl\/|wget\/)/i
  # period is in seconds.
  RULES = {
    # A person reads a handful of surgeon pages a minute, a scraper hundreds.
    'surgeon-pages' => { limit: 40, period: 60, match: ->(req) { req.get? && req.path.match?(%r{/surgeons/[^/]+\z}) } },
    # Everything that renders a page. Assets and the tracking beacons are exempt.
    'pages' => { limit: 240, period: 60, match: PAGE_REQUEST }
  }.freeze

  def self.enforce?
    Rails.configuration.x.rack_attack_enforce
  end

  def self.client_address(request)
    request.env['action_dispatch.remote_ip'].to_s.presence || request.ip
  end

  def self.client_agent(request)
    request.user_agent.to_s.dup.force_encoding('UTF-8').scrub('').delete("\u0000").first(300)
  end

  def self.network_identifier(request)
    OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base,
      "#{Date.current.iso8601}:#{client_address(request)}")
  end

  Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new(size: 16.megabytes)
  Rack::Attack.enabled = false if Rails.env.test? # specs switch it on

  Rack::Attack.safelist('local development') { |req| Rails.env.development? && ['127.0.0.1', '::1'].include?(req.ip) }

  RULES.each do |name, rule|
    Rack::Attack.throttle(name, limit: rule[:limit], period: rule[:period]) { |req| client_address(req) if enforce? && rule[:match].call(req) }
    Rack::Attack.track("#{name}-log", limit: rule[:limit], period: rule[:period]) { |req| client_address(req) if !enforce? && rule[:match].call(req) }
  end

  # Captures declared crawlers and headless/command-line clients even when they
  # never execute JavaScript. One notice per network + agent per minute, using
  # the bounded in-memory cache; no per-request database writes.
  Rack::Attack.track('automation-signal', limit: 0, period: 60) do |req|
    if PAGE_REQUEST.call(req) && client_agent(req).match?(AUTOMATION_AGENT)
      agent = OpenSSL::Digest::SHA256.hexdigest(client_agent(req))
      "#{network_identifier(req)}:#{agent}"
    end
  end

  self.throttled_responder = lambda do |request|
    data = request.env['rack.attack.match_data'] || {}
    retry_after = (data[:period] || 60).to_s
    [429, { 'Content-Type' => 'text/plain', 'Retry-After' => retry_after }, ["Too many requests. Please slow down.\n"]]
  end

  # One log line when a client first goes over a limit, not one per request.
  ActiveSupport::Notifications.subscribe(/\A(throttle|track)\.rack_attack\z/) do |name, _start, _finish, _id, payload|
    request = payload[:request]
    data = request.env['rack.attack.match_data'] || {}
    next unless data[:count] == data[:limit].to_i + 1

    verb = if request.env['rack.attack.matched'] == 'automation-signal'
      'observed'
    else
      name.start_with?('throttle') ? 'throttled' : 'would throttle'
    end
    Rails.logger.warn("[rack-attack] #{verb} #{request.env['rack.attack.matched']} network=#{network_identifier(request)} " \
      "limit=#{data[:limit]}/#{data[:period]}s path=#{request.path.first(200).inspect} ua=#{client_agent(request).first(200).inspect}")
  end
end
