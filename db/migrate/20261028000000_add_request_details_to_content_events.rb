class AddRequestDetailsToContentEvents < ActiveRecord::Migration[4.2]
  # What the request itself said, to tell a crawler from a visitor after the
  # fact. ip_address holds ciphertext (see ContentEvent), and only for anonymous
  # visitors.
  def change
    add_column :content_events, :user_agent, :string, limit: 300
    add_column :content_events, :accept_language, :string, limit: 100
    add_column :content_events, :referrer_host, :string, limit: 100
    add_column :content_events, :ip_address, :string
  end
end
