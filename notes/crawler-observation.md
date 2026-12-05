# Crawler and account activity observation

The admin shield menu links to **Possible scraping activity**. Only admins can
view or mark flags reviewed. The screen shows account username/ID, reason,
threshold crossing, UTC window, controller/action and the unverified user agent.
Reviewing records the admin and time; it never changes account permissions.

Initial account signals are more than 40 surgeon-detail requests/minute,
more than 240 page requests/minute, and a declared crawler/headless user agent
or browser webdriver signal. These are review candidates, not confirmed bots.
An account may be automated, shared, or legitimately used very quickly. Do not
ban based solely on these signals. Thresholds need calibration from live data.

All account observation is server-side where possible, including clients that
never send JavaScript events. Webdriver is an additional, untrusted client hint.
Flags are stored only on a threshold crossing (one account/rule/window), rather
than storing every request. Ordinary request counters use a bounded in-process
cache shared with Rack::Attack; they reset on restart and are not aggregated
across web processes. Distributed or deliberately slow scraping can evade them.
The admin list covers the newest 100 account/reason groups in 30 days, using
the latest evidence for each. Automation declarations generate at most one
flag per account per day. Marking a group reviewed covers evidence up to the
displayed row and preserves earlier reviewers and any newer evidence.

Anonymous request-rate signals and crawler declarations go to existing app
logs, rate-limited per network and agent. The log uses a daily HMAC network
identifier compatible with content_events.network_hash, not the raw address.
It logs controller requests without relying on JavaScript. User-agent names
are claims, never verified crawler identities. Google and similar crawlers
require separate address verification before treating them as trusted.

The existing content-event recorder now stores bounded request headers and
the referrer host (no path/query), plus the browser webdriver hint. Optional
anonymous IP storage from the earlier branch remains disabled unless
CONTENT_EVENT_STORE_IPS=true and all three AR_ENCRYPTION_* environment keys
are deliberately configured. This deployment
does not create encryption keys or enable address storage. Existing report,
lookup and purge tasks support that optional feature; retaining encrypted raw
addresses would require explicitly deciding retention and scheduling the purge.

RACK_ATTACK_ENFORCE defaults to false: global/network rate rules only observe.
Do not enable it as part of deployment. Account flags never enforce regardless
of that setting. No additional paid monitoring or services are needed.

Schedule `rake content_events:prune_observation_data` daily to clear request
metadata after 30 days and flags after 90 days. Original activity events remain.
The privacy page's logs section now discloses that security evidence can be
associated with a signed-in account. Request metadata retention only becomes
operational once the daily cleanup task is scheduled and verified.

Deploy the additive migrations before code starts recording the new fields:
run `bundle exec ruby script/prepare_activity_schema.rb` from the reviewed
checkout with the target DATABASE_URL supplied only in the environment. This
does not load the application, limits lock waits, and records each migration
transactionally. It is deliberately separate from pushing the new app code.
Re-run the repository's exact-commit CI and authenticated staging smoke gates
before production. Verify admin authorization, normal sign-in, and a synthetic
staging flag. Leave actual production traffic untouched during tests.
