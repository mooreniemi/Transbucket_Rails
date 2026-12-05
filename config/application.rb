require File.expand_path('../boot', __FILE__)

require 'rails/all'
require 'sprockets/railtie'

# https://github.com/elastic/elasticsearch-rails/tree/master/elasticsearch-rails#activesupport-instrumentation
require 'elasticsearch/rails/instrumentation'

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Transbucket
  class Application < Rails::Application
    # AdSense ads render only in production (see ApplicationHelper#ads_enabled?).
    config.x.show_ads = Rails.env.production?
    # One ad slot goes before roughly 1 in this many feed cards. Specs set it to
    # 1 so every card has one.
    config.x.feed_ad_odds = 15
    # Google's ad script. Specs point this at a stand-in so they never call Google.
    config.x.ad_script_src = 'https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js'

    # Rack::Attack (config/initializers/rack_attack.rb) only logs what it would
    # slow down until this is on; set RACK_ATTACK_ENFORCE=true to start answering
    # 429. Specs switch it on per example.
    config.x.rack_attack_enforce = ENV['RACK_ATTACK_ENFORCE'] == 'true'
    config.x.content_event_store_ips = ENV['CONTENT_EVENT_STORE_IPS'] == 'true'

    # Raw IP addresses of anonymous visitors are stored encrypted (ContentEvent).
    # Without these keys no address is stored at all. Generate each with
    # `bin/rails db:encryption:init`.
    config.active_record.encryption.primary_key = ENV['AR_ENCRYPTION_PRIMARY_KEY']
    config.active_record.encryption.deterministic_key = ENV['AR_ENCRYPTION_DETERMINISTIC_KEY']
    config.active_record.encryption.key_derivation_salt = ENV['AR_ENCRYPTION_KEY_DERIVATION_SALT']

    config.action_controller.page_cache_directory = "#{Rails.root}/public/page_cache"

    # Settings in config/environments/* take precedence over those specified here.
    # Application configuration should go into files in config/initializers
    # -- all .rb files in that directory are automatically loaded.

    # Set Time.zone default to the specified zone and make Active Record auto-convert to this zone.
    # Run "rake -D time" for a list of tasks for finding time zone names. Default is UTC.
    # config.time_zone = 'Central Time (US & Canada)'

    # The default locale is :en and all translations from config/locales/*.rb,yml are auto loaded.
    # config.i18n.load_path += Dir[Rails.root.join('my', 'locales', '*.{rb,yml}').to_s]
    config.i18n.default_locale = :en
    config.i18n.fallbacks = true
    config.active_support.cache_format_version = 7.1
    # Set the signing key before Rails initializes, preserving the existing
    # production/test values without consulting deprecated secrets.yml.
    config.secret_key_base = ENV['SECRET_KEY_BASE'] if ENV['SECRET_KEY_BASE'].present?
    config.secret_key_base = 'f607f528104f0200b0df7d08c353cc4458d1d943b066e25d0c922fbc786f47a8dcb33ccb9ebfaef7454b664bfbe5831e76dc3c8dbb7964b7c68edbff2d5fe813' if ENV['RAILS_ENV'] == 'test'
    # Rails' ruby schema dumper can't represent expression indexes (the
    # lower(username)/lower(email) functional indexes the login-lookup fix
    # depends on), so a plain `rake db:migrate` silently drops them from
    # schema.rb -- bit us twice in one night. structure.sql is generated via
    # pg_dump instead, which captures the database at the SQL level and
    # doesn't have this gap.
    config.active_record.schema_format = :sql

    # necessary for using bower-rails!
    config.assets.paths = config.assets.paths + [
      Rails.root.join('vendor', 'assets', 'bower_components'),
      Rails.root.join('vendor', 'assets', 'bower_components', 'jquery-ui', 'themes', 'smoothness', 'images'),
      Rails.root.join('vendor', 'assets', 'bower_components', 'tinymce', 'skins', 'lightgray', 'img'),
      Rails.root.join('vendor', 'assets', 'bower_components', 'tinymce', 'skins', 'lightgray', 'fonts')
    ]
    config.assets.precompile << 'tinymce/langs/*.js'

    config.generators do |g|
      g.test_framework :rspec,
        :fixtures => false,
        :view_specs => false,
        :helper_specs => false,
        :routing_specs => false,
        :controller_specs => true,
        :request_specs => true
    end
  end
end
