# Run from the reviewed checkout with DATABASE_URL supplied only in the shell.
# Load Active Record, not the app's new recording callbacks, so the additive
# schema can be installed before deploying the new code.
require 'bundler/setup'
require 'active_record'

ActiveRecord::Base.establish_connection(ENV.fetch('DATABASE_URL'))
connection = ActiveRecord::Base.connection
%w[20261028000000_add_request_details_to_content_events 20261205010000_create_suspicious_activities].each do |file|
  version = file.split('_', 2).first
  next if connection.select_value("SELECT 1 FROM schema_migrations WHERE version='#{version}'")

  require File.expand_path("../db/migrate/#{file}", __dir__)
  migration = file.split('_', 2).last.camelize.constantize.new
  connection.transaction do
    connection.execute("SET LOCAL lock_timeout='5s'")
    connection.execute("SET LOCAL statement_timeout='60s'")
    migration.migrate(:up)
    connection.execute("INSERT INTO schema_migrations(version) VALUES ('#{version}')")
  end
end
puts 'Activity observation schema prepared; application code has not been deployed.'
