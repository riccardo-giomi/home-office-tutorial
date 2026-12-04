# 4 - Preferences and shell

This chapter adds per-user preferences and builds the frame around every page.

The preferences are language, date format, first day of the week, time format, time zone and theme. Each one can be left on "automatic", which follows the browser.

The frame is the application's _shell_: the layout with the header, the sidebar and the other parts that stay the same on every page. Chapter 2 built the pieces; this chapter assembles them.

At the end, a signed-in user sees the application in their own language, formats and zone, switches the theme from the header, and navigates from a sidebar that the modules fill. A strict Content Security Policy guards every page.

## What you will have at the end

- Six nullable preference columns on `User` (plus the last time zone the browser reported), with a check constraint for each, and validations.
- `Core::AcceptLanguage` and `Core::EffectivePreferences`: one answer to "what applies right now?" for the language, the formats, the time zone and the theme.
- Per-request language and time zone, and the `format_date`, `format_time` and `format_datetime` helpers.
- A preferences page, `/preferences/edit`.
- `Core::UI::DateFieldComponent`: a date field that writes its date in the user's format above it, because the browser draws date inputs in its own.
- A module registry: each module declares its navigation entries and its setup steps in a manifest, and Core reads them.
- The theme choice: stored, mirrored in a cookie, saved from the header switch.
- The shell: skip link, header with the page name, the clock and the theme switch, a sidebar fed by the manifests, flash messages and a live region.
- A Content Security Policy, a check that the page degrades without JavaScript, and a test that fails when the browser reports a policy violation.
- Tests for each of these, including accessibility checks of every page in both themes and a check at 320 pixels.

## The files for this chapter

Every file this chapter adds or changes is in [`files/04-preferences-and-shell/`](../files/04-preferences-and-shell/), at the same path it has in the application: 60 files. The text shows the parts that teach something and links the locale files and most tests. When in doubt, compare your file with the copy there.

The migration file name in the directory carries the timestamp of the original application. Yours will have the timestamp of the day you generate it.

---

## 1. The preference columns

Each user can choose six things:

- the language,
- the date format,
- the first day of the week,
- the time format,
- the time zone,
- the theme.

A column that holds `NULL` means "automatic": the value comes from the browser or from the language, and step 3 decides which. A seventh column, `detected_time_zone`, stores the last time zone the browser reported, because jobs and other code without a browser still need a zone.

Generate the migration:

```bash
bin/rails generate migration AddPreferencesToUsers
```

Then replace its contents:

```ruby
# db/migrate/20261009143638_add_preferences_to_users.rb
class AddPreferencesToUsers < ActiveRecord::Migration[8.1]
  def change
    change_table :users, bulk: true do |t|
      t.string :locale
      t.string :date_format
      t.integer :first_weekday
      t.string :time_format
      t.string :time_zone
      t.string :theme
      t.string :detected_time_zone
    end
    # A CHECK passes for NULL, so every preference may stay automatic. Locale has only a
    # shape check: the supported list is configuration, validated in the model.
    add_check_constraint :users, "locale GLOB '[a-z][a-z]'", name: "chk_users_locale_shape"
    add_check_constraint :users, "date_format IN ('dmy', 'mdy', 'ymd')", name: "chk_users_date_format"
    add_check_constraint :users, "first_weekday BETWEEN 0 AND 6", name: "chk_users_first_weekday"
    add_check_constraint :users, "time_format IN ('12h', '24h')", name: "chk_users_time_format"
    add_check_constraint :users, "theme IN ('light', 'dark')", name: "chk_users_theme"
  end
end
```

- `bulk: true` combines the seven columns into one `ALTER TABLE` where the database allows it.
- `first_weekday` is a number from 0 (Sunday) to 6 (Saturday), the order of Ruby's `Date#wday`.
- The time zone has no check constraint. The list of zones belongs to the system's time zone data, not to the schema, so the model validates it.

Run `bin/rails db:migrate`.

Write the test that talks to the database directly, as in chapter 3: [`test/db/users_preferences_constraints_test.rb`](../files/04-preferences-and-shell/test/db/users_preferences_constraints_test.rb). The part to see is its table of rejected values:

```ruby
# test/db/users_preferences_constraints_test.rb (the rejections)
[
  [:date_format, "xyz", "chk_users_date_format"],
  [:first_weekday, 7, "chk_users_first_weekday"],
  [:first_weekday, -1, "chk_users_first_weekday"],
  [:time_format, "13h", "chk_users_time_format"],
  [:theme, "blue", "chk_users_theme"],
  [:locale, "english", "chk_users_locale_shape"],
  [:locale, "IT", "chk_users_locale_shape"]
].each do |column, value, constraint|
  it "rejects #{column} = #{value.inspect} with #{constraint}" do
    error = _ { insert_user(column => value) }.must_raise ActiveRecord::StatementInvalid
    _(error.message).must_match(/#{constraint}/)
  end
end
```

This test is more dynamic than the ones so far, and it is acceptable here for three reasons:

- The loop only repeats a row of data. It has no conditions, and each row becomes a test with its own name, so a failure points at one value, and a new case is one more row. The moment a test needs an `if`, write separate examples instead.
- The test checks the name of the constraint in the error, so it proves that the right constraint refused the value, not that something failed.
- The file's `insert_user` helper builds the `INSERT` from the hash keys and quotes the values with `connection.quote`. It uses SQL on purpose, to bypass the model and test the database alone. The column names are literals in the test file and never come from input; building SQL like this in application code would not be acceptable.

Copy the file and run it. It passes at once: it tests the database, and the database is ready.

The model checks the same rules, with good error messages, and a few more. Copy [`test/models/user_preferences_test.rb`](../files/04-preferences-and-shell/test/models/user_preferences_test.rb) and run it. The examples fail, because `User` knows nothing about preferences yet.

Put the preferences in a concern, a module that `User` includes, so that `User` stays short.

A concern that belongs to one model lives in a folder named after the model, here `app/models/user/`; concerns shared by several models go in `app/models/concerns/`. This is the convention described in 37signals' article [Good concerns](https://dev.37signals.com/good-concerns/).

Create the concern:

```ruby
# app/models/user/preferences.rb
module User::Preferences
  extend ActiveSupport::Concern

  DATE_FORMATS = %w[dmy mdy ymd].freeze
  TIME_FORMATS = %w[12h 24h].freeze
  THEMES = %w[light dark].freeze

  included do
    # A blank choice from a form means "automatic": store NULL, never an empty string
    normalizes :locale, :date_format, :time_format, :time_zone, :theme, :detected_time_zone, with: ->(value) { value.presence }

    validates :locale, inclusion: {in: ->(_user) { I18n.available_locales.map(&:to_s) }}, allow_nil: true
    validates :date_format, inclusion: {in: DATE_FORMATS}, allow_nil: true
    validates :first_weekday, inclusion: {in: 0..6}, allow_nil: true
    validates :time_format, inclusion: {in: TIME_FORMATS}, allow_nil: true
    validates :theme, inclusion: {in: THEMES}, allow_nil: true
    # IANA identifiers only: ActiveSupport::TimeZone also accepts aliases like "Rome"
    validates :time_zone, :detected_time_zone, inclusion: {in: ->(_user) { TZInfo::Timezone.all_identifiers }}, allow_nil: true
  end
end
```

- A form sends an empty string for "Automatic". `normalizes` turns it into `nil` before it is saved, so the database never holds `""`. For `first_weekday`, an integer column, Rails already casts a blank to `nil`.
- The supported languages are `I18n.available_locales`, the list chapter 1 put in the configuration. The lambda reads it at validation time, so adding a language needs no change here.
- The time zones are the identifiers of [TZInfo](https://tzinfo.github.io), the gem Rails uses for time zone data. `ActiveSupport::TimeZone` also accepts friendly names like "Rome". Browsers do not report those names, and the application keeps one spelling for a zone.

Include the concern in `User`, after `has_secure_password`:

```ruby
# app/models/user.rb (the start)
class User < ApplicationRecord
  has_secure_password
  include Preferences

```

Run `bin/rails test`.

Optionally, run `bin/ci`. It passes.

Commit: `Add the user preference columns`.

## 2. Reading the Accept-Language header

A browser tells the server which languages its user reads, in the `Accept-Language` header: `it-IT,it;q=0.9,en;q=0.8` means Italian from Italy, then any Italian, then English, each with a weight (`q`) that defaults to 1. A user who never chose a language gets the first language in that list that the application supports.

Write the test first, [`test/models/core/accept_language_test.rb`](../files/04-preferences-and-shell/test/models/core/accept_language_test.rb). The header comes from the network, so most of the examples are about junk. Two of them:

```ruby
# test/models/core/accept_language_test.rb (excerpt)
describe Core::AcceptLanguage do
  def match(header, available: %i[en it])
    Core::AcceptLanguage.best_match(header, available:)
  end

  it "picks the supported language with the highest quality" do
    _(match("it-IT,it;q=0.9,en;q=0.8")).must_equal :it
    _(match("en;q=0.5, it;q=0.9")).must_equal :it
    _(match("it;q=0.4, en")).must_equal :en
  end

  it "ignores q=0, wildcards and malformed entries" do
    _(match("it;q=0, en;q=0.1")).must_equal :en
    _(match("*")).must_be_nil
    _(match(";;;,,q=")).must_be_nil
  end
end
```

Copy the file and run it: `Core::AcceptLanguage` does not exist yet.

```ruby
# app/models/core/accept_language.rb
class Core::AcceptLanguage
  MAX_HEADER_LENGTH = 500

  # "it-IT,it;q=0.9,en;q=0.8" with available [:en, :it] gives :it; nil when nothing matches
  def self.best_match(header, available:)
    new(header).languages.find { |language| available.include?(language) }
  end

  def initialize(header)
    # scrub: a header that is not valid text must not raise in the regexps below
    @header = header.to_s.scrub("").slice(0, MAX_HEADER_LENGTH)
  end

  # Language codes without region, best quality first; q=0, "*" and junk are dropped
  def languages
    entries = @header.split(",").each_with_index.filter_map do |part, index|
      tag, *params = part.strip.split(";").map(&:strip)
      language = tag.to_s.downcase[/\A[a-z]{2,3}/]
      next unless language

      quality = params.filter_map { |param| param[/\Aq=(\d(?:\.\d{0,3})?)\z/i, 1]&.to_f }.first || 1.0
      next if quality.zero?

      [-quality, index, language.to_sym]
    end
    entries.sort.map(&:last).uniq
  end
end
```

- The header is text that anyone can send, so it is cut at 500 characters and scrubbed of bytes that are not valid UTF-8 before any regular expression sees it.
- The sort key is the negated quality, then the position in the header, so equal weights keep the order the browser sent.
- Only the language counts: `it-CH` and `IT` both become `:it`. A weight of 0 means "not acceptable", and `*` ("anything") names no language, so both are dropped.

Run `bin/rails test`.

Optionally, run `bin/ci`. It passes.

Commit: `Parse Accept-Language`.

## 3. The effective preferences

For each setting, the application needs one answer to "what applies right now?". `Core::EffectivePreferences` gives it from three sources: the user's stored choices, what the browser sent, and the defaults of the language. It is a plain object, so views, helpers and jobs can all use it.

The rules:

- **Language:** the stored choice, else the best match of `Accept-Language`, else English.
- **Date format, first weekday and time format:** the stored choice, else the default of the _language in use_. English defaults to month/day/year, Sunday and a 12-hour clock; Italian to day/month/year, Monday and a 24-hour clock. The defaults are texts in the locale files, so a new language brings its own.
- **Time zone:** the stored choice, else the zone the browser reports now, else the last zone the browser reported (`detected_time_zone`), else UTC. A job has no browser, so for it only the stored choice and the detected zone count.
- **Theme:** the stored choice. `nil` means automatic: follow the browser's color scheme, which the stylesheet of chapter 2 already does. A visitor on the sign-in page has no user, so a `theme` cookie stands in for the stored choice there; step 9 sets it.

Write the test first, [`test/models/core/effective_preferences_test.rb`](../files/04-preferences-and-shell/test/models/core/effective_preferences_test.rb). It covers every rule above, and hostile values for the zone and the cookie. One example, to show the shape:

```ruby
# test/models/core/effective_preferences_test.rb (one example)
describe Core::EffectivePreferences do
  def prefs(attributes = {}, **options)
    Core::EffectivePreferences.new(user: User.new(attributes), **options)
  end

  describe "time zone" do
    it "prefers the chosen zone, then the browser's, then the detected one, then UTC" do
      _(prefs({time_zone: "Asia/Tokyo", detected_time_zone: "Europe/Rome"}, browser_time_zone: "America/New_York").time_zone).must_equal "Asia/Tokyo"
      _(prefs({detected_time_zone: "Europe/Rome"}, browser_time_zone: "America/New_York").time_zone).must_equal "America/New_York"
      _(prefs({detected_time_zone: "Europe/Rome"}).time_zone).must_equal "Europe/Rome"
      _(prefs.time_zone).must_equal "UTC"
    end
  end
end
```

Copy the file and run it. It fails: the class and the language defaults do not exist.

The defaults first. Add them to `core:` in `config/locales/core/en.yml`:

```yaml
preferences:
  defaults:
    date_format: mdy
    first_weekday: 0
    time_format: 12h
```

Every key needs its Italian twin, and you do not have to write Italian: copy the same keys from this chapter's [`it.yml`](../files/04-preferences-and-shell/config/locales/core/it.yml) into `config/locales/core/it.yml`. Do the same for every locale edit in this chapter, then run `bundle exec i18n-tasks normalize`.

The class asks for these keys with one interpolated part, `I18n.t("core.preferences.defaults.#{key}")`, which i18n-tasks follows.

The class:

```ruby
# app/models/core/effective_preferences.rb
# One answer to "what applies right now?" for views, helpers and jobs.
# Without a browser (jobs, MCP) only the stored choices count.
class Core::EffectivePreferences
  DEFAULT_LOCALE = :en
  FALLBACK_TIME_ZONE = "UTC"
  ZONES = TZInfo::Timezone.all_identifiers.to_set.freeze

  # A String that is valid text and an IANA identifier: cookies and stored values are not trusted
  def self.valid_time_zone?(value)
    value.is_a?(String) && value.valid_encoding? && ZONES.include?(value)
  end

  def initialize(user: nil, accept_language: nil, browser_time_zone: nil, browser_theme: nil)
    @user = user
    @accept_language = accept_language
    @browser_time_zone = browser_time_zone
    @browser_theme = browser_theme
  end

  def locale
    @locale ||= stored_locale || Core::AcceptLanguage.best_match(@accept_language, available: I18n.available_locales) || DEFAULT_LOCALE
  end

  def date_format = @user&.date_format || locale_default("date_format")

  def first_weekday = @user&.first_weekday || locale_default("first_weekday")

  def time_format = @user&.time_format || locale_default("time_format")

  # A stored zone that the system no longer knows must not lock the user out: it is skipped
  def time_zone
    [@user&.time_zone, @browser_time_zone, @user&.detected_time_zone].find { |zone| self.class.valid_time_zone?(zone) } || FALLBACK_TIME_ZONE
  end

  # nil means automatic: follow the browser's color scheme. Visitors (the sign-in page) have only the cookie.
  def theme
    return @user.theme if @user

    @browser_theme if User::Preferences::THEMES.include?(@browser_theme)
  end

  private

  def stored_locale
    stored = @user&.locale&.to_sym
    stored if I18n.available_locales.include?(stored)
  end

  def locale_default(key)
    I18n.t("core.preferences.defaults.#{key}", locale:)
  end
end
```

- `valid_time_zone?` is the only check for every zone that comes from outside: a cookie, a stored value. It accepts only a string that is valid text and is on the IANA list, so a hostile cookie cannot reach `Time.use_zone`.
- A stored language or zone that the system no longer supports is skipped instead of raising an error. An old preference never locks a user out.
- The first weekday of a language is a locale text too, `0` or `1`. `locale_default` asks for it in the language in use. The date format does not depend on the language: an Italian speaker who chose "month/day/year" keeps it, because the stored value wins.

Run `bin/rails test`.

Optionally, run `bin/ci`. It passes.

Commit: `Resolve the effective preferences`.

## 4. Language and time zone per request

Every request needs to run in the effective language and timezone. Write a concern for it:

```ruby
# app/controllers/concerns/request_preferences.rb
module RequestPreferences
  extend ActiveSupport::Concern

  included do
    around_action :use_effective_preferences
    helper_method :effective_preferences
  end

  private

  def effective_preferences
    @effective_preferences ||= Core::EffectivePreferences.new(
      user: Current.user,
      accept_language: request.headers["Accept-Language"],
      browser_time_zone: browser_time_zone
    )
  end

  # Rack has already percent-decoded the value once (decoding again would turn the "+" of
  # "Etc/GMT+5" into a space). It is attacker-controlled text, so it must also be valid UTF-8
  # before anything calls String methods on it; the name itself is checked against the IANA list later.
  def browser_time_zone = cookie_text(:time_zone)

  def cookie_text(name)
    value = cookies[name]
    value if value.is_a?(String) && value.valid_encoding?
  end

  def use_effective_preferences(&block)
    remember_detected_time_zone
    I18n.with_locale(effective_preferences.locale) do
      Time.use_zone(effective_preferences.time_zone, &block)
    end
  end

  # Jobs and MCP calls have no browser, so the last zone it reported is kept on the user
  def remember_detected_time_zone
    zone = browser_time_zone
    return unless Current.user && Core::EffectivePreferences.valid_time_zone?(zone)
    return if zone == Current.user.detected_time_zone

    Current.user.update_column(:detected_time_zone, zone)
  end
end
```

Include it in `ApplicationController`, after `Authentication`, so that on pages that require a signed-in user the session is loaded before this concern runs:

```ruby
# app/controllers/application_controller.rb (the start)
class ApplicationController < ActionController::Base
  include Authentication
  include RequestPreferences
```

- `around_action` wraps the whole action, and the view with it, in `I18n.with_locale` and `Time.use_zone`. Both apply only inside the block, so nothing leaks into the next request on the same thread, as it could if the code set `I18n.locale` and `Time.zone` directly.
- `helper_method :effective_preferences` makes the same object available in views. The date helpers of step 5 use it.
- HTTP does not carry the time zone, so a small script reports it in a cookie. The first request of a visit has no cookie yet and falls back to the detected zone, then UTC. From the second page on, the zone is right.
- `update_column` skips validations and callbacks on purpose: the zone was just checked against the IANA list, and the write is a single `UPDATE`.

Next is a Stimulus controller that that writes the cookie:

```javascript
// app/javascript/controllers/time_zone_controller.js
import { Controller } from "@hotwired/stimulus"

// Tells the server the browser's IANA time zone through a cookie (no request body needed)
export default class extends Controller {
  connect() {
    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
    if (!zone || this.currentCookie() === zone) return

    document.cookie = `time_zone=${encodeURIComponent(zone)}; path=/; max-age=31536000; samesite=lax`
  }

  currentCookie() {
    const match = document.cookie.match(/(?:^|; )time_zone=([^;]*)/)
    return match ? decodeURIComponent(match[1]) : null
  }
}
```

The importmap setup that Rails generates registers every file in `app/javascript/controllers` as a controller named after the file, so this one is `time-zone`. Attach it to the page. The layout still has chapter 3's `<body>`:

```erb
<%# app/views/layouts/application.html.erb (the body tag) %>
<body data-controller="time-zone">
```

Write the test, [`test/controllers/request_preferences_test.rb`](../files/04-preferences-and-shell/test/controllers/request_preferences_test.rb). It sends language headers and time zone cookies, good and hostile, and checks the page language, the stored zone and that nothing raises. A pair of examples:

```ruby
# test/controllers/request_preferences_test.rb (excerpt)
it "follows the browser's language for an anonymous visitor" do
  get new_session_path, headers: {"Accept-Language" => "it-IT,it;q=0.9,en;q=0.8"}
  assert_select "html[lang=it]"
  assert_select "title", text: "#{I18n.t("sessions.new.title", locale: :it)} | Home Office"
end

it "keeps a zone whose name contains a plus sign intact" do
  sign_in_as users(:member)
  report_zone "Etc/GMT+5"
  get root_path
  assert_equal "Etc/GMT+5", users(:member).reload.detected_time_zone
end
```

Copy the file, then run `bin/rails test`.

Optionally, run `bin/ci`. It passes.

Commit: `Apply language and time zone per request`.

## 5. Dates and times in the user's formats

A view must never format a date with a hard-coded pattern. Three helpers format with the user's choices:

```ruby
# app/helpers/core/date_time_helper.rb
module Core::DateTimeHelper
  def format_date(date)
    tag.time(date.strftime(date_pattern), datetime: date.iso8601)
  end

  def format_time(time)
    local = time.in_time_zone
    tag.time(local.strftime(time_pattern), datetime: local.iso8601)
  end

  def format_datetime(time)
    local = time.in_time_zone
    tag.time(local.strftime("#{date_pattern} #{time_pattern}"), datetime: local.iso8601)
  end

  private

  def date_pattern = Core::DateTimePatterns::DATE.fetch(effective_preferences.date_format)

  def time_pattern = Core::DateTimePatterns::TIME.fetch(effective_preferences.time_format)
end
```

- The patterns are the ones chapter 2 put in `Core::DateTimePatterns`, shared with the clock component.
- Each helper returns a `<time datetime="...">` element. The text is for people; the `datetime` attribute holds the ISO 8601 value for scripts and assistive technology.
- `in_time_zone` converts to the zone that step 4 made current for the request.
- Rails makes every file in `app/helpers` available to every view, so nothing has to include this module.

Write the test, [`test/helpers/core/date_time_helper_test.rb`](../files/04-preferences-and-shell/test/helpers/core/date_time_helper_test.rb). It checks each format, midnight and noon on the 12-hour clock, and a daylight-saving change. Copy it, leave out the class at the end, `Core::DateTimeHelperWithoutControllerTest`, which comes back in step 7, and run `bin/rails test`.

Optionally, run `bin/ci`. It passes.

Commit: `Add the date and time helper`.

## 6. The preferences page

A user changes the preferences on one page. The route is a singular resource, `/preferences/edit`, because there is one set of preferences per user. Add it to `config/routes.rb`, after the session:

```ruby
# config/routes.rb (the start)
Rails.application.routes.draw do
  resource :session, only: %i[new create destroy]
  resource :preferences, only: %i[edit update]
```

Write the controller test first, [`test/controllers/preferences_controller_test.rb`](../files/04-preferences-and-shell/test/controllers/preferences_controller_test.rb). Read the example about what the page must not change:

```ruby
# test/controllers/preferences_controller_test.rb (one example)
it "never changes email, role or password through this page" do
  patch preferences_path, params: {user: {locale: "it", role: "admin", email_address: "evil@example.com", password: "a hostile new password", password_confirmation: "a hostile new password"}}
  member.reload
  _(member.locale).must_equal "it"
  _(member.role).must_equal "user"
  _(member.email_address).must_equal "member@example.com"
  assert User.authenticate_by(email_address: "member@example.com", password: TEST_PASSWORD)
end
```

The others check that the page needs a signed-in user, that each setting offers an "Automatic" choice, that "Automatic" is stored as `NULL`, that invalid values show the error summary, that the confirmation comes in the language just chosen, and that the example line follows the chosen zone and formats.

Copy the file and run it. It fails: there is no page.

The controller:

```ruby
# app/controllers/preferences_controller.rb
class PreferencesController < ApplicationController
  before_action :set_user

  def edit
  end

  def update
    if @user.update(preferences_params)
      redirect_to edit_preferences_path, notice: confirmation_in_new_language
    else
      render :edit, status: :unprocessable_content
    end
  end

  private

  # A separate copy: a rejected value must not stay on Current.user, which the layout and helpers read
  def set_user
    @user = User.find(Current.user.id)
  end

  # Only the preference columns: never email, role or password through this page
  def preferences_params
    params.expect(user: [:locale, :date_format, :first_weekday, :time_format, :time_zone, :theme])
  end

  # The redirect renders in the language just chosen, so the notice must be written in it
  def confirmation_in_new_language
    locale = Core::EffectivePreferences.new(user: @user, accept_language: request.headers["Accept-Language"]).locale
    I18n.with_locale(locale) { t("preferences.update.updated") }
  end
end
```

- `params.expect` lists the columns the form may set. An extra `role` or `password` in the request is dropped, which the test above proves.
- The page edits a second copy of the user. If it edited `Current.user` and the update failed, the rejected value would stay on the object that the layout and the helpers read for the rest of the request.
- The notice is written before the redirect, in the language the user just chose. Without `confirmation_in_new_language` it would be in the old language, because the request that saves is still running in it.

The select options come from a helper:

```ruby
# app/helpers/preferences_helper.rb
module PreferencesHelper
  def automatic_choice = [t("preferences.automatic"), ""]

  def locale_choices
    [automatic_choice] + I18n.available_locales.map { |locale| [t("preferences.locales.#{locale}"), locale.to_s] }
  end

  def date_format_choices
    [automatic_choice] + User::Preferences::DATE_FORMATS.map { |format| [t("preferences.date_formats.#{format}"), format] }
  end

  def time_format_choices
    [automatic_choice] + User::Preferences::TIME_FORMATS.map { |format| [t("preferences.time_formats.#{format}"), format] }
  end

  def theme_choices
    [automatic_choice] + User::Preferences::THEMES.map { |theme| [t("preferences.themes.#{theme}"), theme] }
  end

  # date.day_names starts on Sunday, matching first_weekday 0
  def weekday_choices
    [automatic_choice] + t("date.day_names").each_with_index.map { |name, index| [name.capitalize, index] }
  end

  def time_zone_choices
    [automatic_choice] + ActiveSupport::TimeZone.all.map { |zone| [zone.to_s, zone.tzinfo.name] }.uniq(&:last)
  end

  def first_weekday_name = t("date.day_names")[effective_preferences.first_weekday].capitalize
end
```

- The value of a zone choice is its IANA name, the one the model validates; the label is Rails' own, with the offset. Several of Rails' friendly names share one IANA name, so `uniq(&:last)` keeps each zone once.
- Day names come from `rails-i18n`, in the language in use. They are lower case in Italian, hence `capitalize`.

The view has a heading with the way back, the form, and the button below it:

```erb
<%# app/views/preferences/edit.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full max-w-md">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title"), back_href: root_path, back_label: t("preferences.back")) %>
  <p class="mb-6"><%= t(".intro") %></p>
  <%= form_with model: @user, url: preferences_path, method: :patch, id: "preferences-form" do |form| %>
    <%= render Core::UI::ErrorSummaryComponent.new(record: @user) %>
    <%= render Core::UI::FieldComponent.new(form:, attribute: :locale, label: User.human_attribute_name(:locale), as: :select, choices: locale_choices) %>
    <%= render Core::UI::FieldComponent.new(form:, attribute: :date_format, label: User.human_attribute_name(:date_format), as: :select, choices: date_format_choices, hint: t(".date_format_hint")) %>
    <%= render Core::UI::FieldComponent.new(form:, attribute: :first_weekday, label: User.human_attribute_name(:first_weekday), as: :select, choices: weekday_choices) %>
    <%= render Core::UI::FieldComponent.new(form:, attribute: :time_format, label: User.human_attribute_name(:time_format), as: :select, choices: time_format_choices) %>
    <%= render Core::UI::FieldComponent.new(form:, attribute: :time_zone, label: User.human_attribute_name(:time_zone), as: :select, choices: time_zone_choices) %>
    <%= render Core::UI::FieldComponent.new(form:, attribute: :theme, label: User.human_attribute_name(:theme), as: :select, choices: theme_choices) %>
    <p class="mb-1"><%= t(".example") %> <%= format_datetime(Time.current) %> (<%= Time.zone.name %>)</p>
    <p class="mb-6"><%= t(".week_starts", day: first_weekday_name) %></p>
  <% end %>
  <%= render(Core::UI::FormActionsComponent.new) do |actions| %>
    <% actions.with_primary do %>
      <%= render(Core::UI::ButtonComponent.new(type: :submit, form: "preferences-form")) { t(".submit") } %>
    <% end %>
  <% end %>
</div>
```

- The example line shows the current moment in the chosen formats and zone, so a user sees the effect of a choice after saving. The `hint` under the date format says that date fields inside forms keep the browser's own format: a native date input cannot be changed from the page.
- The submit button sits after the form and refers to it by id, through the `form` attribute, as in the user form of chapter 3.
- The theme choice is saved here but has no visible effect until step 10.

The texts. Add the attribute names under `activerecord.attributes.user` and a new top-level `preferences:` to `config/locales/core/en.yml`:

```yaml
activerecord:
  attributes:
    user:
      date_format: Date format
      first_weekday: First day of the week
      locale: Language
      theme: Theme
      time_format: Time format
      time_zone: Time zone
```

```yaml
preferences:
  automatic: Automatic
  back: Back to home
  date_formats:
    dmy: Day/month/year (31/12/2026)
    mdy: Month/day/year (12/31/2026)
    ymd: Year-month-day (2026-12-31)
  edit:
    date_format_hint: Date fields inside forms always use your browser's own format.
    example: "Example, now:"
    intro: Leave a setting on Automatic to follow your browser and language.
    submit: Save preferences
    title: Preferences
    week_starts: Weeks start on %{day}.
  locales:
    en: English
    it: Italiano
  themes:
    dark: Dark
    light: Light
  time_formats:
    12h: 12-hour clock (1:30 PM)
    24h: 24-hour clock (13:30)
  update:
    updated: Preferences saved.
```

Copy the Italian twins from `it.yml`. The helper builds four groups of keys inside `t()`, each with one interpolated part, which i18n-tasks follows.

Run `bundle exec i18n-tasks normalize` and `bin/rails test`.

Nothing links to the page yet, because the sidebar comes in step 11.

Start the server, sign in, and open <http://localhost:3000/preferences/edit>. Choose Italiano and save: the page, and the confirmation, come back in Italian.

Optionally, run `bin/ci`. It passes.

Commit: `Add the preferences page`.

## 7. Date fields show your format

Every date on the pages follows the date format that the user chose, except in one case: the date fields of forms. A date input (`<input type="date">`) is drawn by the browser, in the order of the browser's language, and a page cannot change it. A user who chose day/month/year in an English browser reads `01/12/2026` everywhere, and `12/01/2026` in a field.

That is more than an inconsistency. The same digits can mean two different days: `01/12/2026` typed in a field that reads month/day/year is the 12th of January.

This is a limitation of HTML, not of the application. The workaround here is to write the date the field holds, with its weekday, in the user's format above the field, so the user sees how the browser understood what was typed. The line describes the input for screen readers, and it is not a live region: a date input changes once for each part the user types, and announcing each change would be noise.

The line is part of a field component of its own, `DateFieldComponent`, which every date field of the application uses from here on.

Start with the tests.

Copy [`test/components/core/ui/date_field_component_test.rb`](../files/04-preferences-and-shell/test/components/core/ui/date_field_component_test.rb). It checks that the line has the weekday and the date in the user's format, between the label and the input; that it reads a date given as text and says nothing for an empty or unreadable value; that the input is described by the line first and by the hint after it; that the controller gets the pattern, the names of the days and the input to watch; and that the options the caller gave the input are kept.

Copy [`test/helpers/core/date_time_helper_test.rb`](../files/04-preferences-and-shell/test/helpers/core/date_time_helper_test.rb) over yours. It has one more class, which tests the helper in a view without request preferences. A component test and a Lookbook preview render like that.

Run them:

```bash
bin/rails test test/components/core/ui/date_field_component_test.rb test/helpers/core/date_time_helper_test.rb
```

They fail: there is no `DateFieldComponent`.

The component needs the pattern of the user's date format, so the helper of step 5 shares it. In `app/helpers/core/date_time_helper.rb`, replace the private part:

```ruby
# app/helpers/core/date_time_helper.rb (from the end of format_datetime)
  # The strftime pattern of the user's date format.
  def date_pattern = Core::DateTimePatterns::DATE.fetch(preferences.date_format)

  private

  def time_pattern = Core::DateTimePatterns::TIME.fetch(preferences.time_format)

  # Previews and component tests render through a controller without request
  # preferences: use the locale's defaults.
  def preferences = respond_to?(:effective_preferences) ? effective_preferences : Core::EffectivePreferences.new
end
```

`date_pattern` is public now. The component asks for it through `helpers`. The private `preferences` falls back to the locale's defaults when the view has no `effective_preferences`: a component test and a Lookbook preview have no request, so no preferences.

The field component gets room for a line between the label and the input. In `app/components/core/ui/field_component.rb`, two public methods and a list of described-by ids:

```ruby
# app/components/core/ui/field_component.rb (after field_id)
# Markup between the label and the control. Nothing by default.
def readout = nil

# Attributes of the element that wraps the field. None by default.
def root_attributes = {}
```

```ruby
# app/components/core/ui/field_component.rb (in the private part, replacing the first lines of input_attributes)
# The ids of the elements that describe the input, in the order a screen
# reader reads them.
def described_by = [@hint && "#{field_id}_hint", errors.any? && "#{field_id}_error"].select(&:itself)

def input_attributes
  {
    class: CLASSES.fetch(@as, "input w-full"),
    "aria-describedby": described_by.join(" ").presence,
    "aria-invalid": ("true" if errors.any?)
  }.merge(@input_options).compact
end
```

And two lines in `app/components/core/ui/field_component.html.erb`: the wrapper takes its attributes, and the line goes between the label and the control.

```erb
<%# app/components/core/ui/field_component.html.erb (the first line) %>
<div class="mb-4" <%= tag.attributes(root_attributes) %>>
```

```erb
<%# app/components/core/ui/field_component.html.erb (in the else branch, between the label and the control) %>
<%= @form.label @attribute, @label, class: "label mb-1 text-base-content" %>
<%= readout %>
<%= control %>
```

A default field draws nothing in the new place, so no other field changes.

The date field is a field with a line:

```ruby
# app/components/core/ui/date_field_component.rb
# A date field that also shows its date in the format the user chose in the
# preferences.
#
# The browser draws a date input in its own format (set by its language), which
# can read the same digits in another order: 01/12/2026 is the 1st of December
# for one user and the 12th of January for another. A line between the label and
# the input says the date the field holds, with its weekday, in the user's
# format. The page draws the line when it renders the field, and the
# `date-readout` controller keeps it in step with the input.
#
# The line describes the input (`aria-describedby`), so a screen reader reads
# it when the field gets the focus. It is not a live region: a date input changes
# once for each part the user types, and announcing each one would be noise.
class Core::UI::DateFieldComponent < Core::UI::FieldComponent
  def initialize(form:, attribute:, label:, hint: nil, **input_options)
    data = {date_readout_target: "input", action: "input->date-readout#update change->date-readout#update"}
    super(form:, attribute:, label:, as: :date_field, hint:, **input_options.merge(data: data.merge(input_options.fetch(:data, {}))))
  end

  def root_attributes
    {data: {controller: "date-readout", date_readout_pattern_value: helpers.date_pattern, date_readout_day_names_value: I18n.t("date.day_names")}}
  end

  def readout
    tag.p(text, id: readout_id, class: "mb-1 min-h-5 text-sm text-base-content/80", data: {date_readout_target: "text"})
  end

  private

  def readout_id = "#{field_id}_readout"

  def described_by = [readout_id, *super]

  # The weekday and the date, or nothing for an empty or unreadable value.
  def text
    date = Date.iso8601(@form.object.public_send(@attribute).to_s)
    "#{I18n.t("date.day_names")[date.wday]} #{date.strftime(helpers.date_pattern)}"
  rescue Date::Error
    ""
  end
end
```

- `root_attributes` puts the controller, the pattern and the names of the days of the language on the wrapper. The names come from the same locale files as the agenda, so the line reads the same before and after a change.
- The line is drawn by the server first, so it is right without JavaScript. `text` leaves it empty for a value it cannot read.
- `described_by` puts the line before the hint and the error.

The Stimulus controller keeps the line in step with the input:

```javascript
// app/javascript/controllers/date_readout_controller.js
import { Controller } from "@hotwired/stimulus"

// Keeps the line above a date field in step with the field.
//
// A date input holds its value as yyyy-mm-dd, whatever the browser shows. The
// line shows the weekday and the date in the user's own format (`pattern`, a
// strftime pattern with %d, %m and %Y), so the user can tell which day the
// browser understood from what was typed.
//
// The value is split as text, not read as a Date: a Date would shift the day
// with the time zone of the browser.
export default class extends Controller {
  static targets = ["input", "text"]
  static values = { pattern: String, dayNames: Array }

  update() {
    const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(this.inputTarget.value)
    this.textTarget.textContent = match
      ? `${this.weekday(match)} ${this.format(match)}`
      : ""
  }

  format([, year, month, day]) {
    return this.patternValue
      .replace("%Y", year)
      .replace("%m", month)
      .replace("%d", day)
  }

  weekday([, year, month, day]) {
    const weekday = new Date(
      Date.UTC(Number(year), Number(month) - 1, Number(day))
    ).getUTCDay()
    return this.dayNamesValue[weekday]
  }
}
```

The value is split as text, not read as a `Date`: a `Date` would shift the day with the time zone of the browser.

`ExampleUser`, the object that the previews of the form components use, needs a `day` for the preview. In `test/components/previews/example_user.rb`, add `:day` to the `attr_accessor`. Copy [`test/components/previews/core/ui/date_field_component_preview.rb`](../files/04-preferences-and-shell/test/components/previews/core/ui/date_field_component_preview.rb) as well.

The hint on the preferences page said that date fields keep the browser's format. Change it, in English and in Italian:

```yaml
# config/locales/core/en.yml (preferences.edit)
date_format_hint: Date fields inside forms use your browser's own format. The date in your format is written above each field.
```

Copy the Italian twin from `it.yml`.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Nothing in the application uses the component yet: the first date field is the day of an event, in chapter 5. Open Lookbook and look at `Date field`, in both themes.

Commit: `Show the date of a date field in the user's format`.

## 8. Preferences in the browser

The controller tests cannot show that the page works for a person, so a system test does. Copy [`test/system/preferences_test.rb`](../files/04-preferences-and-shell/test/system/preferences_test.rb). It has four examples:

- the page has no axe violations, in English and in Italian;
- it fits a 320 pixel screen with large enough targets;
- choosing Italiano in the form and saving shows the confirmation in Italian;
- the application learns the browser's time zone.

The last one tests the script of step 4, which only a browser can run. It asks Chrome to pretend to be in Tokyo through the DevTools protocol, signs in, and checks the stored zone:

```ruby
# test/system/preferences_test.rb (one example)
after { page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "") }

it "learns the browser's time zone" do
  page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: "Asia/Tokyo")
  sign_in_through_form users(:member)
  assert_equal "Asia/Tokyo", users(:member).reload.detected_time_zone
  visit edit_preferences_path
  assert_text "(Asia/Tokyo)"
end
```

The `after` hook undoes the override, because the browser outlives the test.

Run `bin/rails test:system`.

Optionally, run `bin/ci`. It passes.

Commit: `Test preferences in the browser`.

## 9. The module manifest

The application will grow in modules: this chapter and the next ones build `Core`, and a second module, the planner, joins in chapter 5. Core should never change to let a module in. Instead each module declares what it brings in a manifest, and Core reads the manifests.

A manifest has a name, a list of navigation entries and a list of setup steps. A navigation entry names a translation key for its label, a route helper, an icon, and optionally a group, a placement and whether it is for administrators only.

Write the test first, [`test/models/core/modules_test.rb`](../files/04-preferences-and-shell/test/models/core/modules_test.rb). It builds small manifests and checks the registry, then checks the registry that the application boots with. One example of each kind:

```ruby
# test/models/core/modules_test.rb (two examples)
it "puts admin entries after every module's own entries, however they were registered" do
  admin_item = Core::NavItem.new(label_key: "core.nav.users", route: :admin_users_path, icon: :users, admin: true)
  first = Core::NavItem.new(label_key: "core.nav.home", route: :root_path, icon: :home)
  second = Core::NavItem.new(label_key: "core.nav.preferences", route: :edit_preferences_path, icon: :cog)
  Core::Modules.register(manifest("a", navigation: [first, admin_item]))
  Core::Modules.register(manifest("b", navigation: [second]))
  _(Core::Modules.navigation(admin: true)).must_equal [first, second, admin_item]
end

it "feeds the setup runner, administrator step first" do
  _(Core::Setup::Runner.default_steps.first).must_be_instance_of Core::Setup::AdminStep
end
```

Copy the file and run it. It fails: none of these classes exist.

The value objects and the registry:

```ruby
# app/models/core/nav_item.rb
Core::NavItem = Data.define(:label_key, :route, :icon, :group_key, :admin, :placement) do
  # placement: :main (the top of the sidebar) or :footer (beside the account box at the bottom)
  def initialize(label_key:, route:, icon:, group_key: nil, admin: false, placement: :main) = super
end
```

```ruby
# app/models/core/module_manifest.rb
# What a module tells Core about itself, so Core never edits to add a module.
Core::ModuleManifest = Data.define(:name, :navigation, :setup_steps) do
  def initialize(name:, navigation: [], setup_steps: []) = super
end
```

```ruby
# app/models/core/modules.rb
module Core::Modules
  @manifests = []

  class << self
    def register(manifest)
      @manifests << manifest unless @manifests.any? { |known| known.name == manifest.name }
      manifest
    end

    def reset! = @manifests.clear

    def all = @manifests.dup

    # Admin entries come after every module's own, whichever module registered them
    def navigation(admin:, placement: :main)
      items = all.flat_map(&:navigation).select { |item| item.placement == placement && (admin || !item.admin) }
      items.partition { |item| !item.admin }.flatten(1)
    end

    def setup_steps = all.flat_map(&:setup_steps)
  end
end
```

- `Data.define` makes immutable value objects: a manifest cannot be changed after it is declared. The `initialize` overrides only give the optional fields their defaults.
- A module is registered once by name, so registering twice, as code reloading does, changes nothing.
- Administrators get the entries of the modules first and the administration entries last, however the modules were registered. `partition` keeps the order inside each half.

Core's own manifest, and the empty one of the planner module:

```ruby
# app/models/core/manifest.rb
Core::Manifest = Core::ModuleManifest.new(
  name: "core",
  navigation: [
    Core::NavItem.new(label_key: "core.nav.home", route: :root_path, icon: :home),
    Core::NavItem.new(label_key: "core.nav.preferences", route: :edit_preferences_path, icon: :cog, placement: :footer),
    Core::NavItem.new(label_key: "core.nav.users", route: :admin_users_path, icon: :users, group_key: "core.nav.groups.admin", admin: true),
    Core::NavItem.new(label_key: "core.nav.theme", route: :admin_theme_path, icon: :swatch, group_key: "core.nav.groups.admin", admin: true)
  ],
  setup_steps: [Core::Setup::AdminStep.new]
)
```

```ruby
# app/models/planner.rb
module Planner
  def self.table_name_prefix = "planner_"
end
```

```ruby
# app/models/planner/manifest.rb
# Navigation, trash and more arrive with the features that build them
Planner::Manifest = Core::ModuleManifest.new(name: "planner")
```

`Planner` is a namespace with a table prefix: the tables of chapter 5 will be named `planner_...`.

Register both manifests when the application boots:

```ruby
# config/initializers/modules.rb
Rails.application.config.to_prepare do
  Core::Modules.reset!
  Core::Modules.register(Core::Manifest)
  Core::Modules.register(Planner::Manifest)
end
```

`to_prepare` runs at boot and again after every code reload in development, when the manifest constants are new objects. `reset!` empties the registry first, so a reload never keeps a stale manifest.

Note that this change will require a server restart. You should do it now, even you will not the effects of the change until later.

The setup runner of chapter 3 had a fixed list of steps. Make it ask the registry:

```ruby
# app/models/core/setup/runner.rb (the changed line)
def self.default_steps = Core::Modules.setup_steps
```

The rest of the file stays as it was.

Now `bin/rails home_office:setup` runs the steps of every registered module, in registration order, and a module adds its own through its manifest.

The labels. Add a `nav:` section under `core:` in `config/locales/core/en.yml`:

```yaml
nav:
  groups:
    admin: Admin
  home: Home
  preferences: Preferences
  theme: Theme
  users: Users
```

Copy the Italian twins from `it.yml`. The manifest passes these keys as literal `label_key:` and `group_key:` arguments, and the sidebar translates them later, so i18n-tasks finds no call to `t()` with them. A scanner that i18n-tasks provides, the `PatternMapper`, reads them. Add it at the end of `config/i18n-tasks.yml`, after the commented examples of it:

```yaml
# config/i18n-tasks.yml (at the end)
# Locale keys passed as literal `*_key:` arguments, translated later by the code
# that reads them. Only the names listed: other `_key:` arguments, such as an
# association's `foreign_key:`, are not locale keys.
<% I18n::Tasks.add_scanner "I18n::Tasks::Scanners::PatternMapper",
  only: %w[*.rb],
  patterns: [['\b(?:label|group)_key:\s*%{key}', "%{key}"]] %>
```

The file goes through ERB before it is read as YAML, so the tag runs and leaves an empty line. Each string after one of the listed names counts as a use of that key. That adds a case to the rule of chapter 1: a key written out as one of these arguments needs nothing more, and an argument with a new name goes in the list.

Run `bundle exec i18n-tasks normalize` and `bin/rails test`.

Optionally, run `bin/ci`. It passes.

Commit: `Add the module manifest and registry`.

## 10. The theme choice

The stylesheet of chapter 2 follows the browser's color scheme, unless the `<html>` element carries a `data-theme` attribute: then that theme wins. So the server must put the attribute on the page when the user chose a theme, and leave it off when the choice is "automatic".

Three things make this work:

- The page renders `data-theme` from the effective preferences.
- A `theme` cookie mirrors the stored choice. The sign-in page has no user to ask, so it reads the cookie. For a visitor who switches theme before signing in, the cookie is the only place where that choice is remembered.
- Turbo keeps pages in a cache for the back button. A cached page brings back the theme it had when it was cached, so a small controller re-applies the cookie whenever a page is shown.

Write the test first, [`test/controllers/themes_controller_test.rb`](../files/04-preferences-and-shell/test/controllers/themes_controller_test.rb). It covers a visitor's choice staying in the cookie, a signed-in user's choice being stored and mirrored, the rejection of anything but `light` and `dark`, the cookie going away on "Automatic", and a hostile cookie being ignored. One example:

```ruby
# test/controllers/themes_controller_test.rb (one example)
it "ignores a hostile cookie on the sign-in page" do
  cookies[:theme] = %("><script>alert(1)</script>)
  get new_session_path
  assert_select "html[data-theme]", count: 0
  assert_select "script", text: /alert/, count: 0
end
```

Copy the file. It fails.

The endpoint the header switch will call:

```ruby
# config/routes.rb (a new line, after the preferences)
resource :theme, only: :update
```

```ruby
# app/controllers/themes_controller.rb
class ThemesController < ApplicationController
  allow_unauthenticated_access

  def update
    theme = params[:theme].to_s
    return head :unprocessable_content unless User::Preferences::THEMES.include?(theme)

    Current.user&.update!(theme:) if authenticated?
    cookies[:theme] = {value: theme, expires: 1.year, same_site: :lax}
    head :no_content
  end
end
```

- A visitor may switch the theme too, so the action allows unauthenticated access. `allow_unauthenticated_access` only lifts the requirement; the session is not loaded until something asks, and `authenticated?` is what asks. Without that call, `Current.user` would be `nil` in this action even for a signed-in user.
- The cookie has no `httponly` flag, because the controller below reads it from JavaScript.
- The response has no body: the page already changed itself, and the request only saves the choice.

The helper that renders the attribute goes into `Core::ThemeHelper`, which chapter 3 created for the Theme page:

```ruby
# app/helpers/core/theme_helper.rb (a new method, above render_preview_example)
# No attribute means automatic: the stylesheet follows the browser's color scheme
def theme_attributes
  effective_preferences.theme ? {"data-theme" => effective_preferences.theme} : {}
end
```

The concern of step 4 has to pass the cookie to the preferences object and mirror the stored choice back into it.

Make three changes in `app/controllers/concerns/request_preferences.rb`. In `effective_preferences`, add the theme cookie:

```ruby
# app/controllers/concerns/request_preferences.rb (in effective_preferences)
browser_time_zone: browser_time_zone,
browser_theme: cookie_text(:theme)
```

In `use_effective_preferences`, call the mirror first:

```ruby
# app/controllers/concerns/request_preferences.rb (in use_effective_preferences)
remember_detected_time_zone
mirror_theme_cookie
```

And add the method itself, after `remember_detected_time_zone`:

```ruby
# app/controllers/concerns/request_preferences.rb (a new private method)
# The cookie lets pages without a user (the sign-in page) start in the right theme
def mirror_theme_cookie
  return unless Current.user

  if Current.user.theme
    cookies[:theme] = {value: Current.user.theme, expires: 1.year, same_site: :lax} unless cookies[:theme] == Current.user.theme
  else
    cookies.delete(:theme)
  end
end
```

The cookie is written only when it differs, and deleted when the user goes back to "Automatic".

The controller that re-applies the cookie after Turbo shows a cached page:

```javascript
// app/javascript/controllers/theme_controller.js
import { Controller } from "@hotwired/stimulus"

// Turbo leaves <html> attributes alone, and a cached page would bring back the theme it was cached
// with. The theme cookie always holds the current choice (the server mirrors the stored one into it),
// so it is the source of truth in the browser; no cookie means automatic.
export default class extends Controller {
  connect() {
    const choice = document.cookie.match(
      /(?:^|; )theme=(light|dark)(?:;|$)/
    )?.[1]
    if (choice) document.documentElement.dataset.theme = choice
    else delete document.documentElement.dataset.theme
  }
}
```

Last, the layout. Put the attribute on `<html>` and the controller on `<body>`:

```erb
<%# app/views/layouts/application.html.erb (the html and body tags) %>
<html lang="<%= I18n.locale %>" <%= tag.attributes(theme_attributes) %>>
```

```erb
<body data-controller="time-zone theme">
```

Run `bin/rails test`. Then open the preferences page, choose Dark and save: the page turns dark, and stays dark on the sign-in page after you sign out.

Optionally, run `bin/ci`. It passes.

Commit: `Add the theme choice, its cookie mirror and the switch endpoint`.

## 11. The shell

Now the frame. Chapter 2 built its pieces: a skip link, the notice shown without JavaScript, the header, the clock, the theme switch, the sidebar and the live region. The layout assembles them, the manifests of step 8 fill the sidebar, and the pages keep only their own content.

Write the tests first. Four files, to copy:

- [`test/integration/sidebar_navigation_test.rb`](../files/04-preferences-and-shell/test/integration/sidebar_navigation_test.rb) checks what the sidebar holds for a member, an administrator and a visitor, and in which order.
- [`test/system/shell_test.rb`](../files/04-preferences-and-shell/test/system/shell_test.rb) is the big one: the skip link, the landmarks, the sidebar at each width, the menu panel and its focus, the theme switch from the keyboard, no fetch of a link's page while the pointer rests on it, the page in both themes with axe, the clock, and the header that stays in view while the page scrolls.
- Two existing files that gain an example each, so copy them over yours: in [`test/controllers/home_controller_test.rb`](../files/04-preferences-and-shell/test/controllers/home_controller_test.rb), that the page links to the preferences; in [`test/controllers/admin/themes_controller_test.rb`](../files/04-preferences-and-shell/test/controllers/admin/themes_controller_test.rb), that the Theme page renders in the theme the user chose and has the shell once.

Read the last one: "once" is the point of a shell.

```ruby
# test/controllers/admin/themes_controller_test.rb (one example)
it "has the shell once: one header, one sidebar, one main, and the entry in the navigation for admins only" do
  sign_in_as users(:admin)
  get admin_theme_path
  assert_select "header", 1
  assert_select "nav#sidebar", 1
  assert_select "main", 1
  assert_select "nav a[href='#{admin_theme_path}']", text: I18n.t("core.nav.theme")
  sign_in_as users(:member)
  get root_path
  assert_select "nav a[href='#{admin_theme_path}']", 0
end
```

Copy the files and run the integration tests: they fail.

The sidebar needs its entries as data. A helper reads the manifests and builds them:

```ruby
# app/helpers/core/navigation_helper.rb
module Core::NavigationHelper
  # Manifest order, consecutive items of one group joined under its title
  def navigation_groups
    return [] unless Current.user

    Core::Modules.navigation(admin: Current.user.admin?).chunk_while { |a, b| a.group_key == b.group_key }.map do |chunk|
      Core::UI::SidebarComponent::Group.new(chunk.first.group_key && t(chunk.first.group_key), chunk.map { |item| sidebar_item(item) })
    end
  end

  # Links kept beside the account box at the bottom of the sidebar
  def navigation_footer_items
    return [] unless Current.user

    Core::Modules.navigation(admin: Current.user.admin?, placement: :footer).map { |item| sidebar_item(item) }
  end

  private

  def sidebar_item(item)
    Core::UI::SidebarComponent::Item.new(t(item.label_key), public_send(item.route), item.icon)
  end
end
```

- `chunk_while` puts neighbors with the same group key into one group. Entries without a group form a group with no title, and the administration entries form the group called "Admin".
- The manifest stores the route as a symbol, `:root_path`, and `public_send` calls the route helper of that name.
- A visitor has no user, so no entries, and the layout draws no sidebar for them.

Now the layout. Change the `<html>` tag and replace everything from `<body>` on, the flash messages included:

```erb
<%# app/views/layouts/application.html.erb (the html tag) %>
<html lang="<%= I18n.locale %>" data-controller="page-focus" <%= tag.attributes(theme_attributes) %>>
```

```erb
<%# app/views/layouts/application.html.erb (everything from the body tag on) %>
  <body class="bg-base-200" data-controller="time-zone theme">
    <%= render Core::UI::SkipLinkComponent.new(target: "main-content") %>
    <%= render Core::UI::NoscriptNoticeComponent.new %>
    <div class="noscript:hidden min-h-screen xl:ps-64"
      <%= tag.attributes(data: {controller: ("sidebar" if navigation_groups.any?), action: "keydown.esc->sidebar#close turbo:before-cache@document->sidebar#hide"}) %>>
      <%= render(Core::UI::HeaderComponent.new(page_title: content_for(:title), menu: navigation_groups.any?)) do %>
        <% if authenticated? %>
          <%= render Core::UI::ClockComponent.new(zone: Time.zone.name, date_format: effective_preferences.date_format, time_format: effective_preferences.time_format, locale: I18n.locale.to_s) %>
        <% end %>
        <%= render Core::UI::ThemeSwitchComponent.new(url: theme_path) %>
      <% end %>
      <%= render(Core::UI::SidebarComponent.new(groups: navigation_groups, footer_items: navigation_footer_items, current_path: request.path)) do %>
        <% if authenticated? %>
          <p class="text-sm break-all"><%= Current.user.email_address %></p>
          <p class="text-sm text-base-content/70 mb-2"><%= t("users.roles.#{Current.user.role}") %></p>
          <%= form_with url: session_path, method: :delete do %>
            <%= render(Core::UI::ButtonComponent.new(type: :submit, variant: :ghost)) { t("core.nav.sign_out") } %>
          <% end %>
        <% end %>
      <% end %>
      <main id="main-content" tabindex="-1" data-sidebar-target="page" class="px-5 py-8 focus:outline-none">
        <%# Always present, so that a refresh that adds the first notice updates the page instead of rebuilding it %>
        <div id="flash">
          <% flash.each do |kind, message| %>
            <%= render Core::UI::FlashComponent.new(kind:, message:) %>
          <% end %>
        </div>
        <%= yield %>
      </main>
    </div>
    <%= render Core::UI::LiveRegionComponent.new %>
  </body>
</html>
```

The `<head>` stays as it is. What each part does:

- `data-controller="page-focus"` on `<html>` is the controller of chapter 2 that moves focus to the page's heading after every Turbo visit. Without it, focus would stay on `<body>` after a Turbo visit.
- The skip link is the first focusable element and jumps to `main-content`. The `<main>` has `tabindex="-1"` so that the skip link and scripts can focus it, and `focus:outline-none` because a ring around the whole page looks really ugly.
- The notices are drawn inside `<div id="flash">`, which is there even when there are none, so the layout has the same structure with or without them. Chapter 7 refreshes pages in place, and a refresh that brings the first notice must update the page, not rebuild it.
- Without JavaScript the interface cannot work, so the container carries `noscript:hidden` and the notice component takes its place. Step 12 tests it.
- From the `xl` breakpoint (1280 pixels) up, the sidebar is always visible and the content leaves room for it with `xl:ps-64`. Below it, the sidebar is a panel that the menu button in the header opens. The `sidebar` controller manages the panel: Escape closes it, `turbo:before-cache` closes it before Turbo takes a snapshot, and while it is open the header and `<main>` are inert, so Tab stays inside it.
- The `sidebar` controller is attached only when there is something to show: a visitor gets no menu button and no sidebar.
- The header gets the page name from `content_for(:title)`, the same title the page's `<title>` uses. The clock is drawn only for a signed-in user, because it needs their zone and formats. The theme switch is for everyone: it is how a visitor changes the theme before signing in, and the controller saves the choice with a `PATCH` to `theme_path`, the endpoint of step 9.
- The account box, with the user's email, role and sign-out button, goes in the block passed to the sidebar, below the entries.
- The live region is one persistent element for announcements to screen readers. Nothing writes to it yet.

The home page no longer needs its links: the Users and Theme entries live in the sidebar, and so does the sign-out button.

Replace the view with the heading and the signed-in line:

```erb
<%# app/views/home/show.html.erb %>
<div>
  <h1 class="text-3xl font-bold"><%= t(".title") %></h1>
  <p class="my-4"><%= t(".signed_in_as", email: Current.user.email_address) %></p>
</div>
```

The sign-out button in the account box has its label under `core.nav`. Add it to the `nav:` section of `config/locales/core/en.yml`:

```yaml
sign_out: Sign out
```

Copy its Italian twin from `it.yml`.

Delete the keys `sign_out`, `theme` and `users` under `home.show` from both locale files: no view uses them anymore, and i18n-tasks would report them as unused. What stays under `home.show` is `signed_in_as` and `title`.

Run `bundle exec i18n-tasks normalize`, `bin/rails test` and `bin/rails test:system`.

Then look at it. Sign in as an administrator and as a member, and compare the sidebars. Narrow the window below 1280 pixels, open the menu, and press Escape. Press Tab from the top of a page and check that the first stop is the skip link.

If you don't see the sidebar restart the server and try again.

Optionally, run `bin/ci`. It passes.

Commit: `Add the shell: layout, header, sidebar and navigation`.

## 12. The Content Security Policy and the JavaScript-off check

A Content Security Policy tells the browser which sources a page may load and run. If an attacker manages to inject a script into a page, a strict policy stops it from running. The application has no inline scripts or styles, so it can use a strict one.

Replace the contents of `config/initializers/content_security_policy.rb`:

```ruby
# config/initializers/content_security_policy.rb
# Own origin only, no inline script or style: Rails adds the per-request nonce to the importmap,
# stylesheet and Turbo tags (csp_meta_tag lets Turbo pass it on to its own progress bar style).
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src :self
    policy.font_src :self
    policy.img_src :self, :data
    policy.object_src :none
    policy.base_uri :self
    policy.form_action :self
    policy.frame_ancestors :none
    policy.script_src :self
    policy.style_src :self
    policy.connect_src :self
  end

  config.content_security_policy_nonce_generator = ->(request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src style-src]
end
```

- Everything is limited to the application's own origin (`'self'`). Images may also be `data:` URLs.
- `object_src :none`, `frame_ancestors :none` and `base_uri :self` close doors the application does not use: plugins, framing by another site, and a rewritten `<base>`.
- `form_action :self` means a form can only post to the application.
- Every request gets a new random nonce, added to the `script-src` and `style-src` directives and to the matching tags. The layout already has `csp_meta_tag`, which lets Turbo pass the nonce on to the style of its progress bar.
- There is no `unsafe-inline` and no `unsafe-eval`.

The first test, [`test/integration/content_security_policy_test.rb`](../files/04-preferences-and-shell/test/integration/content_security_policy_test.rb), checks the header and that each request gets a new nonce. Copy it and run `bin/rails test`.

A header check does not prove that a page works under the policy. The browser does the enforcing, so a system test has to ask it. A small module records the violations that the browser reports, and every system test fails if it recorded any:

```ruby
# test/support/csp_assertions.rb
module CspAssertions
  KEY = "cspViolations"

  # Kept in sessionStorage: a full page load starts a new document, and a plain array would only
  # hold what the last page did
  # The browser outlives a test, and every test registers the script again: install the listener once
  RECORDER = <<~JS
    if (!window.__cspRecorderInstalled) {
      window.__cspRecorderInstalled = true
      document.addEventListener("securitypolicyviolation", (e) => {
        const seen = JSON.parse(sessionStorage.getItem("#{KEY}") || "[]")
        seen.push(e.violatedDirective + " " + e.blockedURI)
        sessionStorage.setItem("#{KEY}", JSON.stringify(seen))
      })
    }
  JS

  # Listens in every page the browser opens, including before the first script of the page runs
  def record_csp_violations
    page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: RECORDER)
  end

  def csp_violations
    evaluate_script("JSON.parse(sessionStorage.getItem('#{KEY}') || '[]')")
  end

  def clear_csp_violations
    execute_script("sessionStorage.removeItem('#{KEY}')")
  end

  def assert_no_csp_violations
    assert_empty csp_violations, "Content Security Policy blocked: #{csp_violations.inspect}"
  rescue Selenium::WebDriver::Error::WebDriverError
    nil # no page was loaded (or scripting is off)
  end
end
```

- The browser fires a `securitypolicyviolation` event on the document for every blocked resource. The recorder script is registered with the DevTools protocol to run in every new document before the page's own scripts, and it stores the violations in `sessionStorage`, which survives page loads in the same tab.
- If no page was loaded, or JavaScript is off, there is nothing to ask, and `assert_no_csp_violations` returns quietly.

Wire the module into the base class of the system tests, `test/application_system_test_case.rb`: include it, record in `setup`, and assert in `before_teardown`:

```ruby
# test/application_system_test_case.rb (the changes)
class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  include AxeAssertions
  include LayoutAssertions
  include CspAssertions

  # ...the driver, as it was

  # A test that resizes the window must not leave the next one narrow
  setup do
    page.current_window.resize_to(1400, 1400)
    record_csp_violations
  end

  # Before Capybara resets the session: afterwards the page is about:blank and cannot be asked
  def before_teardown
    assert_no_csp_violations
  ensure
    super
  end
```

Keep the rest of the class, `small_screen` and `sign_in_through_form` included.

The recorder guards every other system test, so it gets its own test, [`test/system/csp_recorder_test.rb`](../files/04-preferences-and-shell/test/system/csp_recorder_test.rb). The test injects an inline script on purpose and checks that the violation is recorded and survives two page loads. Copy it.

The last check of the shell is that the page behaves without JavaScript. [`test/system/no_javascript_test.rb`](../files/04-preferences-and-shell/test/system/no_javascript_test.rb) registers a second Chrome driver with JavaScript switched off, loads the sign-in page and checks that only the notice is there. Copy it. The example:

```ruby
# test/system/no_javascript_test.rb (the example)
it "shows only the notice on the sign-in page" do
  visit new_session_path
  assert_selector "h1", text: I18n.t("core.ui.noscript.title")
  assert_no_selector "main", visible: :visible
  assert_no_selector "form", visible: :visible
end
```

Run `bin/rails test:system`.

Every earlier system test now also asserts that the browser blocked nothing, so a `style="..."` attribute or an inline script anywhere in the application fails the suite.

One more production setting belongs with this step. The Theme page of chapter 3 renders every component preview on the server, so production must know where the previews are, while the public preview routes stay off.

Add this at the top of the `configure` block of `config/environments/production.rb`:

```ruby
# config/environments/production.rb (the first lines of the block)
Rails.application.configure do
  # The Theme page renders the component previews on the server too; `enabled` stays false, so the
  # public /rails/view_components routes do not exist
  config.view_component.previews.paths = [Rails.root.join("test/components/previews").to_s]
  # ViewComponent adds the previews to the autoload paths only when `enabled` is true, and the classes that
  # the previews use (ExampleUser) live next to them
  config.autoload_paths << Rails.root.join("test/components/previews")
```

The second line is there because ViewComponent adds the previews to the autoload paths only when previews are enabled. In production it loads the preview files by itself, but a class that they use, such as `ExampleUser`, would not be found, and the Theme page would fail with a `NameError`.

[`test/integration/production_previews_test.rb`](../files/04-preferences-and-shell/test/integration/production_previews_test.rb) starts the application in production mode twice. It checks that the previews load together with the classes they use, and that the public preview routes do not exist. Copy it. It takes a few seconds.

Run `bin/rails test` and `bin/rails test:system`.

Optionally, run `bin/ci`. It passes.

Commit: `Add the Content Security Policy and the JavaScript-off check`.

## 13. Focus after signing in

One more test, small but easy to break. After signing in, Turbo shows the home page and the `page-focus` controller of chapter 2 moves focus to the heading. A heading is not a control, so the browser must not draw a focus ring around it.

Add this example to `test/system/authentication_test.rb`, after the keyboard sign-in:

```ruby
# test/system/authentication_test.rb (a new example)
it "puts focus on the heading after signing in, without a ring around it" do
  visit new_session_path
  page.send_keys users(:admin).email_address, :tab, TEST_PASSWORD, :enter
  assert_selector "h1", text: I18n.t("home.show.title")
  assert_equal "H1", evaluate_script("document.activeElement.tagName")
  assert_equal "none", evaluate_script("getComputedStyle(document.activeElement).outlineStyle")
end
```

Run `bin/rails test:system`.

Optionally, run `bin/ci`. It passes.

Commit: `Test that the heading focused after sign-in has no ring`.

## 14. Final checks

Run `bin/ci`.

The checks below change the preferences of the demo users: language, formats, time zone and theme. They give the same results from a development database in its seeded state, so it is a good idea to reset it first. Stop the server if it is running: the reset replaces the database file, and a running server keeps using the old one. The reset deletes every record, so skip it if you want to keep your data, and expect that some checks need adjusting.

```bash
bin/rails db:reset
```

Start the server again, then do what the tests cannot:

- Sign in as `demo-admin@example.com` and as `demo-user@example.com`. The sidebars differ: the administrator has the Admin group with Users and Theme. Both have Home at the top and Preferences at the bottom.
- Open Preferences, choose Italiano, a 24-hour clock and your own time zone, and save. The page, the confirmation and the clock in the header follow.
- Open Lookbook and look at the examples of Date field, in both themes: the weekday and the date are written above the field, in the format of your preferences (the example uses the default of the browser's language).
- Switch the theme with the header button, using only the keyboard. Reload, and sign out: the sign-in page keeps the theme.
- Set the theme to Automatic on the preferences page and change your system's color scheme: the application follows it.
- Narrow the window to a phone's width. The sidebar disappears behind the menu button; open it, press Escape, and check that focus returns to the button.
- Press Tab from the top of a page: the first stop is the skip link, and the focus ring is always visible on controls.
- Open the browser's console on every page: no Content Security Policy errors.

Those checks changed the preferences of the demo users. Reset the development database again if you want the next chapter to start from the seeded state. Stop the server first, and start it again when you need it:

```bash
bin/rails db:reset
```

## Checkpoint

Where you are: [`files/04-preferences-and-shell/`](../files/04-preferences-and-shell/) holds the 60 files of this chapter.

`bin/ci` passes. Every user can set their language, formats, time zone and theme; the server follows the browser where they have not; the layout is the shell, with the sidebar fed by the module manifests; a strict Content Security Policy is enforced and tested.

Next: [Chapter 5](05-entities-and-events.md) adds the planner module's first records: the shared entity and the events, with forms.
