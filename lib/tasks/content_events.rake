namespace :content_events do
  desc 'Clear request metadata after 30 days and activity flags after 90 days; schedule daily'
  task prune_observation_data: :environment do
    ContentEvent.where('occurred_at < ?', 30.days.ago).
      where('user_agent IS NOT NULL OR accept_language IS NOT NULL OR referrer_host IS NOT NULL OR ip_address IS NOT NULL').
      in_batches(of: 1000).update_all(user_agent: nil, accept_language: nil, referrer_host: nil, ip_address: nil)
    SuspiciousActivity.where('created_at < ?', 90.days.ago).in_batches(of: 1000).delete_all
    puts 'Expired request metadata and activity flags cleared; content events preserved.'
  end

  desc 'Anonymous traffic by day and user agent, to spot crawlers: rake content_events:traffic_report[days]'
  task :traffic_report, [:days] => :environment do |_task, args|
    days = (args[:days] || 14).to_i
    since = days.days.ago
    anonymous = ContentEvent.where('occurred_at >= ?', since).where(user_id: nil)

    puts "Anonymous events per day, last #{days} days (visitors = distinct cookies, networks = distinct daily network hashes)"
    anonymous.group("occurred_at::date").order("occurred_at::date").pluck(Arel.sql("occurred_at::date"), Arel.sql("count(*)"), Arel.sql("count(distinct visitor_hash)"), Arel.sql("count(distinct network_hash)")).each do |day, events, visitors, networks|
      puts format('  %-10s %8d events %8d visitors %8d networks', day, events, visitors, networks)
    end

    puts "\nTop user agents (events, visitors, share saying webdriver):"
    rows = anonymous.where.not(user_agent: nil).group(:user_agent).order(Arel.sql('count(*) desc')).limit(15)
      .pluck(:user_agent, Arel.sql('count(*)'), Arel.sql('count(distinct visitor_hash)'), Arel.sql("count(*) filter (where client_context->>'webdriver' = 'yes')"))
    puts '  (none recorded yet)' if rows.empty?
    rows.each { |agent, events, visitors, webdriver| puts format('  %8d %8d %5.0f%%  %s', events, visitors, 100.0 * webdriver / events, agent.first(110)) }

    puts "\nBusiest addresses (needs encryption keys; events, distinct pages):"
    if ContentEvent.ip_address_storable?
      anonymous.where.not(ip_address: nil).group(:ip_address).order(Arel.sql('count(*) desc')).limit(10).pluck(:ip_address, Arel.sql('count(*)'), Arel.sql('count(distinct (content_type, content_id))')).each do |ip, events, pages|
        puts format('  %8d %8d  %s', events, pages, ip)
      end
    else
      puts '  encryption keys are not set here'
    end
  end

  desc 'Everything one address did: rake content_events:lookup_ip[203.0.113.8,days]'
  task :lookup_ip, [:ip, :days] => :environment do |_task, args|
    abort 'usage: rake content_events:lookup_ip[ADDRESS,DAYS]' if args[:ip].blank?
    abort 'encryption keys are not set here' unless ContentEvent.ip_address_storable?

    events = ContentEvent.where(ip_address: args[:ip]).where('occurred_at >= ?', (args[:days] || 30).to_i.days.ago)
    puts "#{events.count} events from #{args[:ip]}"
    events.group("occurred_at::date", :user_agent).order(Arel.sql('1')).pluck(Arel.sql("occurred_at::date"), :user_agent, Arel.sql('count(*)'), Arel.sql('count(distinct visitor_hash)')).each do |day, agent, count, visitors|
      puts format('  %-10s %6d events %4d visitors  %s', day, count, visitors, agent.to_s.first(100))
    end
  end

  desc 'Forget stored IP addresses older than RETAIN_DAYS (default 30): rake content_events:purge_ip_addresses[days]'
  task :purge_ip_addresses, [:days] => :environment do |_task, args|
    cutoff = (args[:days] || 30).to_i.days.ago
    purged = ContentEvent.where('occurred_at < ?', cutoff).where.not(ip_address: nil).in_batches(of: 5_000).update_all(ip_address: nil)
    puts "Cleared #{purged} IP addresses recorded before #{cutoff.to_date}"
  end
end
