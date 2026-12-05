# Observation only. Persist evidence at a threshold crossing, not every request.
# Counters are bounded, per-process, and reset on restart. They are not a full
# request history or proof of scraping; account review must consider context.
class AccountActivityObserver
  def self.record(request:, user:, client_context: {})
    return unless user && user.persisted?

    page = request.get? || request.head?
    rules = []
    rules << ['page_rate', 240, 60] if page
    rules << ['surgeon_rate', 40, 60] if page && request.path_parameters[:controller] == 'surgeons' && request.path_parameters[:action] == 'show'
    agent = Rack::Attack.client_agent(request)
    if agent.match?(Rack::Attack::AUTOMATION_AGENT) || client_context['webdriver'] == 'yes'
      rules << ['automation_signal', 0, 86_400]
    end
    now = Time.current
    rules.each do |reason, threshold, period|
      window = Time.at(now.to_i / period * period).utc
      key = "account-observer:#{user.id}:#{reason}:#{window.to_i}"
      cache = Rack::Attack.cache.store
      cache.write(key, 0, expires_in: period * 2, unless_exist: true)
      count = cache.increment(key)
      next unless count == threshold + 1

      SuspiciousActivity.create!(user: user, reason: reason, window_started_at: window,
        observed_count: count, threshold: threshold, period_seconds: period,
        user_agent: agent.encode('UTF-8', invalid: :replace, undef: :replace).delete("\u0000"),
        request_target: "#{request.path_parameters[:controller]}##{request.path_parameters[:action]}".first(100))
    end
  rescue ActiveRecord::RecordNotUnique
    # Another web process already reported this account/rule/window.
    nil
  rescue StandardError => error
    Rails.logger.warn("account activity observation failed: #{error.class}")
    nil
  end
end
