source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use sqlite3 as the database for Active Record
gem "sqlite3", ">= 2.1"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Use Tailwind CSS [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[windows jruby]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[mri windows], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
end

gem "standard", "~> 1.56", groups: [:development, :test], require: false

gem "minitest-spec-rails", "~> 7.4", group: :test

gem "view_component", "~> 4.15"

gem "lookbook", "~> 2.3", group: :development

gem "i18n-tasks", "~> 1.1", groups: [:development, :test]

gem "axe-core-api", "~> 4.13", group: :test
gem "axe-core-capybara", "~> 4.13", group: :test

gem "erb_lint", "~> 0.9.0", groups: [:development, :test], require: false

gem "rails-i18n", "~> 8.1"

gem "pagy", "~> 43.8"

# Keep within the minor version and update deliberately: the position column and
# its unique index rely on how this version moves a record.
gem "positioning", "~> 0.5.0"

# Keep pinned and update deliberately: the Expander's contract tests
# (time zones, clock changes, short months) were checked with this version.
gem "rrule", "= 0.8.0"
# Keep pinned and update deliberately: we use some internals from the gem and
# rely on the protocols as defined in this version.
gem "mcp", "= 1.12.0"
