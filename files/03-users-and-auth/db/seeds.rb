# Demo data only in development, and idempotent: running it again leaves the same data as running it once.
# Add records below this guard and keep test/seeds_test.rb green.
return unless Rails.env.development?

{"demo-admin@example.com" => :admin, "demo-user@example.com" => :user}.each do |email, role|
  User.find_or_create_by!(email_address: email) { |user| user.assign_attributes(role:, password: "development-only-password") }
end
