# 1 - Setup

> This chapter generates the application and sets up what the other seventeen chapters rely on: tests, a frontend without Node, components, translations that fail loudly, and `bin/ci`, one command that checks the whole project.

At the end, a user will see only a placeholder home page. What matters is the checks: kept green from the first commit, they cost almost nothing; retrofitted into a large project, they cost a lot.

## What you will have at the end

- A Rails 8.1 application on SQLite with a frontend that needs no Node.
- Tests written in `describe`/`it` style, and system tests that check every page they visit for accessibility (axe).
- Two locales, `en` and `it`, and a test that fails when a key is missing or unused.
- ViewComponent for the interface and Lookbook to browse the components.
- `bin/ci`, which runs the audits, the linters and every test.
- A `VERSION` file that gives the application a version number.

## Before you start

You need the tools listed in [Before you start](../before-you-start.md): Ruby 4.0.10, Git, and Chromium with its driver for the system tests.

## The files for this chapter

Every file this chapter adds or changes is in [`files/01-setup/`](../files/01-setup/), at the same path it has in the application. The text shows the parts that teach something and links to the rest. When in doubt about a file, compare it with the copy there.

This chapter alone is measured against the output of `rails new` instead of against a previous chapter.

---

## 1. Generate the application

Initialize the project with Rails, it will create the application's main directory and initialize Git.

```bash
rails new home-office -d sqlite3 --css=tailwind --skip-jbuilder --skip-rubocop --skip-ci \
  --skip-action-mailbox --skip-action-text --skip-active-storage

cd home-office
```

- `--css=tailwind` installs `tailwindcss-rails`, which runs the Tailwind CLI as a standalone binary, so Node is not needed.
- `--skip-jbuilder` omits JSON templates; the application renders HTML.
- `--skip-rubocop` omits RuboCop; step 2 adds Standard, which is RuboCop with fixed settings.
- `--skip-ci` omits the GitHub Actions workflow. `bin/ci` still exists and runs on your machine; step 9 completes it.
- `--skip-action-mailbox`, `--skip-action-text` and `--skip-active-storage` omit three frameworks the application does not use. They stay installed with Rails, and the line that loads each one is commented out in `config/application.rb`.

Leave the rest as generated, including the Docker, Kamal and Thruster files; they will be used in chapter 17.

Pin the Ruby version with mise:

```toml
# mise.toml
[tools]
ruby = "4.0.10"
```

```bash
mise trust && ruby -v
```

The last command should print `ruby 4.0.10`.

Check that the skeleton boots and its empty test suite runs:

```bash
bin/rails db:prepare && bin/rails db:migrate && bin/rails test && bin/rails runner 'puts Rails.version'
```

Expect zero tests and a version from the 8.1 line, 8.1.4 or newer.

`bin/rails db:migrate` also writes `db/schema.rb`, which `db:prepare` alone does not create here. Even if there are no tables yet, Rails will expect the file to exist at some point when running tests. Better to have it from the start.

Commit the untouched skeleton, so that every later diff shows only your own work:

```bash
git add -A && git commit -m "Generate Rails 8.1 app"
```

From here on, the commit messages are just suggestions, commit how you like and as often as you like; the suggestions mark points where the suite is green.

## 2. Standard and Minitest::Spec

[Standard](https://github.com/standardrb/standard) formats and lints Ruby with no configuration debate.

Minitest::Spec, through [minitest-spec-rails](https://github.com/metaskills/minitest-spec-rails), lets unit tests read as `describe` and `it`, while staying on the Minitest that ships with Rails.

```bash
bundle add standard --version "~> 1.56" --group development,test --require false
bundle add minitest-spec-rails --group test
```

Check that `bundle exec standardrb --version` prints 1.56 or newer. A number such as `1.35.0.1` means you got a placeholder gem.

One line appended to `Rakefile` adds the Rake tasks (`standard`, `standard:fix`):

```ruby
# Rakefile (last line)
require "standard/rake"
```

Standard needs the Ruby version, and it should skip the schema dump, which is generated code:

```yaml
# .standard.yml
ruby_version: 4.0
ignore:
  - "db/*_schema.rb"
```

Write the first spec, so you see the `describe`/`it` style run:

```ruby
# test/models/application_record_test.rb
require "test_helper"

describe ApplicationRecord do
  it "is an abstract class" do
    _(ApplicationRecord).must_be :abstract_class?
  end
end
```

```bash
bin/rails test test/models/application_record_test.rb
```

Expect 1 run, 0 failures. The `_(...)` wrapper gives any value the `must_...` expectations.

> Older tutorials use `value.must_equal x`. Minitest 6 removed that form; see [Before you start](../before-you-start.md#minitest-expectations).

Now let Standard rewrite the generated files in its own style, then run it again to confirm no offenses remain:

```bash
bin/rails standard:fix; bin/rails standard
```

The generated environment files change: `{ host: "localhost" }` becomes `{host: "localhost"}` and `[ :request_id ]` becomes `[:request_id]`. One offense has no automatic fix: change `STDOUT` to `$stdout` by hand in `config/environments/production.rb`.

Commit: `Add Standard and Minitest::Spec`.

## 3. A frontend without Node

Rails 8 serves JavaScript through importmap and Stimulus, with no bundler, and Tailwind builds its CSS with a standalone binary. That leaves a component library on top of Tailwind. We use daisyUI, a Tailwind plugin. Its v5 release is two plain files, so you vendor them with `curl` instead of installing a package:

```bash
cd app/assets/tailwind
curl -sLO https://github.com/saadeghi/daisyui/releases/download/v5.8.0/daisyui.mjs
curl -sLO https://github.com/saadeghi/daisyui/releases/download/v5.8.0/daisyui-theme.mjs
cd -
```

Pinning the version in the URL is deliberate: updating daisyUI is your decision, and `bundle update` will not make it for you.

The two files are long and generated; if you prefer not to wait, copy them from [`files/01-setup/app/assets/tailwind/`](../files/01-setup/app/assets/tailwind/). `daisyui-theme.mjs` stays unused until chapter 2.

Tell Tailwind to load the plugin, right after its own import:

```css
/* app/assets/tailwind/application.css */
@import "tailwindcss";
@plugin "./daisyui.mjs";
```

### The placeholder home page, test first

Start with the test. It fails, because there is no route yet:

```ruby
# test/controllers/home_controller_test.rb
require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  it "serves the placeholder home page" do
    get root_path
    assert_response :success
    assert_select "h1", text: I18n.t("home.show.title")
  end
end
```

Integration tests keep the Rails class (`ActionDispatch::IntegrationTest`) and use `it` inside it; unit tests use `describe`.
The tutorial follows this rule: if Rails gives a class to inherit from, declare a class that inherits from it, otherwise use `describe`.

Then the route, the controller and the view:

```ruby
# config/routes.rb (inside draw)
root "home#show"
```

```ruby
# app/controllers/home_controller.rb
class HomeController < ApplicationController
  def show
  end
end
```

```erb
<%# app/views/home/show.html.erb %>
<h1 class="text-3xl font-bold"><%= t(".title") %></h1>
```

The generated layout already wraps every view in `<main>`, so a view never adds its own; the axe check in step 8 catches a nested one.

The title is a translation, in both languages. Create `config/locales/core/en.yml` and `config/locales/core/it.yml`:

```yaml
# config/locales/core/en.yml
---
en:
  home:
    show:
      title: Home Office
```

The Italian file has the same structure under `it:` and the same two words as its title. `core` is the first of the application's modules. Each module keeps its translations in `config/locales/<module>/<locale>.yml`, and step 5 adds a test that enforces this.

The generated `config/locales/en.yml` ("hello: Hello world") has no Italian twin and does not belong to a module. Delete it now, while it is unmodified: `git rm config/locales/en.yml`.

The leading `---` and the order of the keys are not an accident: step 5 installs i18n-tasks, which expects locale files in that normalized form. The tutorial's files are already normalized. When you add or change labels of your own, run `bundle exec i18n-tasks normalize` (see [Before you start](../before-you-start.md#locale-files-and-i18n-tasks)).

### No remote scripts, ever

Importmap can pin a library to a CDN URL. This application never does: all JavaScript is vendored, so nothing loads from a third-party server at runtime. A test enforces the rule:

```ruby
# test/importmap_test.rb
require "test_helper"

describe "importmap" do
  it "pins only local files" do
    remote = File.readlines(Rails.root.join("config/importmap.rb")).grep(/https?:\/\//)
    _(remote).must_be_empty
  end
end
```

Run it, then break it: add `pin "x", to: "https://cdn.example/x.js"` to `config/importmap.rb`, watch the test fail, and remove the line. A test you have never seen fail cannot be trusted.

Build the CSS and boot the server to see it work:

```bash
bin/rails tailwindcss:build
bin/rails server
```

Open <http://localhost:3000> and look for the heading "Home Office". Stop the server and commit: `Add daisyUI and a placeholder home page`.

## 4. ViewComponent and Lookbook

The interface is built from components: Ruby classes with a template, each tested on its own. [ViewComponent](https://viewcomponent.org) provides them. [Lookbook](https://github.com/lookbook-hq/lookbook), needed only in development, shows each one in the browser in all its variations.

```bash
bundle add view_component
bundle add lookbook --group development
```

Every component inherits from one application class, as models inherit from `ApplicationRecord`:

```ruby
# app/components/application_component.rb
class ApplicationComponent < ViewComponent::Base
end
```

Create the `test/components/` directory, and add a spec:

```ruby
# test/components/application_component_test.rb
require "test_helper"

describe ApplicationComponent do
  it "is the base of every component" do
    _(ApplicationComponent.superclass).must_equal ViewComponent::Base
  end
end
```

Mount Lookbook in development only, at the top of the routes:

```ruby
# config/routes.rb (inside draw)
mount Lookbook::Engine, at: "/lookbook" if Rails.env.development?
```

A test pins the "development only" rule, so that a careless edit cannot expose the component browser:

```ruby
# test/integration/lookbook_test.rb
require "test_helper"

class LookbookTest < ActionDispatch::IntegrationTest
  it "is not mounted in test" do
    get "/lookbook"
    assert_response :not_found
  end
end
```

This test passes as soon as you write it, because the route is already absent in test; it guards a rule and drives no new code. Check Lookbook by hand: with the server running in development, <http://localhost:3000/lookbook> answers, with nothing to show yet.

Commit: `Add ViewComponent and Lookbook`.

## 5. Translations that fail loudly

With two languages from the first view, no text may be hard-coded. The rule holds only if breaking it cannot go unnoticed. Three pieces enforce it:

**[i18n-tasks](https://github.com/glebm/i18n-tasks)** compares the locale files with the code that uses them:

```bash
bundle add i18n-tasks --group development,test
cp "$(bundle exec gem contents i18n-tasks | grep 'templates/config/i18n-tasks.yml')" config/i18n-tasks.yml
```

Edit the copy to match the layout from step 3: `base_locale: en`, `locales: [en, it]`, `data.read` and `data.write` set to the lists below. The template is mostly comments; the result is [`config/i18n-tasks.yml`](../files/01-setup/config/i18n-tasks.yml).

```yaml
# config/i18n-tasks.yml (the relevant lines)
base_locale: en
locales: [en, it]

data:
  read:
    - config/locales/**/%{locale}.yml
  write:
    - config/locales/core/%{locale}.yml
```

Also uncomment `strict` in the `search` section and set it to `false`. Later chapters build some keys when the page is rendered, as in `t("planner.kinds.#{kind}.title")`. With the default, `true`, i18n-tasks does not see them as used and reports them in the unused keys check. With `false` it guesses the usage from the part of the key that is written out.

That gives the rule every key in this tutorial follows:

- A key in a call to `t()` needs nothing more, written out or with one interpolated part.
- A key that the code builds from a variable outside `t()` gets a hint, one per key, on the lines above the code that builds it: `# i18n-tasks-use t("planner.link_kinds.event")`. i18n-tasks reads the hint as a use of the key, and reports the hint if the key is missing.
- Only the keys that Rails looks up by itself, such as the names of models and attributes, go in `ignore_unused`.

Then `bundle exec i18n-tasks normalize` puts the locale files in the form it expects.

Edit Rails' configuration to declare the two locales and make a missing translation an error in development and test:

```ruby
# config/application.rb (inside the Application class)
config.i18n.available_locales = %i[en it]
config.i18n.default_locale = :en
config.i18n.fallbacks = [:en]
```

```ruby
# config/environments/development.rb and config/environments/test.rb
config.i18n.raise_on_missing_translations = true
```

The generated files already contain that line, commented out; remove the `#`. Rails loads everything under `config/locales/**/*.yml` by itself, so there is nothing to add to the load path.

**The layout** declares its language, which screen readers need:

```erb
<%# app/views/layouts/application.html.erb %>
<html lang="<%= I18n.locale %>">
```

Now the tests that keep all of this true:

```ruby
# test/i18n_test.rb
require "test_helper"
require "i18n/tasks"

describe "I18n" do
  let(:i18n) { I18n::Tasks::BaseTask.new }

  it "has no missing keys" do
    _(i18n.missing_keys.leaves.map(&:full_key)).must_be_empty
  end

  it "has no unused keys" do
    _(i18n.unused_keys.leaves.map(&:full_key)).must_be_empty
  end

  it "has normalized locale files" do
    _(i18n.non_normalized_paths).must_be_empty
  end

  it "loads only en and it" do
    _(I18n.available_locales).must_equal %i[en it]
  end

  it "keeps every locale file at config/locales/<module>/<locale>.yml" do
    strays = Dir[Rails.root.join("config/locales/**/*.yml")].reject do |path|
      path.match?(%r{config/locales/[a-z_]+/(en|it)\.yml\z})
    end
    _(strays).must_be_empty
  end

  it "raises on a missing translation in a view" do
    error = _ { ApplicationController.render(inline: "<%= t('nope.never') %>") }.must_raise ActionView::Template::Error
    _(error.message).must_match(/Translation missing/)
  end
end
```

Two details:

- The tests pass `must_be_empty` a list of key names, not the i18n-tasks object, so a failure prints the offending keys.
- A missing translation in a view raises `ActionView::Template::Error`, not `I18n::MissingTranslationData`, because the view wraps the original error; the last test pins that.

The layout test exists because i18n-tasks and Rails could silently disagree about which files count: a stray `config/locales/errors.it.yml` might be loaded by Rails and ignored by i18n-tasks, or the reverse. Forbidding strays keeps the two in agreement.

Run `bin/rails test test/i18n_test.rb test/controllers/home_controller_test.rb`.

Commit: `Set up I18n for en and it`.

## 6. Strict loading by default

With `strict_loading`, Active Record raises when a record loads an association lazily. An N+1 query then shows up as an error on the first request, not as a slow page in production. Turn it on for development and test only; in production, an error is worse than a slow query:

```ruby
# config/environments/development.rb and config/environments/test.rb
config.active_record.strict_loading_by_default = true
```

Code that needs an association must now ask for it with `includes`. This test guards the setting until there are models to trigger it:

```ruby
# test/models/strict_loading_test.rb
require "test_helper"

describe "strict loading" do
  it "is on by default in test, for every lazy load" do
    _(ActiveRecord::Base.strict_loading_by_default).must_equal true
    _(ActiveRecord::Base.strict_loading_mode).must_equal :all
  end
end
```

`:all` is the default mode. The assertion stops anyone from switching to `:n_plus_one_only`, which raises only when it detects a loop.

Commit: `Turn on strict loading in dev and test`.

## 7. Foreign keys in SQLite

SQLite enforces foreign keys only when asked. Rails 8.1 asks, and from chapter 5 the database design depends on it. A test confirms it:

```ruby
# test/db/sqlite_pragmas_test.rb
require "test_helper"

describe "SQLite configuration" do
  let(:connection) { ActiveRecord::Base.connection }

  it "enforces foreign keys" do
    _(connection.select_value("PRAGMA foreign_keys")).must_equal 1
  end

  it "has no foreign key violations" do
    _(connection.select_rows("PRAGMA foreign_key_check")).must_be_empty
  end
end
```

It passes at once. If it ever fails on `foreign_keys`, stop: the adapter is configured differently from what the rest of the tutorial assumes.

Commit: `Test SQLite foreign key pragmas`.

## 8. Accessibility checks in system tests

System tests drive a real browser. With [axe](https://github.com/dequelabs/axe-core-gems), an accessibility engine, added to them, every page a system test visits is also checked for missing labels, poor contrast, wrong landmarks and similar defects. From now on, an accessibility defect fails the test.

```bash
bundle add axe-core-api axe-core-capybara --group test
```

Rails does not generate a base class for system tests, so write one:

```ruby
# test/application_system_test_case.rb
require "test_helper"

# System tests draw pages with the built stylesheet. `bin/rails test` builds it
# only when it runs without a path, so a run of one file could test old CSS.
Rails.application.load_tasks
Rake::Task["tailwindcss:build"].invoke

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  include AxeAssertions

  driven_by :selenium, using: :headless_chrome, screen_size: [1400, 1400]
end
```

The system tests draw the pages with the stylesheet that Tailwind built. `bin/rails test` and `bin/ci` build it before a run of the whole suite, but `bin/rails test:system` and a run of one file do not. A page that uses a class no other file used yet would be drawn without it, and a test of the layout would fail. So the file builds the stylesheet once, when the system tests are loaded and before the tests start. It takes a fraction of a second, and a run of `bin/ci` builds twice.

`AxeAssertions` is our own module:

```ruby
# test/support/axe_assertions.rb
require "axe/api"
require "axe/core"

module AxeAssertions
  # Axe::API::A11yCheck does not load with RubyGems 4 (it passes Gem::Deprecate#deprecate two arguments, not four), so call the core directly.
  def assert_accessible(page = self.page)
    result = Axe::Core.new(page).call(Axe::API::Run.new)
    assert result.passed?, result.failure_message
  end
end
```

The gem's own helper does not load with RubyGems 4, the version that comes with Ruby 4.0, so the module calls the layer beneath it. The comment tells whoever finds the gem fixed that the workaround can go.

Load everything under `test/support/` from the test helper:

```ruby
# test/test_helper.rb (after the require lines)
Dir[Rails.root.join("test/support/**/*.rb")].each { |file| require file }
```

Capybara 3.40.0 and Chrome 158 do not work together. Between two tests, Capybara clears the browser's cookies and local storage with a request that Chrome 158 refuses, and every system test fails in its teardown with `invalid argument: * is not a valid URL` ([Capybara issue 2865](https://github.com/teamcapybara/capybara/issues/2865)). Until a later version of Capybara fixes it, a module sends the same clearing in a form that Chrome accepts:

```ruby
# test/support/chrome_storage_reset.rb
require "capybara/selenium/driver"

# Between two tests, Capybara 3.40.0 clears the browser's cookies and local
# storage with one Chrome DevTools request, Storage.clearDataForOrigin, for the
# origin "*". Chrome 158 refuses that origin ("* is not a valid URL") and every
# system test fails in its teardown:
# https://github.com/teamcapybara/capybara/issues/2865
#
# This module sends the same clearing as two requests that Chrome accepts: all
# the cookies, then the local storage of the application's own server, the only
# origin these tests visit. It applies to Capybara 3.40.0 only. Delete this file
# once a later version of Capybara is installed.
if Gem.loaded_specs["capybara"].version == Gem::Version.new("3.40.0")
  module ChromeStorageReset
    private

    def execute_cdp(cmd, params = {})
      return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

      types = params[:storageTypes].to_s.split(",")
      super("Network.clearBrowserCookies") if types.delete("cookies")
      origin = Capybara.current_session.server&.base_url
      super(cmd, params.merge(origin:, storageTypes: types.join(","))) if origin && types.any?
    end
  end

  Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeStorageReset)
end
```

The module changes only the request that fails, and only on Capybara 3.40.0. Once `bundle update` brings a later version, the guard turns it off, and the file can be deleted. It works with older versions of Chrome too, so keep it whatever version you have.

The first system test:

```ruby
# test/system/home_test.rb
require "application_system_test_case"

class HomeTest < ApplicationSystemTestCase
  it "shows the home page without axe violations" do
    visit root_path
    assert_selector "h1", text: I18n.t("home.show.title")
    assert_accessible
  end
end
```

```bash
bin/rails test:system
```

Break it on purpose, as in step 3: wrap the heading in a `<main>` in `home/show.html.erb`. The test fails, with axe reporting `landmark-main-is-top-level` (a `<main>` inside the layout's `<main>`).

Then undo the change.

Commit: `Add axe to system tests`.

## 9. One command for everything: `bin/ci`

Rails generated `config/ci.rb`, the list of steps that `bin/ci` runs. It already covers setup, the gem audit, the importmap audit, Brakeman (a static security scanner), `bin/rails test` and the seeds. The style checks and the system tests are missing.

[erb_lint](https://github.com/Shopify/erb_lint) lints ERB templates, using Standard's rules for the Ruby inside them:

```bash
bundle add erb_lint --group development,test --require false
```

On Ruby 4.0, erb_lint prints "warning: parser/current is loading parser/ruby33...". It comes from the `parser` gem, which supports syntax only up to Ruby 3.3. It is harmless here: the Ruby in our templates will all be plain.

This version of erb_lint has no `--init` option, so write the configuration by hand:

```yaml
# .erb_lint.yml
---
EnableDefaultLinters: true
linters:
  ErbSafetyLinter:
    enabled: false
  Rubocop:
    enabled: true
    rubocop_config:
      inherit_gem:
        standard: config/base.yml
      # ERB files are fragments: these two layout cops are artifacts of that, not findings
      Layout/InitialIndentation:
        Enabled: false
      Layout/TrailingEmptyLines:
        Enabled: false
```

`ErbSafetyLinter` is switched off: it checks how Ruby values are interpolated into inline JavaScript, and the application has none. The two cops disabled above flag every ERB fragment, falsely, as the comment in the file explains.

Run `bundle exec erb_lint --lint-all` and fix what it reports in the generated templates.

Now complete `config/ci.rb`. Keep the steps Rails generated and add the three missing ones, in this order:

```ruby
# config/ci.rb
CI.run do
  step "Setup", "bin/setup --skip-server"

  step "Security: Gem audit", "bin/bundler-audit"
  step "Security: Importmap vulnerability audit", "bin/importmap audit"
  step "Security: Brakeman code analysis", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"
  step "Style: Standard", "bin/rails standard"
  step "Style: erb_lint", "bundle exec erb_lint --lint-all"
  step "Tests: Rails", "bin/rails test"
  step "Tests: System", "bin/rails test:system"
  step "Tests: Seeds", "env RAILS_ENV=test bin/rails db:seed:replant"
end
```

The file also contains a commented-out GitHub sign-off block, which might be worth keeping.

Now you have a centralized check-everything command:

```bash
bin/ci
```

Every step must pass. Fix failures at their source and never loosen a check to get through. The gem audit needs network access.

Two of these steps depend on the day you run them: `bin/brakeman` fails when a newer Brakeman has been released or when your Ruby version has a known vulnerability, and `bin/bundler-audit` fails when a gem of the application gets a security advisory. Neither means your code is wrong.

For a gem, update the one named in the output, for example with `bundle update brakeman`, run `bin/ci` again, and commit the new `Gemfile.lock` on its own: `Update Brakeman`.

For Ruby, install the fixed version and write it in `mise.toml`, `.ruby-version` and the `ARG RUBY_VERSION` line of the `Dockerfile`. Run `bundle install` and `bin/ci`, and commit: `Update Ruby to 4.0.10`, with the version you installed.

Commit: `Add the quality checks to bin/ci`.

## 10. Seeds that can run twice

`db/seeds.rb` will hold demo data. This tutorial assumes two rules:

- Demo data is created only in development.
- Seeds are idempotent: running them twice changes nothing the second time.

Rails generated the file with comments only. Add the guard below them:

```ruby
# db/seeds.rb (below the comments Rails generated)
return unless Rails.env.development?
```

A test enforces the second rule. The guard makes the file do nothing in the test environment, so the test runs the seeds as if in development:

```ruby
# test/seeds_test.rb
require "test_helper"

describe "db/seeds.rb" do
  def table_counts
    connection = ActiveRecord::Base.connection
    connection.tables.sort.to_h { |table| [table, connection.select_value("SELECT COUNT(*) FROM #{connection.quote_table_name(table)}")] }
  end

  # Seeds only create demo data in development, so run them as if in development.
  def load_seed_as_development
    original = Rails.env
    Rails.env = "development"
    Rails.application.load_seed
  ensure
    Rails.env = original
  end

  it "can run twice without changing the database" do
    load_seed_as_development
    first = table_counts
    load_seed_as_development
    _(table_counts).must_equal first
  end
end
```

The seeds are empty, so the test proves nothing yet. It starts to matter with the first seed records, in chapter 3.

Leave the other generated pieces (Dockerfile, `.kamal/`, Thruster, Action Cable) as they are. Nothing uses them yet, but chapter 17 needs the Docker and Kamal files, and deleting them now would only mean recreating them then.

Optionally, run `bin/ci`. It passes.

Commit: `Add idempotent seeds convention`.

## 11. A version for the application

A Rails application has no version of its own, unlike a gem. Give it one now: a number that identifies a state of the code, that a release tag can carry, and that anyone can read from the files. When two copies of an application share a name, the version tells them apart.

The application uses [Semantic Versioning](https://semver.org): `major.minor.patch`. While the major number is `0`, anything may change from one release to the next. The first version is `0.1.0`.

The number lives in one line of a plain file, so a script, a CI job or a person can read it without loading Ruby. The application reads it once, at boot.

The test first, [`test/config/version_test.rb`](../files/01-setup/test/config/version_test.rb). It checks that `Rails.configuration.x.version` is a Semantic Versioning number and that it equals the content of the file. Create the directory and the file, and run it:

```bash
bin/rails test test/config/version_test.rb
```

Both examples fail: nothing sets the version yet.

Create `VERSION` in the root of the project with this content:

```text
0.1.0
```

Create the initializer that reads it:

```ruby
# config/initializers/version.rb
# The version of the application, from the VERSION file in the root.
#
# The file holds one line, a Semantic Versioning number such as `0.1.0`. The tag
# of a release has the same number with a `v` in front.
Rails.application.configure do
  config.x.version = Rails.root.join("VERSION").read.strip.freeze
end
```

`config.x` is where Rails keeps the settings of an application that it does not define itself. The value is available as `Rails.configuration.x.version`.

Run the test again. It passes. Optionally, run `bin/ci`.

Leave the number at `0.1.0` while you follow the tutorial. Chapter 18 git-tags the finished application with it.

Commit: `Add a VERSION file`.

## Checkpoint

Run all the checks once from a clean state:

```bash
bin/rails tmp:clear && bin/rails log:clear && bin/ci
```

It must pass.

Then do what the tests cannot: start the server with `bin/rails server`, open <http://localhost:3000> and look. Press Tab and check that the focus is visible. Narrow the window to a phone's width and check that nothing scrolls sideways. View the page source and look for `lang="en"`.

Where you are: [`files/01-setup/`](../files/01-setup/) holds the 40 files of this chapter; only the two vendored daisyUI files and the i18n-tasks configuration are long. `bin/ci` passes, and the application shows one heading.

Next: [Chapter 2](02-look-and-components.md) gives the application its look: colors, light and dark themes, a font, and the first interface components, each with a preview in Lookbook.
