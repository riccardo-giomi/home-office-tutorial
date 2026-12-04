# 15 - MCP server

An AI agent can already read your plans if you paste them into a chat. This chapter lets it do that by itself, and change them too, through one endpoint of the application.

The endpoint implements [MCP](https://modelcontextprotocol.io), the Model Context Protocol. MCP is a small convention on top of JSON-RPC: a client posts a JSON message such as "list your tools" or "call the tool `list_items` with these arguments", and the server answers with JSON. The client is an agent, or the program that runs it. A tool is a function with a name, a description and a schema of arguments, so the agent can see what it may request.

Nothing can come in without an access token, and the user decides what a token may do: read and write, or only read.

The chapter has three parts. The first prepares the application: a Settings page, and four pieces of the controllers that the tools also need, so the tools do not copy them. The second adds the access tokens and the endpoint. The third adds the nine tools.

## What you will have at the end

- A Settings page of cards, with Preferences below it and a page of access tokens next to it.
- `Core::TitleMatch`, `Planner::ItemRef`, `Planner::Recurrence::Create` and `Planner::Item.editable_attributes`: pieces of the controllers, now shared with the tools.
- `Core::McpToken`: a token that is shown once, stored as a SHA-256 digest, with a read-only choice. Its pages, with a Copy button.
- `McpController`, the endpoint (`POST /mcp`), and the tool registry that every module feeds through its manifest.
- Nine tools: `overview`, `list_items`, `get_item`, `create_item`, `update_items`, `trash_items`, `restore_items`, `link_items` and `unlink_items`.
- Tests for all of it, including the proof that a read-only token reaches no tool that writes, and that a change made by a tool reaches the open home pages.

## The files for this chapter

Every file this chapter adds or changes is in [`files/15-mcp-server/`](../files/15-mcp-server/), at the same path it has in the application: 79 files.

The text shows the parts that teach something and links most tests. When in doubt, compare your file with the copy there.

Some files grow over two or more steps: the routes, the manifests, the locale files, the Settings page. The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter. Where a test file in `files/` has examples for a later step, the text says which ones to leave out for now.

The Italian texts: the first time a step adds texts, copy their Italian twins from [`core/it.yml`](../files/15-mcp-server/config/locales/core/it.yml) into your own file, and run `bundle exec i18n-tasks normalize`. The twins have the same names as the English keys. The tools themselves use English only, so they have no locale files.

## Decisions of this chapter

- A token has one choice, made when it is created: read only or read and write. It has no expiry and cannot be edited. A user who wants something else revokes it and makes another one.
- An agent can move things to the trash and take them out again. It can never delete for good, empty the trash, or touch users, tokens or preferences.
- Series: an agent can make one, change one occurrence, change all of them (never the day or the rule), and trash one occurrence or all of them. It cannot split a series or change its rule. The repeat fields are the ones of the event form, not an RRULE text, because the rule parser accepts only the rules the application offers.
- Nine tools named after tasks, not one tool for each page, and compact answers: nothing that is null or the default is sent, batches have at most 50 operations, and the number of queries does not grow with the number of items.
- Everything goes through the user of the token. Another user's record is "not found", never "forbidden".
- A token is `ho_` and 64 hexadecimal characters. Only its SHA-256 is stored, and it is never logged or echoed.
- The endpoint has no sessions and no streams: a POST, a JSON answer. A new server object is built for each request with only the tools that the token may use.
- Dates are ISO 8601 (`2026-10-11`), clock times are `HH:MM` in the time zone of the user, and the zone is named once in each answer.
- The tools write through the models, so a change by a tool reaches the open home pages of the user like any other (chapter 14).

---

## 1. The Settings page

The sidebar has a footer entry that leads straight to the preferences. This chapter adds a second thing to set, the access tokens, so the entry becomes "Settings" and leads to a page of cards, like the Trash page: one card for Preferences now, one for the tokens in a later step.

The tests first. Open [`test/controllers/settings_controller_test.rb`](../files/15-mcp-server/test/controllers/settings_controller_test.rb) and copy it, leaving out for now the example about the tokens card: this step has one card only. The other example, with the title and the one card, is:

```ruby
# test/controllers/settings_controller_test.rb (the examples of this step)
require "test_helper"

class SettingsControllerTest < ActionDispatch::IntegrationTest
  before { users(:member).update!(locale: "en") }

  it "sends anonymous visitors to sign in" do
    get settings_path
    assert_redirected_to new_session_path
  end

  it "shows a card for Preferences" do
    sign_in_as users(:member)
    get settings_path
    assert_response :success
    assert_select "title", "Settings | Home Office"
    assert_select "h1", "Settings"
    assert_select "ul[aria-label='Settings'] > li", 1
    assert_select "a[href='#{edit_preferences_path}']", text: /Preferences/
  end

  it "has no link back home, the sidebar is the way" do
    sign_in_as users(:member)
    get settings_path
    assert_select "main a", text: /Back/, count: 0
  end
end
```

Five existing tests change, because the entry and the address change. Replace them with their copies in `files/`, or make the edits:

- [`test/controllers/preferences_controller_test.rb`](../files/15-mcp-server/test/controllers/preferences_controller_test.rb): two new examples (the address is `/settings/preferences` and has a way back to Settings, and the sidebar entry is named Settings), and the "shape of the page" example now expects "Back to settings" and no "Back to home".
- [`test/controllers/home_controller_test.rb`](../files/15-mcp-server/test/controllers/home_controller_test.rb): the home page links to `settings_path`, not `edit_preferences_path`.
- [`test/integration/sidebar_navigation_test.rb`](../files/15-mcp-server/test/integration/sidebar_navigation_test.rb) and [`test/models/core/modules_test.rb`](../files/15-mcp-server/test/models/core/modules_test.rb): "Settings" instead of "Preferences", `settings_path` instead of `edit_preferences_path`.
- [`test/system/shell_test.rb`](../files/15-mcp-server/test/system/shell_test.rb): the clicks on the sidebar entry reach the Settings page first. The last example clicks the Preferences card to get to the page, and going back leads to Settings, not to the home page.

Run them:

```bash
bin/rails test test/controllers test/integration test/models/core/modules_test.rb
```

They fail: there is no Settings page.

The routes.

In `config/routes.rb`, replace the line of `resource :preferences` with:

```ruby
# config/routes.rb
resource :settings, only: :show
# The address of the preferences page ends in /preferences, not in /edit.
resource :preferences, only: %i[edit update], path: "settings/preferences", path_names: {edit: ""}
```

`path_names: {edit: ""}` removes `/edit` from the address of the form. The helpers keep their names, `edit_preferences_path` and `preferences_path`, so no link in the application changes.

The controller is a copy of the one of the Trash page in spirit. At this step it has nothing to load:

```ruby
# app/controllers/settings_controller.rb
# The Settings page: a card for each group of related options.
#
# E.g. MCP tokens, preferences.
class SettingsController < ApplicationController
  def show
  end
end
```

The view, with the same components as the Trash page:

```erb
<%# app/views/settings/show.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
  <p class="mb-4"><%= t(".intro") %></p>
  <%= render(Core::UI::CardGridComponent.new(label: t(".list"))) do |grid| %>
    <% grid.with_card do %>
      <%= render Core::UI::CardLinkComponent.new(href: edit_preferences_path, title: t(".preferences.title"), caption: t(".preferences.caption"), lines: []) %>
    <% end %>
  <% end %>
</div>
```

The Preferences page leads back to Settings now, and has no link home.

In `app/views/preferences/edit.html.erb`, change the header:

```erb
<%# app/views/preferences/edit.html.erb %>
<%= render Core::UI::PageHeaderComponent.new(title: t(".title"), back_href: settings_path, back_label: t("settings.back")) %>
```

The sidebar entry. In `app/models/core/manifest.rb`, the navigation item of the footer:

```ruby
# app/models/core/manifest.rb
Core::NavItem.new(label_key: "core.nav.settings", route: :settings_path, icon: :cog, placement: :footer),
```

The texts. In `config/locales/core/en.yml`: `core.nav.preferences` becomes `core.nav.settings: Settings`, `preferences.back` goes, and these are new:

```yaml
# config/locales/core/en.yml (new keys)
en:
  settings:
    back: Back to settings
    show:
      intro: Choose what to set up.
      list: Settings
      preferences:
        caption: Language, dates, time zone and theme.
        title: Preferences
      title: Settings
```

Copy the Italian twins, run `bundle exec i18n-tasks normalize`, and run the tests again. They pass. Optionally, run `bin/ci`.

Commit: `Add the Settings page and put Preferences below it`.

## 2. Share four pieces of the controllers

The tools do what the controllers do, with the same rules, so they must not copy the code of the controllers. (The controllers of this application serve pages, but nothing in them depends on that: they could serve JSON as well.) Four pieces of the controllers move to places where both can use them: the title match of the link picker, the lookup of an item, the creation of a series and the list of editable fields. Each move changes no behavior, and the tests of the controllers that exist are the safety net.

### The title match

A person finds a record to link by typing a part of its title (chapter 11). An agent will do the same with `list_items`. The LIKE query with its escaping is in `Core::LinkCandidates` now, so this step moves it to one place.

The test, [`test/models/core/title_match_test.rb`](../files/15-mcp-server/test/models/core/title_match_test.rb): `%`, `_` and `\` are taken as the letters they are, a blank term changes nothing, and the match ignores the case. Copy it and run it: `Core::TitleMatch` does not exist.

```ruby
# app/models/core/title_match.rb
# Searches in entity titles.
#
# The one place that escapes LIKE for a title search. The link picker and the
# list of the MCP tools use it.
module Core::TitleMatch
  # Returns the scope with only the records whose title holds the term.
  #
  # A blank term returns the scope as it is. `%`, `_` and `\` are taken as the
  # letters they are, not as wildcards.
  def self.apply(scope, term)
    term = term.to_s.strip
    return scope if term.empty?

    scope.where(scope.arel_table[:title].matches("%#{escaped(term)}%", "\\"))
  end

  def self.escaped(term) = term.gsub(/[\\%_]/) { |char| "\\#{char}" }
  private_class_method :escaped
end
```

`Core::LinkCandidates` calls it instead of building the condition itself.

In `app/models/core/link_candidates.rb`, in `found`, replace the line that builds the `matches` condition with:

```ruby
# app/models/core/link_candidates.rb (in found)
scope = Core::TitleMatch.apply(scope, @term)
```

and delete the private method `escaped` at the end of the class.

Run the new test, the test of `LinkCandidates` and the links controller test. The tests of the link picker are the safety net: they pass before and after.

### The item lookup

A page names an item by an address: `/planner/events/12` for an item, `/planner/series/7/occurrences/2026-11-03` for an occurrence of a series. The occurrence may have no row yet, and the code that finds it (and saves it when a change makes it matter, once even if two requests arrive together) is in `Planner::ItemLookup`, a concern included by the item controllers (`app/controllers/concerns/planner/item_lookup.rb`), and in `OccurrencesController`.

An agent has no address. It identifies an item by a short text: `123` for an item, `s7@2026-11-03` for the occurrence of series 7 on the date its rule gave. The same text identifies an occurrence before and after it is saved. This step moves the lookup into `Planner::ItemRef`, so the pages and the tools find things in the same way.

Start with the test, [`test/models/planner/item_ref_test.rb`](../files/15-mcp-server/test/models/planner/item_ref_test.rb).

It checks a row, an unsaved occurrence, the row once the occurrence is saved (same text), a date that the rule does not give, an excluded date, a trashed row, another user's id, garbage text, and `changing` running again on the row that won when another request saved the occurrence first.

Copy it and run it; it fails.

```ruby
# app/models/planner/item_ref.rb
# Identifies an item, including unsaved occurrences.
#
# `"123"` is the id of an item. `"s7@2026-11-03"` is the occurrence of series 7
# on the date its rule gave it: unsaved until something changes it, a row
# afterwards, and the same name for both.
#
# The controllers identify an occurrence by its address (the concern ItemLookup
# calls `find`), and the MCP tools identify it by this text. Everything is
# looked up through the user: what is not theirs, not kept or not an occurrence
# is nil.
module Planner::ItemRef
  OCCURRENCE = /\As(\d+)@(\d{4}-\d{2}-\d{2})\z/

  HELP = "A ref is an item id such as 123, or s<series id>@YYYY-MM-DD for one occurrence of a repeating event, such as s7@2026-11-03. " \
    "Things in the trash are not found by ref; list them with list_items trashed: true."

  # Returns the item the text identifies, or nil.
  def self.resolve(user, ref)
    text = ref.to_s.strip
    if (match = OCCURRENCE.match(text))
      find(user, series_id: match[1].to_i, on: Date.strptime(match[2], "%Y-%m-%d"))
    elsif /\A[1-9]\d*\z/.match?(text)
      find(user, id: text.to_i)
    end
  rescue Date::Error
    nil
  end

  # Returns an item by its id, or the occurrence of a series on a date, or nil.
  def self.find(user, id: nil, series_id: nil, on: nil)
    return Planner::Item.owned_by(user).kept.includes(:entity).find_by(id:) unless series_id

    series = Planner::Series.owned_by(user).kept.find_by(id: series_id) or return
    item = series.occurrence(on)
    item unless item&.persisted? && item.trashed?
  end

  # Yields the item to the block that changes it.
  #
  # When the item was unsaved and another request saved it first, yields the
  # row that won, and the block runs again on that one.
  def self.changing(item)
    yield item
  rescue ActiveRecord::RecordNotUnique
    raise if item.persisted?

    yield item.series.occurrence(item.occurrence_on)
  end
end
```

`find` is what the controllers use, and it takes the id or the series and the date. `resolve` is for the tools: it takes the text, and anything that is not an item of the user, not kept or not an occurrence is `nil`, never an exception and never someone else's record. `changing` is the method of the same name in `Planner::ItemLookup`, moved here.

`Planner::ItemLookup` becomes a thin wrapper around `ItemRef`. In `app/controllers/concerns/planner/item_lookup.rb`, replace the body of `find_item`, and let `changing` call the method of `ItemRef`:

```ruby
# app/controllers/concerns/planner/item_lookup.rb (find_item)
def find_item
  # Only the path identifies an item, never the query string. A path with a
  # series id identifies an occurrence of that series; any other, an item.
  id_candidates = request.path_parameters
  item = if id_candidates.key?(:series_id)
    Planner::ItemRef.find(Current.user, series_id: id_candidates[:series_id], on: Date.iso8601(id_candidates[:occurrence_on].to_s))
  else
    Planner::ItemRef.find(Current.user, id: id_candidates[:item_id])
  end
  item || raise(ActiveRecord::RecordNotFound)
rescue Date::Error
  raise ActiveRecord::RecordNotFound
end

# Yields the item to the block that changes it (Planner::ItemRef.changing).
def changing(item, &) = Planner::ItemRef.changing(item, &)
```

and in `app/controllers/planner/occurrences_controller.rb` the `set_item` method:

```ruby
# app/controllers/planner/occurrences_controller.rb
def set_item
  @item = Planner::ItemRef.find(Current.user, series_id: params[:series_id], on: Date.iso8601(params[:on])) ||
    raise(ActiveRecord::RecordNotFound)
rescue Date::Error
  raise ActiveRecord::RecordNotFound
end
```

Run the new test and the whole `test/controllers/planner` folder: the existing tests of the occurrence pages are the safety net.

### The creation of a series

When an event form has repeat fields, `EventsController#create` makes a series instead of an event. The agent needs the same, and it must follow the same rules, so the code moves to a class that sits beside `Edit` and `Delete`.

The test, [`test/models/planner/recurrence/create_test.rb`](../files/15-mcp-server/test/models/planner/recurrence/create_test.rb): a valid event and form make a series and no event, and an invalid event, an invalid rule, an event with no day and a form that does not repeat make nothing and leave the reasons in the errors.

Copy it and run it; it fails.

```ruby
# app/models/planner/recurrence/create.rb
# Makes a series from an event that repeats.
#
# The event is only the template: it is never saved, and its first occurrence
# is unsaved like the others. It sits beside Edit and Delete, so the controllers and
# the MCP tools make series the same way.
class Planner::Recurrence::Create
  # event: an unsaved Planner::Event. form: the Planner::Recurrence::Form with
  # the repeat fields.
  def initialize(event:, form:)
    @event = event
    @form = form
  end

  # Returns the saved series, or false with the reasons in the errors of the
  # event (and of the form, for the rule).
  def call
    @event.validate
    rule = @form.rule_for(@event.day) if @event.day
    return false unless @event.errors.empty? && rule

    series = Planner::Series.from_event(@event, rule)
    return series if series.save(context: :entry)

    series.errors.each do |error|
      if error.attribute == :starts_on
        @event.errors.add(:day, error.message)
      else
        @event.errors.add(:base, error.full_message)
      end
    end
    false
  end
end
```

In `app/controllers/planner/events_controller.rb`, the whole series branch of `create` becomes one call:

```ruby
# app/controllers/planner/events_controller.rb (create)
# An event that repeats makes a series, not an event.
#
# Its first occurrence is unsaved, like the others. An event made to be linked
# is always a single event, whatever the repeat fields say.
def create
  return super unless repeating?

  @item = item_class.new(item_params.merge(user: Current.user))
  if Planner::Recurrence::Create.new(event: @item, form: repeat_form).call
    return dialog_done(kind_t("created")) if in_dialog?

    return redirect_to back_path_or_default(@item), notice: kind_t("created")
  end
  render :new, status: :unprocessable_content
end
```

Run the new test and `test/controllers/planner/events_controller_test.rb`.

### One list of editable fields

Each of the three item controllers lists the fields a person may set (`permitted_attributes`), and an agent may set the same ones, no more. The list belongs to the model.

The test, [`test/models/planner/editable_attributes_test.rb`](../files/15-mcp-server/test/models/planner/editable_attributes_test.rb), pins the three lists: a todo has title, notes and priority, a task adds the day and the times, an event adds `tracks_done`. Never the owner, the state or `done_at`.

It fails: there is no `editable_attributes`.

In `Planner::Item`, the base list:

```ruby
# app/models/planner/item.rb (after self.kind)
# The fields of an item that a person or an agent may set.
#
# A kind adds its own.
def self.editable_attributes = %i[title notes priority]
```

In `Planner::Timed`, the concern shared by tasks and events, add class methods (a `class_methods` block, before `start_time`):

```ruby
# app/models/concerns/planner/timed.rb (before start_time)
class_methods do
  def editable_attributes = super + %i[day start_time end_time]
end
```

In `Planner::Event`:

```ruby
# app/models/planner/event.rb
# The fields of an event that a person or an agent may set.
def self.editable_attributes = super + [:tracks_done]
```

The controllers use it.

In `app/controllers/planner/items_controller.rb`, delete `permitted_attributes` and let `item_params` read the model:

```ruby
# app/controllers/planner/items_controller.rb
# Never user_id, state, time_zone or done_at: those are not for the form to
# set.
def item_params = params.expect(item_class.model_name.param_key => item_class.editable_attributes)
```

Delete `permitted_attributes` from `Planner::TasksController` and from `Planner::EventsController` too. Run all the tests of the four pieces together:

```bash
bin/rails test test/models test/controllers
```

Optionally, run `bin/ci`.

Commit: `Share four pieces of the controllers`.

## 3. Access tokens

The preparation is done. An agent has to prove who it is, so every request carries a token, and a token belongs to a user.

The design:

- The text of a token is `ho_` followed by 64 hexadecimal characters, 32 random bytes. It is shown once, when it is made.
- The table keeps only the SHA-256 of the text, 64 hexadecimal characters. Someone who reads the table cannot use it to come in.
- A token is `read_only` or not, a setting with the values 0 and 1, chosen when it is made.
- A token has a name, unique for each user, so the user can distinguish them when one has to be revoked.
- A deactivated user's tokens stop working at once, and reactivating the user does not bring them back: deactivating deletes them.

> **Nerd corner: why a fast hash is enough here**
>
> Passwords are stored with bcrypt, a hash that is slow on purpose, because people choose passwords that can be guessed, and a slow hash makes each guess costly. A token is 256 random bits. Nobody can guess one, with any hash, so the slowness would buy nothing, and the endpoint would pay it on every request. SHA-256 is enough, and it lets the database find the token by an index on the digest.

The tests first. Copy these files:

- [`test/db/core_mcp_tokens_constraints_test.rb`](../files/15-mcp-server/test/db/core_mcp_tokens_constraints_test.rb): the database refuses a short, a long, an upper-case and a non-hexadecimal digest, a `read_only` that is not 0 or 1, and a repeated name for one user (and allows it for two users).
- [`test/models/core/mcp_token_test.rb`](../files/15-mcp-server/test/models/core/mcp_token_test.rb): the plain token, its digest, `authenticate`, `touch_last_used`, a name that was taken a moment ago, and what deactivating a user does.
- [`test/fixtures/core/mcp_tokens.yml`](../files/15-mcp-server/test/fixtures/core/mcp_tokens.yml) and [`test/test_helpers/mcp_tokens.rb`](../files/15-mcp-server/test/test_helpers/mcp_tokens.rb): four tokens (a user with a read and write one and a read-only one, the administrator with one, a deactivated user with one). A fixture can only hold digests, so the helper has the plain texts and `McpTokens.digest` turns one into its digest. The fixture file calls it, so `test/test_helper.rb` requires the helper before the fixtures load:

```ruby
# test/test_helper.rb (after the other require_relative lines)
require_relative "test_helpers/mcp_tokens"
```

Run them:

```bash
bin/rails test test/db test/models/core/mcp_token_test.rb
```

They fail: there is no table.

The migration:

```bash
bin/rails generate migration CreateCoreMcpTokens
```

```ruby
# db/migrate/20261105120000_create_core_mcp_tokens.rb
class CreateCoreMcpTokens < ActiveRecord::Migration[8.1]
  def change
    # Only the SHA-256 of the token is kept (64 lowercase hex characters); the token itself is shown once
    create_table :core_mcp_tokens do |t|
      t.references :user, null: false, foreign_key: {on_delete: :cascade}, index: false
      t.string :name, null: false
      t.string :token_digest, null: false
      # A setting, so 0/1: a read-only token never reaches a tool that changes anything
      t.integer :read_only, null: false, default: 0
      t.datetime :last_used_at
      t.datetime :created_at, null: false

      t.check_constraint "read_only IN (0, 1)", name: "chk_core_mcp_tokens_read_only"
      t.check_constraint "length(token_digest) = 64 AND token_digest NOT GLOB '*[^0-9a-f]*'", name: "chk_core_mcp_tokens_digest"
    end
    add_index :core_mcp_tokens, :token_digest, unique: true
    add_index :core_mcp_tokens, [:user_id, :name], unique: true
  end
end
```

Your file has the timestamp that the generator gave it. Run `bin/rails standard:fix` and `bin/rails db:migrate`.

Two things in the migration are worth a look. The `GLOB` constraint requires that the digest has no character outside `0-9a-f`: with the length check, a row can only hold a SHA-256 in lower-case hexadecimal, whatever code writes it. And `index: false` on the reference is deliberate: the composite index of user and name already serves the lookups by user.

The model:

```ruby
# app/models/core/mcp_token.rb
# What an agent presents to the MCP endpoint, as `Authorization: Bearer <token>`.
#
# Only the SHA-256 of the token is stored. A token is 32 random bytes, so it is
# no password and needs no slow hash, and a leaked table gives no way in. The
# plain text exists once, on the token that was just generated.
#
# `read_only` is a setting chosen when the token is made (0 or 1): such a token
# is given only the tools that change nothing.
class Core::McpToken < ApplicationRecord
  PREFIX = "ho_"
  MAX_LENGTH = PREFIX.size + 64

  # A token used a moment ago is not written again: a busy agent would write on
  # every read.
  TOUCH_EVERY = 1.minute

  belongs_to :user
  attr_accessor :plain

  normalizes :name, with: ->(name) { name.strip }
  validates :name, presence: true, length: {maximum: 60}, uniqueness: {scope: :user_id}
  validates :read_only, inclusion: {in: [0, 1]}

  def self.digest(plain) = Digest::SHA256.hexdigest(plain)

  # Makes a token and returns it, saved if it is valid (see `persisted?`).
  #
  # `plain` is the only time the text can be read.
  def self.generate_for(user, name:, read_only:)
    plain = "#{PREFIX}#{SecureRandom.hex(32)}"
    read_only = ActiveModel::Type::Boolean.new.cast(read_only) ? 1 : 0
    new(user:, name:, read_only:, token_digest: digest(plain)).tap do |token|
      token.plain = plain
      begin
        token.save
      rescue ActiveRecord::RecordNotUnique
        # The same name was saved a moment ago (a double click): the validation
        # could not see it yet.
        token.errors.add(:name, :taken)
      end
    end
  end

  # Returns the token that the text belongs to, with its user, or nil.
  #
  # It is nil for unknown text, text of another shape and a user who is
  # deactivated.
  def self.authenticate(plain)
    return unless plain.is_a?(String) && plain.size == MAX_LENGTH && plain.start_with?(PREFIX)

    token = includes(:user).find_by(token_digest: digest(plain))
    token if token&.user&.active?
  end

  def read_only? = read_only == 1

  def touch_last_used(now = Time.current)
    update_columns(last_used_at: now) if last_used_at.nil? || last_used_at <= now - TOUCH_EVERY
  end
end
```

`generate_for` makes the text, keeps its digest and leaves the text in `plain`, which the model does not store (`attr_accessor`). The `rescue` covers a double click on the button: two requests with the same name can both pass the uniqueness validation, and the unique index refuses the second. `authenticate` looks at the shape of the text first, so a request with garbage never reaches the database. `touch_last_used` writes at most once a minute, with `update_columns`, because a busy agent would otherwise write on every read.

The user owns tokens, and deactivating deletes them.

In `app/models/user.rb`:

```ruby
# app/models/user.rb
has_many :mcp_tokens, class_name: "Core::McpToken", dependent: :delete_all
```

and in `deactivate`, inside the transaction, after the sessions:

```ruby
# app/models/user.rb (in deactivate)
sessions.delete_all
mcp_tokens.delete_all
```

with the comment of the method now saying "Ends the sessions and deletes the access tokens. Everything else stays."

Run the tests of this step. Optionally, run `bin/ci`. The deletion of a user for good already cascades in the database, because the foreign key has `on_delete: :cascade`.

Commit: `Add the access tokens`.

## 4. The pages of the access tokens

The user creates, lists and revokes tokens on three pages below Settings. No page ever shows a token that was already made. The page that answers the creation shows the new one, once.

The tests first: [`test/controllers/mcp_tokens_controller_test.rb`](../files/15-mcp-server/test/controllers/mcp_tokens_controller_test.rb) and [`test/system/mcp_tokens_test.rb`](../files/15-mcp-server/test/system/mcp_tokens_test.rb), and the example of the Settings page that was left out in step 1 (copy [`settings_controller_test.rb`](../files/15-mcp-server/test/controllers/settings_controller_test.rb) whole now).

They check, among other things:

- the list has only the tokens of the user, in words (Read only, Read and write) and never the token itself;
- a created token is shown once, on a page with `Cache-Control: no-store`, and a reload shows nothing;
- revoking asks for a confirmation in a dialog, and then the token opens nothing;
- another user's token is a 404;
- the form takes only a name and the read-only box;
- the system test copies the token with the button (it gives the browser the permission to use the clipboard and reads it back), runs axe in both themes on every page, and checks the three pages at 320 pixels.

The system test needs one more file, [`test/support/retry_on_replaced_document.rb`](../files/15-mcp-server/test/support/retry_on_replaced_document.rb). The answer to the form replaces the whole page, and under load chromedriver can fail a query about an element of the old page with "Node with given id does not belong to the document". Selenium reports that error as a generic `UnknownError`, which Capybara does not retry, so the test fails now and then. The helper makes Capybara retry the query on that one message. `test_helper.rb` loads every file in `test/support/`, so nothing else changes.

Run them: `bin/rails test test/controllers/settings_controller_test.rb test/controllers/mcp_tokens_controller_test.rb` fails.

The routes. In `config/routes.rb`, below `resource :preferences`:

```ruby
# config/routes.rb
resources :mcp_tokens, path: "settings/tokens", only: %i[index new create destroy]
```

and the two routes of the endpoint, above `root`. They lead to a controller that arrives in the next step, and the page of a new token shows the address of the endpoint, so the route must exist:

```ruby
# config/routes.rb (above root)
post "mcp", to: "mcp#create"
match "mcp", to: "mcp#unsupported", via: %i[get put patch delete]
```

The Settings page counts the tokens. The controller:

```ruby
# app/controllers/settings_controller.rb
# The Settings page: a card for each group of related options.
#
# E.g. MCP tokens, preferences.
class SettingsController < ApplicationController
  def show
    @token_count = Current.user.mcp_tokens.count
  end
end
```

and a second card in the view, after the first:

```erb
<%# app/views/settings/show.html.erb (second card) %>
<% grid.with_card do %>
  <%= render Core::UI::CardLinkComponent.new(href: mcp_tokens_path, title: t(".tokens.title"), caption: t(".tokens.caption"), lines: [t(".tokens.count", count: @token_count)]) %>
<% end %>
```

The controller of the tokens:

```ruby
# app/controllers/mcp_tokens_controller.rb
# The access tokens of the user for the MCP endpoint: made, listed and revoked.
#
# The text of a token is shown once, by the page that answers its creation, and
# kept nowhere.
class McpTokensController < ApplicationController
  def index
    @tokens = Current.user.mcp_tokens.order(:name)
  end

  def new
    @token = Core::McpToken.new
  end

  def create
    attributes = token_params.to_h.symbolize_keys.slice(:name, :read_only).with_defaults(name: "", read_only: false)
    @token = Core::McpToken.generate_for(Current.user, **attributes)
    if @token.persisted?
      # Not a redirect: this page holds the only copy of the token, and nothing
      # may keep it.
      response.headers["Cache-Control"] = "no-store"
      render :created
    else
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    token = Current.user.mcp_tokens.find(params[:id])
    token.destroy!
    redirect_to mcp_tokens_path, notice: t(".revoked", name: token.name), status: :see_other
  end

  private

  def token_params = params.expect(core_mcp_token: [:name, :read_only])
end
```

`create` renders the page that shows the token instead of redirecting, because the token exists only in memory at this moment: a redirect would lose it, and the page must not be kept by any cache, hence `no-store`.

The form that posts to it has `data-turbo="false"`, so the browser makes a plain request and the answer is an ordinary page. `params.expect` takes only the two fields of the form.

The views. The list is a `RowListComponent`, not a table: five columns do not fit 320 pixels, and each token reads as one block.

```erb
<%# app/views/mcp_tokens/index.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title"), back_href: settings_path, back_label: t("settings.back")) %>
  <p class="mb-6 max-w-prose"><%= t(".intro") %></p>
  <%= render(Core::UI::PageToolbarComponent.new) do |toolbar| %>
    <% toolbar.with_leading do %>
      <%= render(Core::UI::ButtonComponent.new(href: new_mcp_token_path)) { t(".new") } %>
    <% end %>
  <% end %>
  <% if @tokens.empty? %>
    <p><%= t(".empty") %></p>
  <% else %>
    <%# A list, not a table: five columns do not fit 320 px, and each token reads as one block %>
    <%= render(Core::UI::RowListComponent.new(label: t(".caption"), empty_text: t(".empty"))) do |list| %>
      <% @tokens.each do |token| %>
        <% list.with_row(id: dom_id(token), detail: token_detail(token), actions: render("revoke", token:)) { token.name } %>
      <% end %>
    <% end %>
  <% end %>
</div>
```

```ruby
# app/helpers/mcp_tokens_helper.rb
module McpTokensHelper
  # The lines under the name of a token: what it may do, when it was made and
  # when it was last used.
  def token_detail(token)
    access = token.read_only? ? t("mcp_tokens.access.read_only") : t("mcp_tokens.access.read_write")
    last_used = token.last_used_at ? format_datetime(token.last_used_at) : t("mcp_tokens.index.never_used")
    safe_join([
      tag.span(t("mcp_tokens.index.access_line", access:), class: "block"),
      tag.span(safe_join([t("mcp_tokens.index.created"), ": ", format_datetime(token.created_at)]), class: "block"),
      tag.span(safe_join([t("mcp_tokens.index.last_used"), ": ", last_used]), class: "block")
    ])
  end
end
```

```erb
<%# app/views/mcp_tokens/_revoke.html.erb %>
<%= render(Core::UI::ModalComponent.new(id: "revoke-token-#{token.id}", title: t("mcp_tokens.index.revoke_title"), trigger: safe_join([t("mcp_tokens.index.revoke"), tag.span(" #{token.name}", class: "sr-only")]), trigger_variant: :danger, trigger_size: :xs)) do %>
  <p class="mb-4"><%= t("mcp_tokens.index.revoke_warning", name: token.name) %></p>
  <%= form_with url: mcp_token_path(token), method: :delete do %>
    <%= render(Core::UI::ButtonComponent.new(type: :submit, variant: :danger)) { t("mcp_tokens.index.revoke_confirm") } %>
  <% end %>
<% end %>
```

The revoke button has the name of the token after the visible text, hidden, so a screen reader hears "Revoke Laptop" and not "Revoke" five times.

```erb
<%# app/views/mcp_tokens/new.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full max-w-md">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title"), back_href: mcp_tokens_path, back_label: t("mcp_tokens.back")) %>
  <%= form_with model: @token, url: mcp_tokens_path, id: "token-form", html: {data: {turbo: false}} do |form| %>
    <%= render Core::UI::ErrorSummaryComponent.new(record: @token) %>
    <%= render Core::UI::FieldComponent.new(form:, attribute: :name, label: Core::McpToken.human_attribute_name(:name), hint: t(".name_hint"), autocomplete: "off", required: true, maxlength: 60) %>
    <%= render Core::UI::FieldComponent.new(form:, attribute: :read_only, label: Core::McpToken.human_attribute_name(:read_only), as: :check_box, hint: t(".read_only_hint")) %>
  <% end %>
  <%= render(Core::UI::FormActionsComponent.new) do |actions| %>
    <% actions.with_primary do %>
      <%= render(Core::UI::ButtonComponent.new(type: :submit, form: "token-form")) { t(".submit") } %>
    <% end %>
  <% end %>
</div>
```

```erb
<%# app/views/mcp_tokens/created.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full max-w-prose">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title"), back_href: settings_path, back_label: t("settings.back")) %>
  <p role="status" class="mb-4 font-semibold"><%= t(".once") %></p>
  <div class="mb-4" data-controller="clipboard" data-clipboard-done-value="<%= t(".copied") %>" data-clipboard-failed-value="<%= t(".copy_failed") %>">
    <label for="token-value" class="mb-1 block font-medium"><%= t(".token_label", name: @token.name) %></label>
    <div class="flex flex-wrap items-center gap-2">
      <input id="token-value" type="text" readonly value="<%= @token.plain %>" class="input min-w-0 flex-1 font-mono" autocomplete="off" spellcheck="false" data-clipboard-target="source">
      <%= render(Core::UI::ButtonComponent.new(variant: :secondary, hidden: true, data: {clipboard_target: "button", action: "clipboard#copy"})) { t(".copy") } %>
    </div>
    <p class="mt-1 text-sm" role="status" data-clipboard-target="status"></p>
  </div>
  <p class="mb-2"><%= t(".access", access: (@token.read_only? ? t("mcp_tokens.access.read_only") : t("mcp_tokens.access.read_write"))) %></p>
  <p class="mb-2"><%= t(".use") %></p>
  <pre class="mb-6 overflow-x-auto rounded border border-base-300 bg-base-100 p-3 text-sm" tabindex="0" aria-label="<%= t(".example_label") %>"><code>POST <%= mcp_url %>
Authorization: Bearer <%= @token.plain %></code></pre>
  <%= render(Core::UI::ButtonComponent.new(href: mcp_tokens_path)) { t(".done") } %>
</div>
```

The new page shows the token in a read-only field, so it can be selected and copied by hand, a button that copies it, and an example of the request. The button is hidden until the browser has a clipboard (a page that is not served over HTTPS has none), and a Stimulus controller does the copy:

```javascript
// app/javascript/controllers/clipboard_controller.js
import { Controller } from "@hotwired/stimulus"

// Copies the text of a field and shows the result.
//
// Without the clipboard (an old browser, a page not served over https) the
// button stays hidden, and the field can still be selected by hand.
export default class extends Controller {
  static targets = ["source", "button", "status"]
  static values = { done: String, failed: String }

  connect() {
    if (navigator.clipboard) this.buttonTarget.hidden = false
  }

  async copy() {
    try {
      await navigator.clipboard.writeText(this.sourceTarget.value)
      this.statusTarget.textContent = this.doneValue
    } catch {
      this.sourceTarget.select()
      this.statusTarget.textContent = this.failedValue
    }
  }
}
```

The status line that has `role="status"` is the place where the result is written, so a screen reader announces "Token copied to the clipboard." or the instruction to copy by hand.

The texts, in `config/locales/core/en.yml`: the keys `mcp_tokens.*`, `settings.show.tokens.*` and the two attribute names under `activerecord.attributes.core/mcp_token`.

They are long, so copy them from [`core/en.yml`](../files/15-mcp-server/config/locales/core/en.yml), and the Italian twins from [`core/it.yml`](../files/15-mcp-server/config/locales/core/it.yml). Run `bundle exec i18n-tasks normalize`.

Run the controller tests, then the system test:

```bash
bin/rails test test/system/mcp_tokens_test.rb
```

Optionally, run `bin/ci`.

Look at it by hand.

Open Settings: two cards. Open the tokens, make one named "Laptop", read only: the page shows the token, the warning and the example.

Press Copy, and paste somewhere. Press Done: the list shows the token with its access, and nowhere is the text of the token.

Press the browser's Back button: the page of the token does not come back from a cache.

Revoke it: a dialog opens with the focus on the confirmation, and afterwards the focus is on the heading.

Commit: `Add the pages of the access tokens`.

## 5. The endpoint and the registry

The endpoint is one action. A request arrives with a bearer token, the token gives the user, and the user gives the tools. This step builds that and nothing that a tool does.

The protocol is handled by the [`mcp` gem](https://ruby.sdk.modelcontextprotocol.io), the official Ruby SDK. It parses the JSON-RPC messages, answers `initialize` and `tools/list`, validates the arguments of a call against the schema of the tool, and hides the message of an exception that a tool raises. Add it:

```bash
bundle add mcp --version "= 1.12.0"
```

Write above the new line in the `Gemfile` why its version is held:

```ruby
# Gemfile
# Keep pinned and update deliberately: we use some internals from the gem and
# rely on the protocols as defined in this version.
gem "mcp", "= 1.12.0"
```

> **Nerd corner: why not the gem's Rack transport**
>
> The gem has a Rack transport that serves the protocol by itself, with sessions and streamed answers if the client wants them. It has no place to check a bearer token, or to give each request its own set of tools, and a read-only token must not see the tools that write. The endpoint here reads the body itself, builds a `MCP::Server` for the request and passes the message to `server.handle`. Building the server costs a few milliseconds, and it keeps the application stateless: nothing remains between two requests.

Two small classes sit between a module and the gem. The tests come first. Copy:

- [`test/support/mcp_helpers.rb`](../files/15-mcp-server/test/support/mcp_helpers.rb): four tools made for the tests (one that reads and echoes, one that writes and records that it ran, one that raises, one that does not say whether it reads or writes), `McpHelpers` that registers them in a module of its own for the length of a test, and helpers that post a JSON-RPC message as a token.
- [`test/controllers/mcp_controller_test.rb`](../files/15-mcp-server/test/controllers/mcp_controller_test.rb).

The controller test checks what the endpoint must never allow: a request with no token, a wrong token or the token of a deactivated user gets a 401 with `WWW-Authenticate: Bearer` and a JSON-RPC error that never repeats the token; only `Authorization: Bearer ...` counts (not a query parameter, not the cookie of the browser); a request with an `Origin` that is not the application's is refused (agents send none, browsers do, and a page from another site must not use the token of a user); GET and DELETE are 405 with `Allow: POST`; a body over 256 KB is a 413, malformed JSON is a JSON-RPC parse error and a 400, never a 500; the 121st request of a token in a minute is a 429, and another token is not limited by it. It checks too that a tool that raises answers with no internal detail and reports the error, that a read-only token has no tool that writes and cannot call one by name, and that a tool that does not say what it does counts as one that writes.

Run them: `bin/rails test test/controllers/mcp_controller_test.rb` fails, because there is no `Core::Mcp` yet.

The manifest of a module gets two fields. In `app/models/core/module_manifest.rb`:

```ruby
# app/models/core/module_manifest.rb
# What a module tells Core about itself, so Core never edits to add a module.
Core::ModuleManifest = Data.define(
  :name, :navigation, :setup_steps, :trash, :linkable_kinds, :purge,
  :catch_up, :dashboard, :mcp_tools, :mcp_overview
) do
  # trash: a Core::TrashSource, when the module keeps things in a trash.
  # linkable_kinds: Core::LinkableKind entries, one for each kind of record
  # the module lets a person link.
  # purge: a callable that takes the moment, for what the module keeps in the
  # trash outside the entities. It runs before the entities are purged.
  #
  # catch_up: a callable that takes the signed-in user and today's date. Core
  # calls it on the requests of a signed-in user, so that a module can update
  # what depends on the date.
  #
  # dashboard: a callable that takes the signed-in user and today's date, and
  # returns an array of Core::DashboardCard for the home page.
  #
  # mcp_tools: Core::Mcp::Tool classes, the tools the module offers to agents.
  #
  # mcp_overview: a callable that takes the user and today's date, and returns
  # the hash that the overview tool shows for the module.
  def initialize(
    name:, navigation: [], setup_steps: [], trash: nil, linkable_kinds: [],
    purge: nil, catch_up: nil, dashboard: nil, mcp_tools: [], mcp_overview: nil
  ) = super
end
```

and `Core::Modules` collects them, next to `dashboard_cards`:

```ruby
# app/models/core/modules.rb (before trash_total)
# The tools of every module.
def mcp_tools = all.flat_map(&:mcp_tools)

# What each module reports for the MCP overview, by the name of the module.
#
# A module with no `mcp_overview` is left out.
def mcp_overview(user, today:)
  all.select(&:mcp_overview).to_h { |manifest| [manifest.name, manifest.mcp_overview.call(user, today)] }
end
```

Core does not name any class of the Planner: a module offers its tools in its own manifest, and Core reads them through `Core::Modules`.

The base class of every tool:

```ruby
# app/models/core/mcp/tool.rb
# What every MCP tool of a module extends.
#
# A tool says once whether it reads or writes, with `access :read` or
# `access :write`. That sets the annotations that clients see, and it decides
# who may use the tool: a read-only token is given the tools that read, and a
# tool that does not say counts as one that writes.
#
# Tools are thin: they call the models and services that the controllers use, always
# through `server_context[:user]`.
class Core::Mcp::Tool < MCP::Tool
  class << self
    def access(kind)
      raise ArgumentError, "access is :read or :write" unless %i[read write].include?(kind)

      @access = kind
      annotations(read_only_hint: kind == :read, destructive_hint: false, idempotent_hint: false, open_world_hint: false)
    end

    # Returns :read or :write, or nil for a tool that never said.
    def access_kind = @access

    def read_only? = @access == :read

    # The answer of a tool: compact JSON in one text block.
    #
    # Nulls are dropped, so an agent pays only for what is there.
    def respond(data) = MCP::Tool::Response.new([{type: "text", text: JSON.generate(compacted(data))}])

    # An error that the agent can act on.
    #
    # The message says what was wrong and what would have been valid.
    def fail(message) = MCP::Tool::Response.new([{type: "text", text: message}], error: true)

    private

    def compacted(value)
      case value
      when Hash then value.compact.transform_values { |inner| compacted(inner) }
      when Array then value.map { |inner| compacted(inner) }
      else value
      end
    end
  end
end
```

A tool declares once if it reads or writes. The declaration sets the annotations that a client reads (`readOnlyHint`, and the others that mark nothing as destructive, because nothing can be, and nothing as reaching outside), and the registry uses it to decide who may use the tool. A tool that forgets to declare counts as writing: the failure is on the safe side.

```ruby
# app/models/core/mcp/registry.rb
# The tools that a token may use.
#
# Every tool of every module, or only the tools that read for a read-only token.
module Core::Mcp::Registry
  def self.tools_for(token)
    tools = Core::Modules.mcp_tools
    token.read_only? ? tools.select(&:read_only?) : tools
  end
end
```

An MCP request has no browser, so no cookie sets the zone and the language. The request context sets them from what the user chose, and runs the catch-up of the modules (chapter 13), with "today" in the zone of the user:

```ruby
# app/models/core/mcp/request_context.rb
# What a request of the MCP endpoint has in place of a browser.
#
# The stored choices of the user (time zone, first weekday), English for the
# words that agents read, and the catch-up of the modules with "today" in the
# time zone of the user.
module Core::Mcp::RequestContext
  def self.run(user)
    preferences = Core::EffectivePreferences.new(user:)
    Current.first_weekday = preferences.first_weekday
    I18n.with_locale(:en) do
      Time.use_zone(preferences.time_zone) do
        Core::Modules.catch_up(user, today: Date.current)
        yield
      end
    end
  end
end
```

`Core::EffectivePreferences` is the object that answers "what applies now" without a browser (chapter 4): only the stored choices count. The words that an agent reads are English.

The gem hides what a tool raises, so nothing leaks to the agent, and gives it to an exception reporter. An initializer connects the reporter to `Rails.error`, where the subscriber of chapter 13 logs it:

```ruby
# config/initializers/mcp.rb
# A tool that raises is not answered with the message of the error: the gem
# hides it. It goes to the error reporter instead.
MCP.configure do |config|
  config.exception_reporter = lambda do |error, context|
    Rails.error.report(error, handled: true, source: "mcp", context: {tool: context[:tool_name]})
  end
end
```

The endpoint:

```ruby
# app/controllers/mcp_controller.rb
# The MCP endpoint: JSON-RPC over a POST, answered with plain JSON.
#
# There are no sessions and no streams. The bearer token names the user and
# decides which tools exist for the request.
#
# It is an API controller on purpose: no cookies, no CSRF token, no browser
# checks. The token is the only way in.
class McpController < ActionController::API
  MAX_BODY = 256.kilobytes
  MAX_NESTING = 32

  rate_limit to: 120, within: 1.minute, by: -> { presented_digest || request.remote_ip },
    with: -> { rpc_error(429, -32000, "Too many requests. Wait a minute and try again.") }
  before_action :reject_foreign_origin, :authenticate_token

  def create
    message = read_message or return
    answer = Core::Mcp::RequestContext.run(@token.user) { server.handle(message) }
    answer ? render(json: answer) : head(:accepted)
  end

  # The endpoint takes only POST.
  def unsupported
    response.headers["Allow"] = "POST"
    rpc_error(405, -32600, "Use POST.")
  end

  private

  def server
    MCP::Server.new(
      name: "home-office", version: "1.0.0",
      tools: Core::Mcp::Registry.tools_for(@token),
      server_context: {user: @token.user, token: @token},
      instructions: "Home Office: the user's events, tasks and todos. Start with the overview tool. " \
        "Times are local to the user's time zone, except for an item that names its own time_zone; " \
        "dates ISO 8601. Deleting only moves things to the trash."
    )
  end

  # Returns the message as a hash, or nil after answering why not.
  def read_message
    raw = request.body.read(MAX_BODY + 1).to_s
    return rpc_error(413, -32600, "The request is too large.") && nil if raw.bytesize > MAX_BODY

    message = JSON.parse(raw, max_nesting: MAX_NESTING)
    return message.deep_symbolize_keys if message.is_a?(Hash)

    rpc_error(400, -32600, "Send one JSON-RPC message as a JSON object.") && nil
  rescue JSON::ParserError
    rpc_error(400, -32700, "The request is not valid JSON.") && nil
  end

  # Agents send no Origin. A browser page from another site does, and it must
  # not use the token of a user.
  def reject_foreign_origin
    origin = request.headers["Origin"]
    rpc_error(403, -32600, "Origin not allowed.") if origin.present? && origin != request.base_url
  end

  def authenticate_token
    @token = Core::McpToken.authenticate(presented_token)
    return unauthorized unless @token

    @token.touch_last_used
  end

  def presented_token = request.authorization.to_s[/\ABearer (\S+)\z/i, 1]

  def presented_digest = (Core::McpToken.digest(presented_token) if presented_token)

  def unauthorized
    response.headers["WWW-Authenticate"] = 'Bearer realm="Home Office"'
    rpc_error(401, -32001, "A valid access token is needed.")
  end

  def rpc_error(status, code, message)
    render json: {jsonrpc: "2.0", id: nil, error: {code:, message:}}, status:
  end
end
```

It is an `ActionController::API` on purpose: no cookies, no CSRF token, no layout. The token is the only way in. A few points:

- `rate_limit` counts by the digest of the presented token, so each token has its own limit, and by the address of the caller when there is no token, so an unauthenticated flood is limited too.
- The body is read with a limit, and parsed with a maximum nesting, before anything else looks at it.
- `server.handle` answers `nil` for a notification, a message with no `id`, and the protocol says the answer is then `202` with no body.
- The `Origin` check compares with `request.base_url`. Behind a proxy, `base_url` is right only if the proxy forwards the host and the protocol.

Run the tests of this step. Optionally, run `bin/ci`, which also runs the security scanner of the application (`brakeman`).

Commit: `Add the MCP endpoint and the tool registry`.

## 6. Reading: overview, list_items, get_item

The first three tools only read. They answer in as few words as they can, because an agent pays for every token of the answer.

- `overview` is where an agent starts: today's date, the numbers of the cards of the home page, and short lists of what needs a look. It is Core's tool: the cards come from `Core::Modules.dashboard_cards`, written in English, and each module adds its lists through `mcp_overview`.
- `list_items` lists what the user has: by type, by range of days (the next 14 days by default, 366 at most), by view (`important`, `missed` or `forgotten`, the three lists of chapter 13), by state, done or not, by a part of the title, or the trash. It pages with `limit` and `offset`.
- `get_item` gives one item whole: the notes in full (a list cuts them to 200 characters), the series it belongs to, and its links.

An item is described in a few keys, with nothing that is null or the default: no `priority` for normal, no `state` for active, `done: true` only when done. Times are `HH:MM` in the time zone of the user, or in the item's own zone when the item names one, and the zone of the answer is named once. An unsaved occurrence is named `s7@2026-11-03` and a saved one by its id, and also by that name in `occurrence`, which keeps working.

The tests first: [`test/controllers/mcp_reading_tools_test.rb`](../files/15-mcp-server/test/controllers/mcp_reading_tools_test.rb).

Among others, they check:

- the defaults, and the filters one by one (type, range, state, done);
- that `q` takes `%` and `_` as letters;
- that `view` returns what the lists of the controllers and the `Planner::Counts` of the sidebar say, and that mixing a view with a filter that it would ignore is an error, so an answer is never less filtered than it was asked;
- the trash, with a series as one entry named `s<id>`;
- the zone: a user in `Pacific/Auckland` who asks at 23:30 UTC gets their own today;
- that another user's things never appear;
- that the number of queries of `overview` and `list_items` is the same for 3 items and for 60. The check turns the query cache off, because the cache would answer the second identical request from memory and make any number look constant.

Run it: it fails, there are no tools.

The tool of Core:

```ruby
# app/models/core/mcp/overview_tool.rb
# The state of the plans of the user in one answer.
#
# The numbers of the cards of the home page, and the short lists that each
# module offers for what needs a look.
class Core::Mcp::OverviewTool < Core::Mcp::Tool
  tool_name "overview"
  description "Start here. Today's date, the counts of the home page (events, tasks, todos, trash) and short lists of what needs a look: today, important, missed, forgotten. Empty lists are left out."
  access :read
  input_schema(properties: {}, additionalProperties: false)

  def self.call(server_context:)
    user = server_context[:user]
    today = Date.current
    cards = Core::Modules.dashboard_cards(user, today:).map do |card|
      {
        title: I18n.t(card.title_key), total: card.total,
        lines: card.lines.map { |line| {label: I18n.t(line.label_key, count: line.count), count: line.count} }
      }
    end
    modules = Core::Modules.mcp_overview(user, today:).reject { |_, value| value.blank? }
    respond({today: today.iso8601, time_zone: Time.zone.name, cards:}.merge(modules))
  end
end
```

The Planner's part. First, `Planner::Occurrences.for` takes an optional `title:`, so `list_items` can filter events and series in the same query as the controllers:

```ruby
# app/models/planner/occurrences.rb (replaces for)
# title: an optional filter for the results, for the events (by their own title) and
# for the series (by the title of the series).
def self.for(user, range, title: nil)
  rows = Core::TitleMatch.apply(Planner::Event.owned_by(user).kept.on_days(range), title).to_a
  series = Core::TitleMatch.apply(Planner::Series.owned_by(user).kept.overlapping(range), title).to_a
  chronological(rows + unsaved_occurrences(series, range))
end
```

The presenter, the query and the three tools:

```ruby
# app/models/planner/mcp/item_presenter.rb
# An item as an agent reads it.
#
# Short keys, nothing that is null or the default, and clock times in the zone
# of the item, which is named only when it differs from the zone of the user.
#
# An unsaved occurrence is named by its series and date (`s7@2026-11-03`). A
# saved one is named by its id and, as `occurrence`, by the same series and
# date, which keeps working.
class Planner::Mcp::ItemPresenter
  NOTES_IN_LISTS = 200

  # Returns how many links each of these items has to records that are not in
  # the trash, by id. It takes one query, whatever the number of items.
  def self.link_counts(ids)
    ids = ids.to_set
    return {} if ids.empty?

    pairs = Core::Link.involving(ids.to_a).pluck(:first_entity_id, :second_entity_id)
    others = pairs.flat_map { |first, second| [first, second] }.reject { |id| ids.include?(id) }
    kept = Core::Entity.kept.where(id: others).pluck(:id).to_set
    pairs.each_with_object(Hash.new(0)) do |(first, second), counts|
      counts[first] += 1 if ids.include?(first) && (kept.include?(second) || ids.include?(second))
      counts[second] += 1 if ids.include?(second) && (kept.include?(first) || ids.include?(first))
    end
  end

  # A series in the trash: one entry for all that went with it.
  def self.trashed_series(group)
    series = group.first
    {id: "s#{group.id}", type: "event", title: series.title, repeat: series.rule&.summary, trashed: true}
  end

  # links: a count (in lists) or nil. series: the series of the item (only for
  # the whole item). trashed: true in the lists of the trash.
  def initialize(item, full: false, links: nil, series: nil, trashed: false)
    @item = item
    @full = full
    @links = links
    @series = series
    @trashed = trashed
  end

  def to_h
    {
      id:, type: @item.class.kind, title: @item.title, day:,
      start: (@item.start_time if timed?), end: (@item.end_time if timed?), time_zone:,
      priority: (@item.priority unless @item.normal?), state: (@item.state unless @item.active?),
      done: (true if @item.done?), tracks_done: (true if event? && @item.tracks_done?),
      notes:, notes_truncated: (true if truncated?), occurrence: (name if saved_occurrence?),
      series: series_h, links: (@links if @links.to_i.positive?), trashed: (true if @trashed)
    }.compact
  end

  private

  def id = (@item.new_record? && @item.occurrence?) ? name : @item.id.to_s

  def name = "s#{@item.series_id}@#{@item.occurrence_on.iso8601}"

  def saved_occurrence? = @item.persisted? && @item.occurrence?

  def timed? = @item.timed? && @item.starts_at.present?

  def event? = @item.is_a?(Planner::Event)

  def day = (@item.day.iso8601 if @item.timed? && @item.day)

  def time_zone = (@item.time_zone if timed? && @item.time_zone != Time.zone.name)

  def notes
    text = @item.notes.presence
    (@full || text.nil?) ? text : text.first(NOTES_IN_LISTS)
  end

  def truncated? = !@full && @item.notes.to_s.size > NOTES_IN_LISTS

  def series_h
    return unless @full && @series

    {id: "s#{@series.id}", repeat: @series.rule&.summary}
  end
end
```

```ruby
# app/models/planner/mcp/item_query.rb
# Which items a list asks for.
#
# The types, a range of days (or one of the three views of the controllers), a
# state, done or not, a part of the title, or the trash.
#
# The rules of the controllers and models are used, not copied: the unsaved occurrences of series
# come from Planner::Occurrences, the views from ImportantEvents, `Event.missed`
# and `Task.forgotten`, and the trash from Planner::Trash.
#
# Input that is not valid raises Invalid, whose message names what would have
# been valid.
class Planner::Mcp::ItemQuery
  class Invalid < StandardError; end

  TYPES = %w[event task todo].freeze
  STATES = %w[active abandoned cancelled any].freeze
  VIEWS = %w[important missed forgotten].freeze
  DEFAULT_DAYS = 14
  MAX_DAYS = 366
  MAX_LIMIT = 200
  DATE = /\A\d{4}-\d{2}-\d{2}\z/

  Page = Data.define(:entries, :total, :trashed)

  def initialize(user, today:, type: nil, from: nil, to: nil, view: nil, state: nil, done: nil, q: nil,
    trashed: false, limit: 50, offset: 0)
    @user = user
    @today = today
    @type = type
    @view = view
    @state = state || "active"
    @done = done
    @q = q
    @trashed = trashed
    @limit = limit
    @offset = offset
    @from = day(from, "from")
    @to = day(to, "to")
    refuse_filters_a_view_ignores(type:, from:, to:, state:, done:) if view
  end

  def page
    return trashed_page if @trashed

    all = entries
    Page.new(entries: all.drop(@offset).first(@limit), total: all.size, trashed: false)
  end

  private

  def entries
    return view_entries if @view

    types = @type ? [@type] : TYPES
    dated = []
    dated += events if types.include?("event")
    dated += tasks if types.include?("task")
    dated = Planner::Occurrences.chronological(dated)
    dated + (types.include?("todo") ? todos : [])
  end

  def range
    from = @from || @today
    to = @to || from + (DEFAULT_DAYS - 1)
    raise Invalid, "to is before from." if to < from
    raise Invalid, "The range is at most #{MAX_DAYS} days." if (to - from) >= MAX_DAYS

    from..to
  end

  def events = Planner::Occurrences.for(@user, range, title: @q).select { |item| wanted?(item) }

  def tasks = Core::TitleMatch.apply(Planner::Task.owned_by(@user).kept.on_days(range), @q).select { |item| wanted?(item) }

  def todos = Core::TitleMatch.apply(Planner::Todo.owned_by(@user).kept.in_order, @q).select { |item| wanted?(item) }

  def wanted?(item)
    (@state == "any" || item.state == @state) && (@done.nil? || item.done? == @done)
  end

  # The views have their own rules (state, day, kind). Only the title filter
  # and the paging apply.
  def view_entries
    list = case @view
    when "important" then Planner::ImportantEvents.new(@user, today: @today).entries
    when "missed" then Planner::Event.owned_by(@user).missed(@today).order(:day, :starts_at, :id).to_a
    when "forgotten" then Planner::Task.owned_by(@user).forgotten(@today).order(:day, :starts_at, :id).to_a
    end
    @q.present? ? list.select { |item| item.title.downcase.include?(@q.strip.downcase) } : list
  end

  # Series first (one entry each, as on the trash page), then the items, newest
  # first. The paging runs over both.
  def trashed_page
    trash = Planner::Trash.new(@user, type: @type)
    groups = trash.series_groups.select { |group| @q.blank? || group.first.title.downcase.include?(@q.strip.downcase) }
    scope = Core::TitleMatch.apply(trash.items, @q)
    first_groups = groups.drop(@offset).first(@limit)
    skip = [@offset - groups.size, 0].max
    items = (@limit > first_groups.size) ? scope.offset(skip).limit(@limit - first_groups.size).to_a : []
    Page.new(entries: first_groups + items, total: groups.size + scope.count, trashed: true)
  end

  # A filter that a view would ignore is an error, so an answer is never less
  # filtered than the agent asked.
  def refuse_filters_a_view_ignores(filters)
    given = filters.compact.keys
    return if given.empty?

    raise Invalid, "view cannot be combined with #{given.join(", ")}; only q, limit and offset go with a view."
  end

  def day(value, name)
    return if value.nil?
    raise Invalid, "#{name} must be an ISO 8601 date such as 2026-10-11." unless DATE.match?(value.to_s)

    Date.strptime(value.to_s, "%Y-%m-%d")
  rescue Date::Error
    raise Invalid, "#{name} must be an ISO 8601 date such as 2026-10-11."
  end
end
```

`ItemQuery` does not repeat any rule of the controllers: it asks `Planner::Occurrences`, `Planner::ImportantEvents`, `Event.missed`, `Task.forgotten` and `Planner::Trash`. Input that is not valid raises its own `Invalid`, whose message names what would have been valid, so the agent can correct itself.

```ruby
# app/models/planner/mcp/overview.rb
# The part of the Planner in the MCP overview.
#
# What needs a look today, as short lists. Empty ones are left out.
module Planner::Mcp::Overview
  LIST_SIZE = 10

  def self.call(user, today)
    {
      today: list(dated_today(user, today)),
      important: list(Planner::ImportantEvents.new(user, today:).entries),
      missed: list(Planner::Event.owned_by(user).missed(today).order(:day, :starts_at, :id).to_a),
      forgotten: list(Planner::Task.owned_by(user).forgotten(today).order(:day, :starts_at, :id).to_a)
    }.compact
  end

  # The events of the day (unsaved occurrences too) and the tasks still to do,
  # by time.
  def self.dated_today(user, today)
    events = Planner::Occurrences.for(user, today..today).select(&:active?)
    tasks = Planner::Task.owned_by(user).kept.where(day: today, state: "active", done_at: nil).to_a
    Planner::Occurrences.chronological(events + tasks)
  end

  def self.list(items)
    return if items.empty?

    {total: items.size, items: items.first(LIST_SIZE).map { |item| Planner::Mcp::ItemPresenter.new(item).to_h }}
  end
end
```

```ruby
# app/models/planner/mcp/list_items.rb
# What is on the plate of the user.
#
# Events, tasks and todos, by range of days, view, state, done or not, title, or
# the trash.
class Planner::Mcp::ListItems < Core::Mcp::Tool
  Query = Planner::Mcp::ItemQuery

  tool_name "list_items"
  description "List the user's events, tasks and todos. Default: active ones in the next 14 days, then the todos. " \
    "view overrides the day range with the important, missed or forgotten list; trashed lists the trash. Use get_item for whole notes and links."
  access :read
  input_schema(
    properties: {
      type: {type: "string", enum: Query::TYPES, description: "Only this kind."},
      from: {type: "string", description: "First day, ISO 8601 (default today). Not used for todos."},
      to: {type: "string", description: "Last day, ISO 8601 (default 13 days after from; at most 366 days in all)."},
      view: {type: "string", enum: Query::VIEWS, description: "important: urgent events ahead; missed: events to tick that are past; forgotten: open tasks that are past."},
      state: {type: "string", enum: Query::STATES, description: "Default active."},
      done: {type: "boolean", description: "true: only done; false: only not done."},
      q: {type: "string", description: "Part of the title."},
      trashed: {type: "boolean", description: "List the trash: series first, one entry each named s<id>, then the items; both newest first."},
      limit: {type: "integer", minimum: 1, maximum: Query::MAX_LIMIT, description: "Default 50."},
      offset: {type: "integer", minimum: 0}
    },
    additionalProperties: false
  )

  def self.call(server_context:, **arguments)
    user = server_context[:user]
    page = Query.new(user, today: Date.current, **arguments).page
    rows = page.entries.grep(Planner::Item)
    counts = Planner::Mcp::ItemPresenter.link_counts(rows.reject(&:new_record?).map(&:id))
    items = page.entries.map do |entry|
      if entry.is_a?(Planner::Item)
        Planner::Mcp::ItemPresenter.new(entry, links: counts[entry.id], trashed: page.trashed).to_h
      else
        Planner::Mcp::ItemPresenter.trashed_series(entry)
      end
    end
    more = arguments.fetch(:offset, 0) + items.size < page.total
    respond(time_zone: Time.zone.name, total: page.total, more: (true if more), items:)
  rescue Query::Invalid => error
    fail(error.message)
  end
end
```

```ruby
# app/models/planner/mcp/get_item.rb
# One item whole: its notes in full, its series and its links.
class Planner::Mcp::GetItem < Core::Mcp::Tool
  tool_name "get_item"
  description "Get one event, task or todo with its whole notes, its series (if it repeats) and its links. ref: an item id such as 123, or s7@2026-11-03 for one occurrence of a repeating event."
  access :read
  input_schema(properties: {ref: {type: "string"}}, required: ["ref"], additionalProperties: false)

  def self.call(ref:, server_context:)
    user = server_context[:user]
    item = Planner::ItemRef.resolve(user, ref) or return fail(Planner::Mcp::Writing.not_found(ref))
    series = Planner::Mcp::Writing.series_of(user, item) if item.occurrence?
    data = Planner::Mcp::ItemPresenter.new(item, full: true, series:).to_h
    respond(data.merge(links: (links_of(item) if item.persisted?)))
  end

  def self.links_of(item)
    Core::LinkIndex.new(item.id).ends_of(item.id).map do |link_end|
      {id: link_end.entity.id.to_s, type: link_end.kind_key, title: link_end.label, trashed: (true if link_end.trashed?)}.compact
    end.presence
  end
end
```

`get_item` uses `Planner::Mcp::Writing.not_found` and `series_of`, which belong to the next step. Create the file now with only these two methods, and the next step adds the rest:

```ruby
# app/models/planner/mcp/writing.rb (the part that this step needs)
# What the tools share.
module Planner::Mcp::Writing
  def self.not_found(ref) = "Not found: #{ref.to_s.first(40)}. #{Planner::ItemRef::HELP}"

  # Returns the series of an occurrence: the one that an unsaved occurrence
  # carries, or the one that a saved one points to (kept, and the user's).
  def self.series_of(user, item)
    item.new_record? ? item.series : Planner::Series.owned_by(user).kept.find(item.series_id)
  end
end
```

Register them. In `app/models/core/manifest.rb`, add the field after `setup_steps`:

```ruby
# app/models/core/manifest.rb
setup_steps: [Core::Setup::AdminStep.new],
mcp_tools: [Core::Mcp::OverviewTool]
```

and in `app/models/planner/manifest.rb`, after `dashboard:`:

```ruby
# app/models/planner/manifest.rb
mcp_tools: [Planner::Mcp::ListItems, Planner::Mcp::GetItem],
mcp_overview: ->(user, today) { Planner::Mcp::Overview.call(user, today) },
```

Run the tests of this step. Optionally, run `bin/ci`.

Then try it by hand once, with a real token.

Make sure to start or restart the server, create one token on the Settings page, and then copy-paste this in a terminal:

```bash
curl -s localhost:3000/mcp \
  -H "Authorization: Bearer ho_..." \
  -H "Content-Type: application/json" \
  -H "Accept: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"overview","arguments":{}}}'
```

The answer is JSON, with the text of the tool in `result.content[0].text`.

Commit: `Add the reading tools`.

## 7. Writing: create_item, update_items, trash_items, restore_items

The tools that write are the ones where a mistake costs something, so they are built on three rules:

- They go through the same models and services as the controllers: `Planner::Recurrence::Create`, `Edit` and `Delete`, `change_state`, `mark_done`, `trash` and `restore`. A rule that a controller enforces, a tool enforces.
- An agent can only trash, never delete for good.
- A batch has at most 50 operations and each is its own transaction: one that fails does not undo the others, and the answer lists which operations worked.

The tests: copy [`test/support/mcp_tool_examples.rb`](../files/15-mcp-server/test/support/mcp_tool_examples.rb) and [`test/controllers/mcp_writing_tools_test.rb`](../files/15-mcp-server/test/controllers/mcp_writing_tools_test.rb).

The shared examples are the ones every tool that names an item must pass, written once and included by each tool: another user's item and a made-up one are "not found", nothing of the other user changes, no link is made to their records, and a read-only token does not have the tool.

The tests of the tools check, among others:

- that each type is created, an event with `repeat` makes a series and answers its id and the next dates, a repeat that is wrong (weekly with no weekdays) names the field, and a series cannot start more than a year back;
- that changing an unsaved occurrence twice, or from two requests, makes one event, and that the name keeps working once the event exists;
- that `scope: "all"` changes the series and, in every saved occurrence, only the fields given (a title changed on one occurrence is replaced, its end time stays), and that it refuses a `day`, `done` and `state`;
- that `done` works for a todo and for an event that tracks done, and is refused for one that does not;
- that a cancelled task is refused (only events cancel), and that done and state cannot come in one change;
- that trash and restore make a round trip, series included, that a batch of 51 is refused, that one bad operation among good ones does not stop the rest, and that a title of 256 characters names the limit.

Run it: it fails.

The shared part of the tools:

```ruby
# app/models/planner/mcp/writing.rb
# What the writing tools share.
#
# The kinds that an agent may name (looked up in a hash, never turned into a
# class), how its field names map to the ones of the model, the limits of a
# call, and a batch in which one failing item does not stop the others.
module Planner::Mcp::Writing
  MAX_OPERATIONS = 50
  KINDS = {"event" => Planner::Event, "task" => Planner::Task, "todo" => Planner::Todo}.freeze
  PRIORITIES = Planner::Item.priorities.keys.freeze
  CLOCK = "^([01]\\d|2[0-3]):[0-5]\\d$"
  RENAMED = {start: :start_time, end: :end_time}.freeze
  FIELDS = %i[title notes priority day start end tracks_done].freeze
  DAY = /\A\d{4}-\d{2}-\d{2}\z/

  # What is wrong with the input itself, in words for the agent.
  class Invalid < StandardError; end

  # Returns the attributes of the model for the fields that an agent gave. Only
  # those given are in it.
  def self.attributes(given)
    given.slice(*FIELDS).to_h do |name, value|
      value = (value ? 1 : 0) if name == :tracks_done
      value = iso_date(value, name) if name == :day
      [RENAMED.fetch(name, name), value]
    end
  end

  def self.iso_date(value, name)
    raise Invalid, "#{name} must be an ISO 8601 date such as 2026-10-11." unless DAY.match?(value.to_s)

    Date.strptime(value.to_s, "%Y-%m-%d")
  rescue Date::Error
    raise Invalid, "#{name} must be an ISO 8601 date such as 2026-10-11."
  end

  # Returns the given fields that the kind does not let a person set.
  def self.refused_fields(klass, attributes)
    attributes.keys - klass.editable_attributes
  end

  def self.refused_message(klass, fields)
    names = fields.map { |name| RENAMED.invert.fetch(name, name) }
    allowed = klass.editable_attributes.map { |name| RENAMED.invert.fetch(name, name) }
    "A #{klass.kind} has no #{names.to_sentence}. It can take: #{allowed.join(", ")}."
  end

  def self.messages(*records) = records.flat_map { |record| record.errors.full_messages }.uniq.join("; ")

  # Runs the block for each operation on its own.
  #
  # An exception in one is reported and answered, and the rest go on.
  def self.each_result(operations)
    operations.map do |operation|
      yield operation
    rescue Invalid => error
      {ref: (operation[:ref] if operation.is_a?(Hash)) || operation.to_s.first(40), ok: false, error: error.message}.compact
    rescue => error
      Rails.error.report(error, handled: true, source: "mcp")
      {ref: (operation[:ref] if operation.is_a?(Hash)) || operation.to_s.first(40), ok: false, error: "That could not be done."}.compact
    end
  end

  def self.not_found(ref) = "Not found: #{ref.to_s.first(40)}. #{Planner::ItemRef::HELP}"

  # Returns the series of an occurrence: the one that an unsaved occurrence
  # carries, or the one that a saved one points to (kept, and the user's).
  def self.series_of(user, item)
    item.new_record? ? item.series : Planner::Series.owned_by(user).kept.find(item.series_id)
  end
end
```

The kinds that an agent may name are in a hash table, `KINDS`, so a text from the request is never turned into a class.

The field names of the agent (`start`, `end`) map to the ones of the model, and `refused_fields` uses `editable_attributes` of step 2: a task has no `tracks_done` and the answer lists what it can take.

`each_result` runs a batch one operation at a time: an `Invalid` is the agent's mistake and its message goes back; any other exception is reported, and the agent gets "That could not be done." and nothing else.

```ruby
# app/models/planner/mcp/create_item.rb
# Makes an event, a task or a todo.
#
# An event with repeat fields makes a series instead.
class Planner::Mcp::CreateItem < Core::Mcp::Tool
  Writing = Planner::Mcp::Writing

  tool_name "create_item"
  description "Create an event, task or todo. day defaults to today (events and tasks); start and end are local HH:MM (end defaults to start + 30 minutes). " \
    "An event with repeat makes a repeating series: you get its id (s<id>) and the next dates."
  access :write
  input_schema(
    properties: {
      type: {type: "string", enum: Writing::KINDS.keys},
      title: {type: "string", maxLength: 255},
      notes: {type: "string"},
      priority: {type: "string", enum: Writing::PRIORITIES, description: "Default normal."},
      day: {type: "string", description: "ISO 8601 date. Not for todos."},
      start: {type: "string", pattern: Writing::CLOCK},
      end: {type: "string", pattern: Writing::CLOCK},
      tracks_done: {type: "boolean", description: "Events only: give it a done box."},
      repeat: {
        type: "object", description: "Events only.", required: ["frequency"], additionalProperties: false,
        properties: {
          frequency: {type: "string", enum: Planner::Recurrence::Rule::FREQUENCIES},
          interval: {type: "integer", minimum: 1, maximum: 99, description: "Every n days, weeks, months or years. Default 1."},
          weekdays: {type: "array", items: {type: "string", enum: Planner::Recurrence::Rule::WEEKDAYS}, description: "Weekly: default the day's weekday."},
          monthly: {type: "string", enum: %w[day weekday], description: "Monthly: on the day of the month (default) or on the nth weekday."},
          ends: {type: "string", enum: %w[never until count], description: "Default never."},
          until_on: {type: "string", description: "ISO 8601 date, for ends until."},
          count: {type: "integer", minimum: 1, maximum: 999, description: "For ends count."}
        }
      }
    },
    required: %w[type title],
    additionalProperties: false
  )

  def self.call(type:, title:, server_context:, repeat: nil, **fields)
    user = server_context[:user]
    klass = Writing::KINDS.fetch(type)
    return fail("Only events repeat.") if repeat && klass != Planner::Event

    attributes = Writing.attributes(fields.merge(title:))
    refused = Writing.refused_fields(klass, attributes)
    return fail(Writing.refused_message(klass, refused)) if refused.any?

    item = klass.new(attributes.merge(user:))
    item.day ||= Date.current if item.timed?
    repeat ? create_series(item, repeat) : create_item(item)
  rescue Writing::Invalid => error
    fail(error.message)
  end

  def self.create_item(item)
    return respond(Planner::Mcp::ItemPresenter.new(item).to_h.merge(ok: true)) if item.save

    fail(Writing.messages(item))
  end

  # Makes a series from an event with repeat fields.
  #
  # A series that starts long ago would turn every occurrence since then into an
  # event at the next catch-up, so the start is at most a year back.
  def self.create_series(event, repeat)
    earliest = Date.current - 1.year
    return fail("A repeating event cannot start more than a year ago (the earliest day is #{earliest.iso8601}).") if event.day && event.day < earliest

    form = Planner::Recurrence::Form.new(**repeat)
    series = Planner::Recurrence::Create.new(event:, form:).call or return fail(Writing.messages(event, form))
    respond(ok: true, series: "s#{series.id}", repeat: series.rule.summary, next: next_occurrences(series, event.day))
  end

  # Returns the names of the first three occurrences.
  #
  # It looks a year ahead and, for a rule that is rarely due, eleven.
  def self.next_occurrences(series, day)
    dates = [400, 4000].lazy.map { |days| series.dates(day..(day + days)).first(3) }.find { |found| found.size == 3 } || series.dates(day..(day + 4000)).first(3)
    dates.map { |date| "s#{series.id}@#{date.iso8601}" }
  end
end
```

```ruby
# app/models/planner/mcp/update_items.rb
# Changes events, tasks and todos: fields, done and state.
#
# For an occurrence of a repeating event, the scope "this" (the default) changes
# that occurrence, saving it first if it was only a date. The scope "all"
# changes the series (title, notes, priority, times) and every occurrence that
# is already saved, but only the fields given: a saved occurrence keeps the
# others.
class Planner::Mcp::UpdateItems < Core::Mcp::Tool
  Writing = Planner::Mcp::Writing

  tool_name "update_items"
  description "Change up to #{Writing::MAX_OPERATIONS} items at once; each change is separate, and the answer lists which worked. Give only the fields to change. " \
    "scope all (an occurrence of a repeating event) changes every occurrence: not the day, done or state. The repeat rule cannot be changed."
  access :write
  input_schema(
    properties: {
      changes: {
        type: "array", minItems: 1, maxItems: Writing::MAX_OPERATIONS,
        items: {
          type: "object", required: ["ref"], additionalProperties: false,
          properties: {
            ref: {type: "string", description: "Item id, or s<series id>@YYYY-MM-DD for one occurrence."},
            scope: {type: "string", enum: %w[this all], description: "Default this."},
            title: {type: "string", maxLength: 255},
            notes: {type: "string"},
            priority: {type: "string", enum: Writing::PRIORITIES},
            day: {type: "string", description: "ISO 8601 date."},
            start: {type: "string", pattern: "#{Writing::CLOCK}|^$", description: "Local HH:MM; empty (with an empty end) makes it all-day."},
            end: {type: "string", pattern: "#{Writing::CLOCK}|^$"},
            tracks_done: {type: "boolean"},
            done: {type: "boolean", description: "Tick or untick."},
            state: {type: "string", enum: Planner::Item::STATE_CHANGES.keys, description: "active (reopen), abandoned (tasks, events), cancelled (events)."}
          }
        }
      }
    },
    required: ["changes"],
    additionalProperties: false
  )

  def self.call(changes:, server_context:)
    user = server_context[:user]
    respond(results: Writing.each_result(changes) { |change| change_one(user, change) })
  end

  def self.change_one(user, change)
    ref = change.fetch(:ref)
    item = Planner::ItemRef.resolve(user, ref) or return failed(ref, Writing.not_found(ref))
    scope = change.fetch(:scope, "this")
    attributes = Writing.attributes(change)
    refused = Writing.refused_fields(item.class, attributes)
    return failed(ref, Writing.refused_message(item.class, refused)) if refused.any?
    return failed(ref, "scope all is for occurrences of a repeating event; this item is not one.") if scope == "all" && !item.occurrence?
    return change_series(user, ref, item, change, attributes) if scope == "all"

    change_item(ref, item, change, attributes)
  end

  def self.change_item(ref, item, change, attributes)
    problem = nil
    saved = Planner::ItemRef.changing(item) do |target|
      item = target
      problem = apply(target, change, attributes)
      problem.nil? && target.save
    end
    return failed(ref, problem) if problem
    return failed(ref, Writing.messages(item)) unless saved

    {ref:, ok: true}.merge(Planner::Mcp::ItemPresenter.new(item).to_h)
  end

  # Assigns the fields. Done and state go through the rules of the item.
  #
  # Returns nil, or a text that gives the reason the change cannot be made.
  def self.apply(target, change, attributes)
    return "Set done and state in separate changes." if change.key?(:done) && change.key?(:state)

    if change.key?(:state) && change[:state] != target.state
      return "A #{target.class.kind} that is #{target.state} can become: #{target.state_changes.join(", ").presence || "nothing"}." unless target.state_changes.include?(change[:state])

      attributes = attributes.merge(state: change[:state])
    end
    if change.key?(:done)
      return "This #{target.class.kind} has no done box (set tracks_done first)." unless target.tracks_done? || attributes[:tracks_done] == 1
      return "Only an active #{target.class.kind} can be ticked." unless target.active? || attributes[:state] == "active"

      target.assign_attributes(attributes)
      target.mark_done(change[:done])
      return
    end
    target.assign_attributes(attributes)
    nil
  end

  def self.change_series(user, ref, item, change, attributes)
    return failed(ref, "The day cannot change for all occurrences; change one occurrence (scope this).") if change.key?(:day)
    return failed(ref, "done and state belong to one occurrence; use scope this.") if change.key?(:done) || change.key?(:state)

    series = Writing.series_of(user, item)
    form = Planner::Recurrence::Form.from_rule(series.rule)
    return failed(ref, Writing.messages(item, form)) unless Planner::Recurrence::Edit.new(series:, item:, scope: "all", attributes:, form:).call

    {ref:, ok: true, series: "s#{series.id}"}
  end

  def self.failed(ref, message) = {ref:, ok: false, error: message}
end
```

```ruby
# app/models/planner/mcp/trash_items.rb
# Moves items to the trash. It never deletes.
#
# For an occurrence of a repeating event, the scope "this" skips that date and
# "all" trashes the series.
class Planner::Mcp::TrashItems < Core::Mcp::Tool
  Writing = Planner::Mcp::Writing

  tool_name "trash_items"
  description "Move up to #{Writing::MAX_OPERATIONS} items to the trash; they can be restored. For an occurrence of a repeating event, scope this (default) skips that date and all trashes the whole series."
  access :write
  input_schema(
    properties: {
      refs: {type: "array", minItems: 1, maxItems: Writing::MAX_OPERATIONS, items: {type: "string"}, description: "Item ids, or s<series id>@YYYY-MM-DD."},
      scope: {type: "string", enum: %w[this all], description: "Default this."}
    },
    required: ["refs"],
    additionalProperties: false
  )

  def self.call(refs:, server_context:, scope: "this")
    user = server_context[:user]
    respond(results: Writing.each_result(refs) { |ref| trash_one(user, ref, scope) })
  end

  def self.trash_one(user, ref, scope)
    item = Planner::ItemRef.resolve(user, ref) or return {ref:, ok: false, error: Writing.not_found(ref)}
    if item.occurrence?
      series = Writing.series_of(user, item)
      return {ref:, ok: false, error: Writing.messages(item)} unless Planner::Recurrence::Delete.new(series:, item:, scope:).call
    else
      item.trash
    end
    {ref:, ok: true}
  end
end
```

```ruby
# app/models/planner/mcp/restore_items.rb
# Takes items out of the trash, as they were.
#
# A trashed series is named s<id>, as `list_items` gives it.
class Planner::Mcp::RestoreItems < Core::Mcp::Tool
  Writing = Planner::Mcp::Writing

  tool_name "restore_items"
  description "Take up to #{Writing::MAX_OPERATIONS} items out of the trash. refs: item ids, or s<series id> for a trashed series, as list_items trashed gives them."
  access :write
  input_schema(
    properties: {refs: {type: "array", minItems: 1, maxItems: Writing::MAX_OPERATIONS, items: {type: "string"}}},
    required: ["refs"],
    additionalProperties: false
  )

  def self.call(refs:, server_context:)
    user = server_context[:user]
    respond(results: Writing.each_result(refs) { |ref| restore_one(user, ref) })
  end

  def self.restore_one(user, ref)
    text = ref.to_s.strip
    found = if (match = /\As(\d+)\z/.match(text))
      Planner::Series.owned_by(user).trashed.find_by(id: match[1].to_i)&.tap(&:restore_group)
    elsif /\A[1-9]\d*\z/.match?(text)
      Planner::Item.owned_by(user).trashed.includes(:entity).find_by(id: text.to_i)&.tap(&:restore)
    end
    found ? {ref:, ok: true} : {ref:, ok: false, error: "Not found in the trash: #{text.first(40)}. Ask list_items with trashed: true for what is there."}
  end
end
```

Register them: the `mcp_tools` list of `Planner::Manifest` is now:

```ruby
# app/models/planner/manifest.rb
mcp_tools: [
  Planner::Mcp::ListItems, Planner::Mcp::GetItem, Planner::Mcp::CreateItem, Planner::Mcp::UpdateItems,
  Planner::Mcp::TrashItems, Planner::Mcp::RestoreItems
],
```

The last test is for chapter 14. The home page of the user must follow a change that a tool makes, as it follows one made on a page. The tools write through the models, which send the message of `Core::Overview`, and a bulk write that skips the callbacks goes through `Core::Overview.announce`.

Copy [`test/controllers/mcp_refresh_test.rb`](../files/15-mcp-server/test/controllers/mcp_refresh_test.rb):

```ruby
# test/controllers/mcp_refresh_test.rb
require "test_helper"

class McpRefreshTest < ActionDispatch::IntegrationTest
  include McpHelpers

  let(:admin) { users(:admin) }

  # How many refresh messages the open home pages of the user receive.
  def messages_during(user = admin, &) = capture_turbo_stream_broadcasts(Core::Overview.stream(user.id), &).size

  def succeeded
    assert_nil rpc_body["error"], rpc_body.inspect
    refute rpc_body.dig("result", "isError"), rpc_body.dig("result", "content", 0, "text")
  end

  it "sends one message when a tool makes something that is counted" do
    count = messages_during { call_tool("admin_write", "create_item", {type: "todo", title: "Water the ferns"}) }
    succeeded
    assert_equal 1, count
  end

  it "sends one message when a tool changes what is counted, and none for what is not" do
    ref = planner_items(:water_plants_todo).id.to_s
    assert_equal 1, messages_during { call_tool("admin_write", "update_items", {changes: [{ref:, priority: "urgent"}]}) }
    succeeded
    assert_equal 0, messages_during { call_tool("admin_write", "update_items", {changes: [{ref:, title: "Water the ferns"}]}) }
    succeeded
  end

  it "sends one message when a tool moves an item to the trash and when it brings it back" do
    ref = planner_items(:buy_stamps_task).id.to_s
    assert_equal 1, messages_during { call_tool("admin_write", "trash_items", {refs: [ref]}) }
    succeeded
    assert_equal 1, messages_during { call_tool("admin_write", "restore_items", {refs: [ref]}) }
    succeeded
  end

  it "sends a message when a tool trashes a whole series, which is a bulk write" do
    series = Planner::Series.create!(user: admin, title: "Gym", starts_on: Date.current, time_zone: "UTC", rrule: "FREQ=DAILY")
    count = messages_during { call_tool("admin_write", "trash_items", {refs: ["s#{series.id}@#{Date.current.iso8601}"], scope: "all"}) }
    succeeded
    assert_operator count, :>=, 1
  end

  it "sends nothing when a tool only reads, and nothing to another user" do
    assert_equal 0, messages_during { call_tool("admin_write", "overview") }
    succeeded
    assert_equal 0, messages_during(users(:member)) { call_tool("admin_write", "create_item", {type: "todo", title: "Mine"}) }
  end
end
```

An MCP request has no signed-in session, and the message is sent to the stream of the user that owns the record, so a tool of one user never reaches the home page of another. Run all the tests of this step; they pass without any change, and that is the point of the test.

Optionally, run `bin/ci`.

Commit: `Add the writing tools`.

## 8. Links: link_items and unlink_items

A link joins two records (chapter 11). The pair of an agent is two refs, so an unsaved occurrence can be linked: it is saved first, once, the way the controllers do it.

The tests: [`test/controllers/mcp_link_tools_test.rb`](../files/15-mcp-server/test/controllers/mcp_link_tools_test.rb).

It checks linking an unsaved occurrence (it becomes a row once), a record to itself, to a record in the trash and to another user's record (not found), a pair that is linked already ("already"), and unlinking a pair that is not linked.

```ruby
# app/models/planner/mcp/link_items.rb
# Links pairs of items of any kind.
#
# An occurrence that is only a date is saved first, as the controllers do.
class Planner::Mcp::LinkItems < Core::Mcp::Tool
  Writing = Planner::Mcp::Writing

  tool_name "link_items"
  description "Link up to #{Writing::MAX_OPERATIONS} pairs of items. A link has no direction and no data; linking again changes nothing. A pair is two refs: item ids, or s<series id>@YYYY-MM-DD."
  access :write
  input_schema(
    properties: {pairs: {type: "array", minItems: 1, maxItems: Writing::MAX_OPERATIONS, items: {type: "array", minItems: 2, maxItems: 2, items: {type: "string"}}}},
    required: ["pairs"],
    additionalProperties: false
  )

  def self.call(pairs:, server_context:)
    user = server_context[:user]
    respond(results: Writing.each_result(pairs.map { |pair| {ref: pair.join(" + "), pair:} }) { |operation| link_one(user, operation) })
  end

  def self.link_one(user, operation)
    first_ref, second_ref = operation.fetch(:pair)
    ends = [first_ref, second_ref].map { |ref| Planner::ItemRef.resolve(user, ref) or return {pair: operation[:pair], ok: false, error: Writing.not_found(ref)} }
    first, second = ends.map { |item| item.new_record? ? item.series.materialize(item.occurrence_on) : item }
    link = Core::Link.connect(user, first.id, second.id)
    return {pair: operation[:pair], ok: false, error: Writing.messages(link)} unless link.persisted?

    {pair: operation[:pair], ok: true, linked: link.previously_new_record? ? "created" : "already"}
  end
end
```

```ruby
# app/models/planner/mcp/unlink_items.rb
# Removes the links between pairs of items.
#
# There is no confirmation and no trash: a link is a row with no data.
class Planner::Mcp::UnlinkItems < Core::Mcp::Tool
  Writing = Planner::Mcp::Writing

  tool_name "unlink_items"
  description "Remove the link between up to #{Writing::MAX_OPERATIONS} pairs of items (ids; a thing in the trash can be unlinked too). Pairs that were not linked are reported, not errors."
  access :write
  input_schema(
    properties: {pairs: {type: "array", minItems: 1, maxItems: Writing::MAX_OPERATIONS, items: {type: "array", minItems: 2, maxItems: 2, items: {type: "string"}}}},
    required: ["pairs"],
    additionalProperties: false
  )

  def self.call(pairs:, server_context:)
    user = server_context[:user]
    respond(results: Writing.each_result(pairs.map { |pair| {ref: pair.join(" + "), pair:} }) { |operation| unlink_one(user, operation) })
  end

  # Links join entities, so the ends are entity ids (the same numbers as the ids
  # of the items). A date that was never saved has none.
  def self.unlink_one(user, operation)
    first_ref, second_ref = operation.fetch(:pair)
    ids = [first_ref, second_ref].map { |ref| entity_id(user, ref) or return {pair: operation[:pair], ok: false, error: Writing.not_found(ref)} }
    link = Core::Link.existing(user.id, *ids) unless ids.include?(:unsaved)
    link&.destroy!
    {pair: operation[:pair], ok: true, unlinked: link ? "removed" : "not linked"}
  end

  def self.entity_id(user, ref)
    text = ref.to_s.strip
    return :unsaved if Planner::ItemRef::OCCURRENCE.match?(text) && Planner::ItemRef.resolve(user, text)&.new_record?
    return Core::Entity.where(user_id: user.id).find_by(id: text.to_i)&.id if /\A[1-9]\d*\z/.match?(text)

    Planner::ItemRef.resolve(user, text)&.id
  end
end
```

`unlink_items` takes entity ids directly, which are the same numbers as the ids of the items, and finds records in the trash too: the subject is the link, not the item, and `get_item` shows the ends in the trash with their ids, so an agent can remove a link to a thing that was trashed.

The answers of these two tools are keyed by `pair`, the two refs, not by `ref`.

Add the two tools to the list in `Planner::Manifest`:

```ruby
# app/models/planner/manifest.rb
mcp_tools: [
  Planner::Mcp::ListItems, Planner::Mcp::GetItem, Planner::Mcp::CreateItem, Planner::Mcp::UpdateItems,
  Planner::Mcp::TrashItems, Planner::Mcp::RestoreItems, Planner::Mcp::LinkItems, Planner::Mcp::UnlinkItems
],
```

Run the tests of this step. Optionally, run `bin/ci`.

Commit: `Add the link tools`.

## 9. Checks on the whole

Each tool has its tests. This step tests the whole set.

[`test/models/core/mcp_registry_test.rb`](../files/15-mcp-server/test/models/core/mcp_registry_test.rb) looks at the nine real tools, with no test tool: the names, short and in `snake_case`; each declares whether it reads or writes; the annotations say that nothing is destructive and nothing reaches outside; a read-only token gets exactly the three that read; every schema refuses arguments it does not know, so a typo is an error and not a silent no-op; the descriptions are short; and the whole list costs under 9,000 bytes, because an agent pays for the list in every session. It also checks that no stored digest looks like a token.

[`test/integration/mcp_end_to_end_test.rb`](../files/15-mcp-server/test/integration/mcp_end_to_end_test.rb) is the day of an agent, over the endpoint, from the first call: a write token makes a todo, a series and a task, lists the week, changes one occurrence, ticks the task, links two pairs, trashes and restores. A read-only token then reads all of it, gets the same answers, and is refused each of the six tools that write, with nothing changed in the database.

Copy both and run them. They pass at once: the rest of the chapter is what they check. Optionally, run `bin/ci`.

Commit: `Check the MCP tools as a set`.

## 10. Final checks

Run `bin/ci`, then check what the tests cannot.

The checks below make and revoke tokens, make a todo and deactivate a user. They give the same results from a development database in its seeded state, so it is a good idea to reset it first. Stop the server if it is running: the reset replaces the database file, and a running server keeps using the old one. The reset deletes every record, so skip it if you want to keep your data, and expect that some checks need adjusting.

```bash
bin/rails db:reset
```

Start the server again and sign in as `demo-user@example.com`.

### Settings

Open Settings from the sidebar: two cards, Preferences and Access tokens, with the number of tokens. Each of the two pages leads back with "Back to settings", and the Preferences page has no link home. The entry of the sidebar is marked as the current page on all of them.

### A token from the outside

Make two tokens, one read and write and one read only. With the read-and-write one, run the call of step 6 for `tools/list`:

```bash
curl -s localhost:3000/mcp \
  -H "Authorization: Bearer ho_..." \
  -H "Content-Type: application/json" \
  -H "Accept: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```

It lists nine tools. With the read-only token, three. Call `create_item` with the read-only token: the answer is an error that the tool does not exist, and nothing is made. Without a token, the answer is a 401.

### The home page follows

Open the home page of the demo user in a window. With the read-and-write token, call `create_item` for an urgent todo:

```bash
curl -s localhost:3000/mcp \
  -H "Authorization: Bearer ho_..." \
  -H "Content-Type: application/json" \
  -H "Accept: application/json" \
  -d '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"create_item","arguments":{"type":"todo","title":"From an agent","priority":"urgent"}}}'
```

The numbers of the Todos card change in the window within a few seconds, without a click. Call `trash_items` with the id in the answer: they change back, and the Trash card goes up.

### Revoking

Revoke the read-and-write token on the page. The same `curl` call is now a 401. As an administrator, deactivate a user that has a token and then reactivate them: the token is gone and does not come back.

### A real agent

The last check is with a real agent, because the tests only know the endpoint. This is the part that depends on the agent you use.

Every agent that supports MCP over HTTP needs the same three things, and each has its own way to take them:

- the address of the server: `http://localhost:3000/mcp` in development;
- the transport, which is plain HTTP (the "streamable HTTP" transport of the protocol), not a local program that the agent starts;
- a header, `Authorization: Bearer ho_...`, with the token you made on the Settings page.

Some agents take them from a command, some from a configuration file in the project or in your home directory, some from a settings screen. The names of the fields differ and change from one version to the next, so the chapter does not list them. Look for "MCP", "remote server" or "HTTP server" in the documentation of your agent, or ask the agent itself how to do it.

Most agents read their server list when they start, so restart the agent or open a new session after you add it. Then ask it for something that needs the tools, such as "What is on my plan today?". It should start with `overview`. Ask it to add a todo, and check the home page. Do it again with the read-only token: the agent should find that it can read and cannot write, and say so, instead of looking for another way.

Keep in mind that a token in a configuration file is a secret like any other: do not commit it, and revoke it on the Settings page when you stop using that agent.

What these checks and the tests cannot say: how an agent that you do not control uses the tools (the descriptions are short on purpose, and a model may still misread one), what happens behind a proxy (the `Origin` check depends on the proxy forwarding the host and the protocol), and how a screen reader reads the page of a new token. Try them if you can.

Those checks made tokens and records and deactivated a user. Reset the development database again if you want the next chapter to start from the seeded state. Stop the server first, and start it again when you need it:

```bash
bin/rails db:reset
```

## Checkpoint

Where you are: [`files/15-mcp-server/`](../files/15-mcp-server/) holds the files of this chapter.

`bin/ci` passes.

A user makes access tokens on a Settings page, with a Copy button, and an agent with a token reaches one endpoint with nine tools: it reads the plans, makes, changes, trashes and restores events, tasks, todos and series, and links records. A read-only token reaches the tools that read and no others. A change by a tool reaches the open home pages.

Next: [Chapter 16](16-preparing-for-production.md) prepares the application for production.
