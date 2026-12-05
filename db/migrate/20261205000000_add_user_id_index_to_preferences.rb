class AddUserIdIndexToPreferences < ActiveRecord::Migration[4.2]
  disable_ddl_transaction!

  # User#preferences looks up one row by user_id on signed-in requests.
  # Build without blocking normal preference reads and writes.
  def up
    execute "CREATE INDEX CONCURRENTLY IF NOT EXISTS index_preferences_on_user_id ON preferences (user_id)"
  end

  def down
    execute "DROP INDEX CONCURRENTLY IF EXISTS index_preferences_on_user_id"
  end
end
