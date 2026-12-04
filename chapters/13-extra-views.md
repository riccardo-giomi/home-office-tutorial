# 13 - Extra views

The pages of the planner show what is coming: a day, a week, a month, a list of todos. They do not show what went wrong: the task of last Tuesday that nobody did, the rent that was due on the 5th and that nobody ticked, the deadline in three days among forty ordinary events.

This chapter adds the pages for that.

There are three lists.

Forgotten tasks are the tasks of a day that is over and are still open.

Missed events are the events that track done, whose day is over and that are not done.

Important events are the urgent ones in the days ahead.

Each has a number beside its name in the sidebar and a button or a tab on the page it belongs beside.

A missed event needs an event, and an occurrence of a series is not one until somebody touches it. So the chapter starts by making the past of a series into events, on the first request of the day.

Then "Show in Calendar" and its two siblings open the page at the record, and the menu is divided in sub-headings.

## What you will have at the end

- `materialized_through` on a series and `Planner::Series::CatchUp`: the occurrences of a series that tracks done whose day has passed are saved as events, in one insert, once. The unsaved occurrences are the dates after that day.
- `Planner::CatchUp`, the setting `HOME_OFFICE_CATCH_UP` (`lazy` or `off`), a `catch_up` hook in the manifest of a module and the concern that runs it on the requests of a signed-in user.
- `Core::ErrorLogSubscriber`: a subscriber of `Rails.error` that writes the errors the code reports and handles to the log.
- `Planner::Counts`: the numbers of the sidebar, worked out once per request.
- `Core::Paginated`, a controller concern that pages a relation and redirects past the last page, used by the trash and by the lists below.
- `Planner::PagedAgendaList`, a controller concern and a view for a page of items grouped by day, 25 to a page, used by Forgotten tasks and Missed events, with their tests.
- `Planner::ImportantEvents`, a fourth tab of the agenda with its own page and filters, and the number in the sidebar.
- `at` in the address of "Show in", and `reveal` in the entry: the page opens with the record in the middle of the screen.
- The Planner group of the menu in three sub-headings, Events, Tasks and Todos.
- Demo items for the lists in the development seeds.
- Tests for all of it, including accessibility checks in both themes and checks at 320 pixels.

## The files for this chapter

Every file this chapter adds or changes is in [`files/13-extra-views/`](../files/13-extra-views/), at the same path it has in the application: 89 files.

The text shows the parts that teach something and links the locale files and most tests. When in doubt, compare your file with the copy there.

The migration file names in the directory carry the timestamps of the original application. Yours will have the timestamp of the day you generate them.

Some files grow over two or more steps: the manifest of the Planner, the locale files, `Planner::Counts`, the tests that list the sidebar and the ones that check the pages.

The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter. Where a test file in `files/` has examples for a later step, the text says which ones to leave out for now and in which step they come back.

The Italian texts: the first time a step adds texts, copy their Italian twins from [`core/it.yml`](../files/13-extra-views/config/locales/core/it.yml) or [`planner/it.yml`](../files/13-extra-views/config/locales/planner/it.yml) into your own file, and run `bundle exec i18n-tasks normalize`.

The twins have the same names as the English keys.

## Decisions of this chapter

- "Missed" is a rule on events: the event tracks done, is not done, is active (not abandoned or cancelled, not in the trash) and is dated before today, in the zone of the user. A day is over when it ends, so a task or an event of today is not late, whatever its time.
- The past of a series that tracks done is saved as events. The alternative was to expand the rule from its start for each page that asks, and the cost grows with the age of the series. Saved, it is one event for each occurrence of a series that tracks done (365 a year for a daily one), and the lists find them with one query. A series that does not track done has nothing to miss, so its past is not saved: it is still computed from the rule, as in chapter 12.
- A series remembers how far it was caught up, in a date, `materialized_through`. The days after it are unsaved occurrences, as before. A date before it that has no event is not an occurrence any more, so a change of the rule never makes a past occurrence nor takes one away: "this and following" gives the new part the date of the old one, and "all" with a new rule keeps the latest of the parts.
- Turning on "Show a done checkbox" on a series, or making one that begins in the past with the option turned on, makes the occurrences in past days missed events: the series is counted from where the change applies. A new series that tracks done cannot begin more than a year back (chapter 12), so the history it makes stays within what can be ticked by hand. "This and past" in the delete dialog removes them in one action. The days a series spent in the trash are not considered "missed", and a series that comes back resumes from yesterday.
- Reading never writes, with one exception: the first request of the day makes the events of the days gone by (and the page of the missed events does it itself, so it is right whatever the setting says). It costs one extra query on every other request. `HOME_OFFICE_CATCH_UP` is `lazy` by default, and `off` stops the requests from doing it.
- The three lists share a page: oldest first, grouped by day, 25 to a page, the same entries as the calendar, ticking in place, the dialog of the item, and the focus on the heading when an entry leaves the list. Each is the whole list of the user, and the number in the sidebar is the size of the whole list, not of the page.
- Important is the urgent events from today to a horizon (7 days, 30 days, 6 months, a year), or the urgent and the high ones. A series shows once, with its nearest occurrence that is still to be done.
- The numbers of the sidebar come from one object per request. "Today" is the day of the user.
- "Show in" says which record it is about, and the page opens on it. If the record is not drawn (an event outside of the hours of the grid), the page opens at the top, as before.

---

## 1. The past of a series becomes events

A missed event is an event that is not done, tracks done, and is dated before today. An occurrence of a series is not an event until somebody touches it, so there is nothing to miss: the rent that was due on the 5th and that nobody ticked is not in the database.

This step makes the past of a series real. An occurrence whose day has passed is saved as an event, once, and from then on it is an event like any other: it can be ticked, linked, moved, abandoned or trashed, and a list of missed events can find it with one query.

Only a series that tracks done is caught up, because only its events can be missed. The past of any other series stays as it is, computed from the rule, as in chapter 12.

A series needs to remember how far it has been caught up. That is a date, the watermark: `materialized_through`, the last day whose occurrences were made. The days after it stay unsaved occurrences. A date before it that has no event is not an occurrence any more: a change of the rule moved it away, or somebody deleted it, and history is not rewritten.

Start with the tests.

Copy [`test/models/planner/series_catch_up_test.rb`](../files/13-extra-views/test/models/planner/series_catch_up_test.rb).

It checks that a catch-up makes an event for every date up to a day, from the template of the series, and that the new events have positions of their own.

It also checks that the watermark moves without touching the lock version, that a second call makes nothing, that a date with an event (in any state, the trash included) or a skipped date is not made again, that a rival that made a date first does not break the call, and that only the live series of the user that track done are caught up.

The last examples are about the dates that are still unsaved occurrences: only the ones after the watermark, none in the past without an event, and all of them for a series that was never caught up or does not track done.

Three test files of chapter 12 get new examples, each in a block `describe "after a catch-up"` (the last one in a block of its own):

- [`test/models/planner/recurrence/edit_test.rb`](../files/13-extra-views/test/models/planner/recurrence/edit_test.rb): the part that "this and following" starts takes the watermark of the part it came from, a past event that the new rule does not give becomes an event of its own, a change of the rule on "all" makes neither a past day nor takes one away, and a change of the title reaches the past events.
- [`test/models/planner/recurrence/delete_test.rb`](../files/13-extra-views/test/models/planner/recurrence/delete_test.rb): "this and following" and "this and past" work on events that were made by a catch-up, and no later catch-up makes the trashed ones again.
- [`test/models/planner/series_trashing_test.rb`](../files/13-extra-views/test/models/planner/series_trashing_test.rb): the days a series spent in the trash are not missed days when it comes back.

Copy the three files over yours. They are the ones of chapter 12 plus those examples.

Run them:

```bash
bin/rails test test/models/planner
```

They fail: a series has no `materialized_through`.

Generate the migration:

```bash
bin/rails generate migration AddMaterializedThroughToPlannerSeries
```

Replace its contents:

```ruby
# db/migrate/20261030100000_add_materialized_through_to_planner_series.rb
class AddMaterializedThroughToPlannerSeries < ActiveRecord::Migration[8.1]
  # The last day whose occurrences were saved as events, or NULL if none were. A
  # date after it that has no event is an unsaved occurrence.
  def change
    add_column :planner_series, :materialized_through, :date
    add_check_constraint :planner_series,
      "materialized_through IS NULL OR materialized_through = date(materialized_through)",
      name: "chk_planner_series_materialized_format"
  end
end
```

The check is the one the other date columns of the series have: the text in the column must be a date.

Migrate:

```bash
bin/rails db:migrate
```

Now the catch-up. It is a concern of `Planner::Series`, like the occurrences:

```ruby
# app/models/planner/series/catch_up.rb
# Makes the past of a series into events.
#
# An occurrence whose day has passed becomes an event: unsaved occurrences exist
# only for today and later days. Only a series with `tracks_done` enabled is
# caught up this way, because users must be told about the deadlines they missed
# or the events they forgot to check. Any other series is not changed.
#
# `materialized_through` is the last day that was caught up. A change of the
# rule does not affect the days up to and including it.
#
# The new events are created in a single bulk insert, which keeps the cost low.
#
# What keeps the bulk insert safe is the unique index on the series and the date
# of the occurrence, and the transaction. `insert_all!` raises on a date that a
# concurrent request saved first. A plain `insert_all` would skip that row and
# leave its entity behind.
module Planner::Series::CatchUp
  extend ActiveSupport::Concern

  ITEM_COLUMNS = %w[
    user_id type title notes day starts_at ends_at time_zone tracks_done
    priority series_id occurrence_on
  ].freeze

  class_methods do
    # Catches up every series of the user that is not in the trash, has
    # `tracks_done` enabled and has days left to catch up. Returns the number of
    # events created.
    def catch_up(user, today:)
      owned_by(user).kept.where(tracks_done: true).where(starts_on: ..(today - 1))
        .where("materialized_through IS NULL OR materialized_through < ?", today - 1)
        .sum { |series| series.catch_up(today - 1) }
    end
  end

  # Creates an event for each date of the rule up to and including `through`
  # that has no event and is not excluded, then sets `materialized_through` to
  # `through`. Returns the number of events created.
  def catch_up(through)
    first = [materialized_through&.next_day, starts_on, from_on].compact.max
    return 0 if first > through

    attempts = 0
    begin
      transaction(requires_new: true) do
        range = first..through
        skip = events.where(occurrence_on: range).pluck(:occurrence_on) +
          exclusions.where(excluded_on: range).pluck(:excluded_on)
        made = insert_occurrences(dates(range, skip:))
        # `update_columns` skips validations and leaves `lock_version`
        # unchanged. `update!` and `update_all` would increment it, and an open
        # edit form of this series would be refused as stale.
        update_columns(materialized_through: through)
        made
      end
    rescue ActiveRecord::RecordNotUnique
      attempts += 1
      retry if attempts < 2
      raise
    end
  end

  private

  def insert_occurrences(found)
    return 0 if found.empty?

    built = found.map { |date| build_occurrence(date) }
    stamp = Time.current
    entities = built.map do
      {user_id:, record_type: Planner::Item.base_class.name, created_at: stamp, updated_at: stamp}
    end
    ids = Core::Entity.insert_all!(entities, returning: %w[id]).rows.flatten
    last = Planner::Item.where(user_id:, type: Planner::Event.sti_name).maximum(:position).to_i
    rows = built.each_with_index.map do |event, index|
      event.attributes.slice(*ITEM_COLUMNS).merge(
        "id" => ids.fetch(index), "position" => last + index + 1,
        "created_at" => stamp, "updated_at" => stamp
      )
    end
    Planner::Item.insert_all!(rows)
    found.size
  end
end
```

Most of this is the bulk insert. An event is two rows, an entity and an item with the same id (chapter 5), so the method inserts the entities first, asks the database for their ids (`returning`), and inserts the items with those ids. Every item needs a `position`, unique among the events of the user (chapter 8), so the new ones continue from the highest.

`materialize` of chapter 12 saves one touched occurrence through Active Record, with its validations, and it still does. Here there can be hundreds of events, they come from a template that was already validated, and the unique index and the transaction are the guard.

`update_columns` writes the watermark without validations, and without touching `lock_version` or `updated_at`. That is the point: the catch-up is the clock moving on, not an edit, and a user who has the edit form of the series open must still be able to save it.

`dates` already knows how to skip dates (it was made for the lists of many series), and the catch-up gives it the dates that have events and the skipped ones.

Include the concern in the series. In `app/models/planner/series.rb`, after the line that includes the occurrences:

```ruby
# app/models/planner/series.rb (after include Planner::Series::Occurrences)
include Planner::Series::CatchUp
```

The unsaved occurrences are now the dates after the watermark.

In `app/models/planner/series/occurrences.rb`, add before `build_occurrence`:

```ruby
# app/models/planner/series/occurrences.rb (before build_occurrence)
# The dates in `range` that are unsaved occurrences: dates of the rule after
# `materialized_through` that have no event and are not excluded.
#
# A date up to and including `materialized_through` that has no event is not an
# occurrence: a change of the rule moved it away, or it was deleted.
def unsaved_dates(range, skip: nil)
  range = [range.first, materialized_through&.next_day].compact.max..range.last
  (range.first > range.last) ? [] : dates(range, skip:)
end
```

`dates` stays as it was: the code that edits and deletes needs the dates of the rule, not only the unsaved ones.

Two places ask for the dates of unsaved occurrences only. In the same file, `occurrence` builds an occurrence only when the date is one of them:

```ruby
# app/models/planner/series/occurrences.rb (in occurrence)
events.includes(:entity).find_by(occurrence_on: date) ||
  (build_occurrence(date) if unsaved_dates(date..date).any?)
```

Write it on one line or two, as `standard` leaves it. And in `app/models/planner/occurrences.rb`, in `unsaved_occurrences`, the dates come from the same method:

```ruby
# app/models/planner/occurrences.rb (in unsaved_occurrences)
one.unsaved_dates(range, skip:).map { |date| one.build_occurrence(date) }
```

The edits keep the watermark with the series.

In `app/models/planner/recurrence/edit.rb`, the header gets a rule:

```ruby
# app/models/planner/recurrence/edit.rb (at the end of the list in the header)
# - Dates up to and including `materialized_through` are not recalculated. A new
#   part copies the value of the part it was split from, and a collapsed chain
#   gets the latest value of its parts, so a new rule neither creates nor
#   removes occurrences in the past.
```

In `following`, the new part is created with the watermark of the old one:

```ruby
# app/models/planner/recurrence/edit.rb (in following, where the new part is created)
target = Planner::Series.create!(@series.slice(:user_id, :title, :notes, :priority, :tracks_done, :start_time, :duration_minutes, :time_zone)
  .merge(series_changes).merge(starts_on: anchor, ends_on: old_ends_on, rrule: rule.to_rrule, chain_id: @series.chain_key,
    materialized_through: @series.materialized_through))
```

And in `collapse`, the first part takes the latest watermark of the parts:

```ruby
# app/models/planner/recurrence/edit.rb (in collapse, where the first part is updated)
root.update!(template.merge(series_changes).merge(rrule: rule.to_rrule, ends_on: last.ends_on,
  materialized_through: parts.filter_map(&:materialized_through).max))
```

Without them, a new part would start with no watermark and the next catch-up would make every date of its past again, the ones that the rule edit had moved away included.

One more place. A series that comes back from the trash after some weeks must not find all those days missed. In `restore_group` of `app/models/planner/series.rb`, the first line of the transaction moves the watermark of a series that had been caught up to yesterday, if it was behind:

```ruby
# app/models/planner/series.rb (restore_group)
# A series that was caught up before it was trashed gets `materialized_through`
# set to yesterday, if it was earlier. The days it spent in the trash are not
# counted as missed.
def restore_group
  group = self.class.where(user_id:, deleted_at:).where("id = :key OR chain_id = :key", key: chain_key)
  self.class.transaction do
    group.where.not(materialized_through: nil)
      .update_all(["materialized_through = MAX(materialized_through, ?)", Date.current - 1])
    Core::Entity.where(id: Planner::Item.where(series_id: group.select(:id)).select(:id), deleted_at:)
      .update_all(deleted_at: nil)
    group.update_all(deleted_at: nil)
  end
end
```

A series that was never caught up keeps no watermark and is caught up from its start, as any other.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Commit: `Make the past of a series into events`.

## 2. Catch up on the first request of the day

The catch-up has to run by itself, or the missed events of a series that nobody opened for a week would not be there. Something has to start it, and the choice that works wherever the app runs is a request: a signed-in user asks for any page, and before the page is read, the series that are behind are caught up.

In `lazy` mode, every request costs at least one extra query, which checks whether any series still has past occurrences that need saving as events. The first request of the day finds such series and saves their events. The next ones find none.

Doing this in a request works on any machine, a laptop that is off at night included. A scheduled job would be better: it saves the events once a day, outside the requests, and no request pays for the check. A job needs a machine that stays on, like a server, and chapter 16 adds that setup as an extra mode, `job`.

Alternatively, `off` mode limits the check to the "Missed events" page. It saves one query on every other request, but the "Missed events" count in the sidebar is not guaranteed to be up to date: it stays behind until someone opens that page.

Core must not know about series, so this is a hook of the module manifest, as the purge of the trash is: Core calls the hooks of every module before the page reads anything, and the Planner's makes the events.

How it is set: the environment variable `HOME_OFFICE_CATCH_UP` is `lazy` (the default) or `off`. A word that is not one of them stops the app when it starts, so a typo is found at once.

Start with the tests.

The tests of the chapters before run with the catch-up off, so that a request does not turn the days gone by into events behind a test that is about something else. The tests of this step turn it on for themselves.

Create `test/test_helpers/catch_up_mode.rb`:

```ruby
# test/test_helpers/catch_up_mode.rb
# Sets HOME_OFFICE_CATCH_UP for one test with `use_catch_up(word)`, and sets it
# back to "off" after each test.
#
# Tests run with the catch-up off, so that a request does not turn past days
# into events in a test about something else. The tests of the catch-up turn it
# on.
module CatchUpMode
  def use_catch_up(word)
    ENV["HOME_OFFICE_CATCH_UP"] = word
  end

  def after_teardown
    ENV["HOME_OFFICE_CATCH_UP"] = "off"
  ensure
    super
  end
end
```

In `test/test_helper.rb`, require it, set the default for the whole suite, and include it in the test case:

```ruby
# test/test_helper.rb (after the other require_relative lines)
require_relative "test_helpers/catch_up_mode"

ENV["HOME_OFFICE_CATCH_UP"] = "off"
```

```ruby
# test/test_helper.rb (in ActiveSupport::TestCase, after include QueryCounting)
include CatchUpMode
```

Copy [`test/models/planner/catch_up_test.rb`](../files/13-extra-views/test/models/planner/catch_up_test.rb): the default, the two words, and the error that names the words it takes.

Copy [`test/controllers/catch_up_test.rb`](../files/13-extra-views/test/controllers/catch_up_test.rb).

It checks that a signed-in request makes the events up to yesterday in the zone of the user (at 01:30 in Rome it is already the 12th, and still the 11th in UTC), that a second request inserts nothing, that nothing happens when it is off or the visitor is not signed in, that a request of one user never makes events for another, that a series that does not track done is left alone, and that a page still shows when the catch-up of a module raises.

Copy [`test/models/core/error_log_subscriber_test.rb`](../files/13-extra-views/test/models/core/error_log_subscriber_test.rb). It checks that a reported error reaches the log with its class, message, whether it was handled, its source and its context, at the level of its severity, and that the subscriber is registered, so that `Rails.error.report` is enough.

Run them:

```bash
bin/rails test test/models/planner/catch_up_test.rb test/controllers/catch_up_test.rb test/models/core/error_log_subscriber_test.rb
```

They fail: there is no `Planner::CatchUp` and no `Core::ErrorLogSubscriber`.

The setting and what it runs:

```ruby
# app/models/planner/catch_up.rb
# Selects who turns the past occurrences of series into events, and when.
#
# `HOME_OFFICE_CATCH_UP` has two values:
#
# - `lazy` (default): every request of a signed-in user runs it. It saves
#   events only when a series is behind, normally on the first request of the
#   day.
# - `off`: no request runs it.
#
# The Missed events page calls `run` itself, whatever the value is.
module Planner::CatchUp
  MODES = %w[lazy off].freeze

  # Returns the mode as a symbol: the value given (by default
  # `ENV["HOME_OFFICE_CATCH_UP"]`), or `lazy` if it is blank. Raises
  # ArgumentError for any other word, so a typo stops the app at boot.
  #
  # The environment variable is read on every call, so a test can change the
  # setting.
  def self.mode(value = ENV["HOME_OFFICE_CATCH_UP"])
    word = value.to_s.strip.downcase.presence || "lazy"
    unless MODES.include?(word)
      raise ArgumentError, "HOME_OFFICE_CATCH_UP must be one of #{MODES.join(", ")} (got #{value.inspect})"
    end

    word.to_sym
  end

  def self.lazy? = mode == :lazy

  def self.run(user, today:) = Planner::Series.catch_up(user, today:)
end
```

Reading the variable at each call is what lets a test change it.

An initializer asks for the mode once when the app starts, so a mistyped word is an error then and not on some later request:

```ruby
# config/initializers/catch_up.rb
# Raises at boot if HOME_OFFICE_CATCH_UP has an unknown value, instead of on a
# later request.
Rails.application.config.after_initialize { Planner::CatchUp.mode }
```

The manifest gets a new hook, `catch_up`. In `app/models/core/module_manifest.rb`, add it to the fields and to the comment:

```ruby
# app/models/core/module_manifest.rb
# What a module tells Core about itself, so Core never edits to add a module.
Core::ModuleManifest = Data.define(
  :name, :navigation, :setup_steps, :trash, :linkable_kinds, :purge,
  :catch_up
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
  def initialize(
    name:, navigation: [], setup_steps: [], trash: nil, linkable_kinds: [],
    purge: nil, catch_up: nil
  ) = super
end
```

In `app/models/core/modules.rb`, after `purge_expired`:

```ruby
# app/models/core/modules.rb (after purge_expired)
# Calls the `catch_up` hook of every module for the user. An error raised by a
# hook is reported with `Rails.error.report` and does not stop the request.
def catch_up(user, today:)
  all.filter_map(&:catch_up).each do |hook|
    hook.call(user, today)
  rescue => error
    Rails.error.report(error, handled: true)
  end
end
```

A catch-up is a convenience for the page, not part of it: if one fails, the error is reported and the page is shown. `Rails.error.report` is the framework's way to tell the subscribers of `Rails.error` about an error. A Rails application has none by default, so with no subscriber the report goes nowhere: no log line, and nothing else. The error would be handled and invisible.

Add a subscriber that writes the errors to the log:

```ruby
# app/models/core/error_log_subscriber.rb
# Writes the errors reported with `Rails.error` to the Rails log.
#
# Rails has no subscriber by default, so an error that the code reports and
# then handles (see `Core::Modules.catch_up`) would leave no trace anywhere.
#
# `Rails.error` calls `report` on every subscriber with the error and the
# keyword arguments below. `report` must not raise.
class Core::ErrorLogSubscriber
  LEVELS = {error: :error, warning: :warn, info: :info}.freeze
  BACKTRACE_LINES = 5

  def report(error, handled:, severity:, context:, source:)
    Rails.logger.public_send(LEVELS.fetch(severity), message(error, handled:, context:, source:))
  end

  private

  def message(error, handled:, context:, source:)
    state = handled ? "handled" : "unhandled"
    lines = Rails.backtrace_cleaner.clean(error.backtrace || []).first(BACKTRACE_LINES)
    ["#{error.class}: #{error.message} (#{state}, source: #{source}, context: #{context.inspect})", *lines].join("\n")
  end
end
```

A subscriber is any object with a `report` method that takes those arguments. `severity` is `:error`, `:warning` or `:info`, and `handled` says whether the code went on after the error. The backtrace is cut to the lines of the application and the first five of them.

Register it when the app has initialized, because the class is autoloaded:

```ruby
# config/initializers/error_log.rb
# Logs the errors reported with `Rails.error`.
#
# The subscriber is created after the app has initialized because it is an
# autoloaded class.
Rails.application.config.after_initialize do
  Rails.error.subscribe(Core::ErrorLogSubscriber.new)
end
```

The Planner's hook, in `app/models/planner/manifest.rb`, after `purge:`:

```ruby
# app/models/planner/manifest.rb (after purge:)
catch_up: lambda do |user, today|
  Planner::CatchUp.run(user, today:) if Planner::CatchUp.lazy?
end,
```

Core runs the hooks in a controller concern:

```ruby
# app/controllers/concerns/core/catch_up.rb
# Runs the `catch_up` hook of every module for the signed-in user, before the
# action. The Planner uses it to turn the occurrences up to yesterday into
# events.
#
# Include it after RequestPreferences, which sets the time zone, so `today` is
# the date in the user's time zone.
#
# It does nothing for visitors who are not signed in.
module Core::CatchUp
  extend ActiveSupport::Concern

  included do
    before_action :catch_up_modules
  end

  private

  def catch_up_modules
    Core::Modules.catch_up(Current.user, today: Date.current) if Current.user
  end
end
```

Include it in `app/controllers/application_controller.rb`, after `RequestPreferences`, which sets the zone around the action:

```ruby
# app/controllers/application_controller.rb (after include RequestPreferences)
# Keep under RequestPreferences so that the timezone is set correctly.
include Core::CatchUp
```

Run the tests of the step again. They pass. Optionally, run `bin/ci`: the tests of the chapters before do not change, because they run with the catch-up off.

Commit: `Catch up on the first request of the day`.

## 3. Forgotten tasks

A task has a day to be done on. If task a is not completed in time and enough time passes, it's easy to lose it.

This step adds a list of forgotten tasks: the open tasks dated before today, oldest first, grouped by day.

It is the first of three lists of "what is late", and the two that follow (missed events, important events) share most of it, so this step makes the parts they share.

The list is a page of its own, reached from the Schedule by a button and from the sidebar by an entry. Both show how many tasks are on it, as a number beside the name.

The numbers are worked out once per request, by one object, `Planner::Counts`. The sidebar asks for them on every page and the page of the list asks again.

The rules, which the tests state:

- A task is forgotten when it is not done, not abandoned, not in the trash, and its day is before today in the zone of the user. A task of today is not forgotten until the day ends, whatever its time.
- Only tasks. A todo has no day (one that was a task once may hold a day, and it is still not a task), and an event that was not ticked is a different list.
- Only the tasks of the user.
- Oldest first, 25 to a page, with the pagination of the trash. A page that is gone (the tasks of the last page were ticked) goes to the last one that is there.

Start with the tests.

Copy [`test/models/planner/task_test.rb`](../files/13-extra-views/test/models/planner/task_test.rb), the one of chapter 7 plus a block `describe ".forgotten"`: what is on the list and what is not.

Copy [`test/models/planner/counts_test.rb`](../files/13-extra-views/test/models/planner/counts_test.rb), and leave out for now the examples "counts the missed events" and "counts the important events": they come back in steps 4 and 5. The file sets the clock at 22:00 on a Wednesday in New York, which is already Thursday in UTC, and checks that `forgotten` takes today from the zone of the user and equals the size of the list, that `Planner::Counts.for` gives the same object for the rest of the request, that `reset` gives a new one, and that a number that is asked twice asks the database once.

The two lists that are "of what is late" have the same behavior, so their controller tests share a module of examples, as the pages of the three kinds of item do.

Copy [`test/controllers/planner/shared_paged_agenda_list.rb`](../files/13-extra-views/test/controllers/planner/shared_paged_agenda_list.rb).

The module says at its top what the test that includes it must define: the path, the title, the empty text, a method that makes one late item, and the text of the badge.

The examples: an anonymous visitor goes to sign in; the empty list says so; the items come oldest first, grouped by day, each with a done box and a link that remembers the page; a day counts as late only when it is over in the zone of the user (at 22:00 on the 9th in New York, already the 10th in UTC); the list pages 25 at a time with the pages labeled, goes to the last page for a page that is not there and to the first for nonsense; sixty items ask as many questions as three; the sidebar badge is the size of the whole list on any page, absent when the list is empty, and stops at "99+".

Copy [`test/controllers/planner/forgotten_tasks_controller_test.rb`](../files/13-extra-views/test/controllers/planner/forgotten_tasks_controller_test.rb).

It includes the module, and adds what only this list says: which of the tasks of the fixtures are forgotten (with the clock at the 9th of October 2026, "Renew the passport", "Pay the rent" and "Buy stamps"), that a todo holding an old day is not, and that the Schedule has a button to the list with the count.

The system tests are shared in the same way.

Copy [`test/system/planner/paged_agenda_list_examples.rb`](../files/13-extra-views/test/system/planner/paged_agenda_list_examples.rb) and [`test/system/planner/forgotten_tasks_test.rb`](../files/13-extra-views/test/system/planner/forgotten_tasks_test.rb).

They check the page with axe in both themes, with items and without, and at 320 pixels with a title of 255 characters with no spaces. They tick the first item, tick the last one, abandon one in its dialog, and change the day of one to today in its dialog: in every case the item leaves the list and the focus goes to the heading of the page, not to the top of the document. And they page with the keyboard.

Two more files that you have get an example each:

- [`test/models/planner/back_location_test.rb`](../files/13-extra-views/test/models/planner/back_location_test.rb): the example that accepts the list of forgotten tasks, with its page in the address.
- [`test/controllers/planner/shared_item_pages.rb`](../files/13-extra-views/test/controllers/planner/shared_item_pages.rb): the example "links back to the list of forgotten tasks it came from, by its name".

Copy both files over yours. Leave out of each the examples about the missed events and the important events: they come back in the next steps.

Run the tests of the step:

```bash
bin/rails test test/models/planner/task_test.rb test/models/planner/back_location_test.rb test/controllers/planner
```

They fail: a task has no `forgotten`.

The rule is a scope of the task:

```ruby
# app/models/planner/task.rb (after listing_page)
# The tasks that are not done, not abandoned, not in the trash and dated before
# `today`, a date in the time zone of the user. Use with `owned_by`.
scope :forgotten, ->(today) do
  kept.where(state: "active", done_at: nil).where(day: ...today)
end
```

`today` is a parameter, not `Date.current` inside the scope, so the caller says what "today" is. `...today` is a range that stops before `today`.

Now the object that works the numbers out. It lives for a request: `Current` is the place for what belongs to the request, so it gets one more attribute.

In `app/models/current.rb`:

```ruby
# app/models/current.rb
class Current < ActiveSupport::CurrentAttributes
  attribute :session, :counts
  delegate :user, to: :session, allow_nil: true
end
```

```ruby
# app/models/planner/counts.rb
# The numbers shown by the sidebar badges.
# `Planner::Counts.for` returns one instance for each user and request, and each
# number is queried at most once.
#
# Only records of the user that are not in the trash are counted. "Today" is the
# date in the time zone of the user. The request sets it before the first call.
class Planner::Counts
  def self.for(user)
    Current.counts ||= {}
    Current.counts[user.id] ||= new(user, today: Date.current)
  end

  def self.reset = (Current.counts = nil)

  def initialize(user, today:)
    @user = user
    @today = today
  end

  def forgotten = (@forgotten ||= Planner::Task.owned_by(@user).forgotten(@today).count)
end
```

`Planner::Counts.for(user)` gives the same object for the whole request, so asking `forgotten` twice asks the database once. `Current` is emptied between requests and between tests. `reset` is there for a test that makes more than one request.

Now the page. First, the paging. The trash page of chapter 9 pages its items and redirects to the last page when the page number is past the end, and the new lists need the same.

That code becomes a concern of Core that both use:

```ruby
# app/controllers/concerns/core/paginated.rb
# Pages a relation in a controller action.
module Core::Paginated
  extend ActiveSupport::Concern
  include Pagy::Method

  PER_PAGE = 25

  private

  # Returns the Pagy object and the records of the requested page.
  #
  # If the page number is past the last page (records were deleted or moved since
  # the address was saved), it redirects to the last page and returns nil. The
  # action must then stop with `return if performed?`.
  #
  # `url_options` are the parameters of the address, besides `page`, that the
  # redirect keeps: the ones in the query string, such as `type:`. The path
  # parameters of the current action are always kept.
  def paginate(relation, limit: PER_PAGE, **url_options)
    pagy, records = pagy(:offset, relation, limit:)
    return [pagy, records] unless records.empty? && pagy.page > pagy.last

    redirect_to url_for(url_options.merge(page: pagy.last))
    nil
  end
end
```

`paginate` returns what `pagy` returns, or `nil` after it has redirected, so an action that calls it stops with `return if performed?`. `type:` in the trash is in the query string, which a redirect does not keep unless it is told, so the caller passes it as `url_options`.

The trash controller uses it, and its own redirect goes away. In `app/controllers/planner/trashes_controller.rb`, replace `include Pagy::Method` and the first lines of `show`:

```ruby
# app/controllers/planner/trashes_controller.rb
# The trash of the Planner.
#
# Every trashed item, all kinds together or one kind, to restore or to empty for
# good.
class Planner::TrashesController < ApplicationController
  include Core::Paginated

  def show
    @trash = Planner::Trash.new(Current.user, type: params[:type])
    @pagy, @items = paginate(@trash.items, type: @trash.type)
  end
```

Then the concern for the pages that list items by day, and a controller for this list:

```ruby
# app/controllers/concerns/planner/paged_agenda_list.rb
# Index action for a page that lists items grouped by day, 25 items per page,
# oldest day first.
#
# The including controller defines two private methods:
#
# - `items`: the relation of the items to list.
# - `back_path`: the path that the Back link of the page goes to.
#
# The texts of the page are under `planner.<controller name>.index`.
module Planner::PagedAgendaList
  extend ActiveSupport::Concern
  include Core::Paginated

  included do
    helper_method :back_path
  end

  def index
    @pagy, page_items = paginate(items.order(:day, :starts_at, :id))
    return if performed?

    @kind = controller_name
    @items_by_day = page_items.group_by(&:day)
    @link_index = Core::LinkIndex.new(page_items.map(&:id))
    render "planner/paged_agenda_lists/index"
  end
end
```

`@link_index` is what the entries need to show their links, as on every page that draws entries. The controller that includes the concern defines `items` and `back_path`:

```ruby
# app/controllers/planner/forgotten_tasks_controller.rb
# Lists the tasks that are dated before today and still open. From the list, a
# task can be marked done, given a new day or abandoned.
class Planner::ForgottenTasksController < ApplicationController
  include Planner::PagedAgendaList

  private

  def items = Planner::Task.owned_by(Current.user).forgotten(Date.current)

  def back_path = planner_schedule_path
end
```

The view is shared too, and it finds its texts by the name of the controller:

```erb
<%# app/views/planner/paged_agenda_lists/index.html.erb %>
<% content_for :title, t("planner.#{@kind}.index.title") %>
<%# Marking an item done or changing it in the dialog refreshes this page; morphing keeps the scroll position and the focus %>
<% turbo_refreshes_with method: :morph, scroll: :preserve %>
<div class="w-full" data-controller="focus-fallback">
  <%= render Core::UI::PageHeaderComponent.new(title: t("planner.#{@kind}.index.title"), back_href: back_path, back_label: t("planner.#{@kind}.index.back")) %>
  <p class="mb-4"><%= t("planner.#{@kind}.index.intro") %></p>
  <%= render Core::UI::AgendaListComponent.new(
        days: @items_by_day.keys.map { |date| {date:, entries: entries_by_day(@items_by_day).fetch(date, [])} },
        today: Date.current, empty_text: t("planner.#{@kind}.index.empty")
      ) %>
  <%= render Core::UI::PaginationComponent.new(pagy: @pagy, label: t("planner.paged_agenda_lists.index.pages")) %>
  <%= item_dialog %>
</div>
```

It is the agenda list of chapter 6 without a "now" marker, with the item dialog, and it morphs when it refreshes, as the todo list does. The wrapper `focus-fallback` is the Stimulus controller of chapter 8: when the entry that had the focus leaves the list (ticked, abandoned, moved to another day), the focus goes to the heading of the page. Without it a keyboard user would find the focus gone to the top of the document.

The Back link of the header goes to `back_path`, which each controller gives. The concern makes it available to the view as a helper method.

The route, in `config/routes.rb`, in the `planner` namespace after the schedule:

```ruby
# config/routes.rb (in namespace :planner, after resource :schedule)
resources :forgotten_tasks, only: :index
```

The pages an item can go back to. In `app/models/planner/back_location.rb`, the pattern gets the new page (and the header says so):

```ruby
# app/models/planner/back_location.rb
# The page a visit to an item started from, with its view and date: the
# Calendar, the Agenda, the Schedule, the Todos, or one of the lists of late
# items. The Back link of the item goes there.
#
# The item pages carry it in a `back` parameter and return to it.
# Only those pages (and a plain query string) are accepted, so the
# parameter can never send anyone to another page or site.
class Planner::BackLocation
  ALLOWED = %r{\A/planner/(?<page>calendar|agenda|schedule|todos|forgotten_tasks)(?:\?[A-Za-z0-9_=&%.:-]*)?\z}
```

The sidebar entry, in `app/models/planner/manifest.rb`, after the schedule:

```ruby
# app/models/planner/manifest.rb (in navigation, after the schedule)
Core::NavItem.new(label_key: "planner.nav.forgotten_tasks",
  route: :planner_forgotten_tasks_path, icon: :warning,
  group_key: "planner.nav.groups.planner",
  badge: ->(user) { Planner::Counts.for(user).forgotten },
  badge_label_key: "planner.nav.forgotten_tasks_badge"),
```

`badge` is the way a navigation item shows a number since chapter 9, and the badge component hides it at zero and stops at "99+".

The button on the Schedule. A helper builds it, because the other lists have the same:

```ruby
# app/helpers/planner/counted_buttons_helper.rb
# A button with a counter badge.
module Planner::CountedButtonsHelper
  # The link to the list of forgotten tasks, with the number of items on that
  # list.
  def forgotten_tasks_button
    counted_button(
      planner_forgotten_tasks_path, t("planner.schedules.show.forgotten"),
      Planner::Counts.for(Current.user).forgotten, "forgotten_tasks"
    )
  end

  private

  def counted_button(href, label, count, kind)
    render(Core::UI::ButtonComponent.new(variant: :secondary, href:)) do
      safe_join([
        label,
        render(Core::UI::BadgeComponent.new(count:, label: t("planner.nav.#{kind}_badge", count:)))
      ])
    end
  end
end
```

In `app/views/planner/schedules/show.html.erb`, the toolbar gets a trailing part:

```erb
<%# app/views/planner/schedules/show.html.erb (in the toolbar, after the leading part) %>
<% toolbar.with_trailing do %>
  <%= forgotten_tasks_button %>
<% end %>
```

The texts. Copy their Italian twins, as in the steps before. In `config/locales/planner/en.yml`:

```yaml
# config/locales/planner/en.yml (merge)
planner:
  paged_agenda_lists:
    index:
      pages: Pages
  forgotten_tasks:
    index:
      back: Back to schedule
      empty: Nothing was forgotten.
      intro: Tasks from earlier days that are still open. Tick them off, give them a new day or abandon them.
      title: Forgotten tasks
  items:
    back:
      forgotten_tasks: Back to forgotten tasks
  nav:
    forgotten_tasks: Forgotten tasks
    forgotten_tasks_badge:
      one: "%{count} forgotten task"
      other: "%{count} forgotten tasks"
  schedules:
    show:
      forgotten: Forgotten tasks
```

The texts are complete sentences with a full stop, and the names and fragments without one: the rule of the interface since chapter 4.

The view builds the keys inside `t()` from the name of the list (`t("planner.#{@kind}.index.title")`), one interpolated part that `i18n-tasks` follows.

Four tests that you have list the entries of the sidebar, and the new one changes them.

In `test/controllers/planner/todos_controller_test.rb`, the example "is the last entry of the Planner group of the sidebar" says what comes before Todos now:

```ruby
# test/controllers/planner/todos_controller_test.rb
it "is the last entry of the Planner group of the sidebar, after the list of forgotten tasks" do
  sign_in_as admin
  get root_path
  links = css_select("nav#sidebar a").map { |link| link.xpath("text()").text.squish }
  assert_equal ["Forgotten tasks", "Todos", "Users"], links.values_at(links.index("Todos") - 1, links.index("Todos"), links.index("Todos") + 1)
end
```

In `test/controllers/planner/schedules_controller_test.rb`, in `describe "in the sidebar"`, replace the example "is the third entry of the Planner group, before Todos" with:

```ruby
# test/controllers/planner/schedules_controller_test.rb
it "is the first entry of the Tasks group, before the forgotten tasks and the Todos" do
  get planner_schedule_path
  links = css_select("nav#sidebar a").map { |link| link.xpath("text()").text.squish }
  assert_equal ["Schedule", "Forgotten tasks", "Todos"], links[links.index("Schedule")..links.index("Todos")]
end
```

In `test/integration/sidebar_navigation_test.rb`, the two lists become `["Home", "Calendar", "Agenda", "Schedule", "Forgotten tasks", "Todos", "Preferences", "Trash"]` for a member and `["Home", "Calendar", "Agenda", "Schedule", "Forgotten tasks", "Todos", "Users", "Theme", "Preferences", "Trash"]` for an admin.

In `test/models/core/modules_test.rb`, in "lays the sidebar out as Home, the Planner, then Admin; Preferences sits at the bottom", the two lists of routes get `planner_forgotten_tasks_path` between `planner_schedule_path` and `planner_todos_path`.

Run the tests again: they pass. Optionally, run `bin/ci`.

Open the Schedule: the button "Forgotten tasks" is on the right of the toolbar, and the sidebar has the entry. With the fixtures of the tests there is nothing to see yet. Make a task with a day in the past, or wait for the demo seeds of a later step, and the number appears beside both.

Commit: `List the forgotten tasks`.

## 4. Missed events

An event does not have a state of its own that says it was missed. An event can track done (it has the box), and when its day is over and the box is not ticked, it was missed: a rent was not paid, a form was not sent.

This step adds the list of the missed events, and it reuses what we made for the forgotten tasks page: the same concern, the same view, the same shared tests. What it adds is the rule of "missed", the catch-up that the page runs by itself, and the buttons on the two pages that show events.

The rule: an event is missed when it tracks done, is not done, is not abandoned or cancelled, is not in the trash, and its day is before today in the zone of the user. Only entities that are events and track done are shown here.

The page makes sure that the past of every series is already events (as in saved occurrences, not "ghosts") before it reads them, whatever `HOME_OFFICE_CATCH_UP` says.

The sidebar and the buttons count events, so they are right once a request has caught up, which in the default mode is the first one of the day. The page is the place where it cannot be wrong.

Start with the tests.

Copy [`test/models/planner/event_test.rb`](../files/13-extra-views/test/models/planner/event_test.rb), the one of chapter 5 plus a block `describe ".missed"`, and leave out for now the block `describe "#reveal_key"` (step 6).

In `test/models/planner/counts_test.rb`, the example you left out in the step before, in the block `describe "the lists"`:

```ruby
# test/models/planner/counts_test.rb (in describe "the lists")
it "counts the missed events" do
  event("Missed", day: today - 2, tracks_done: true)
  _(counts.missed).must_equal 1
  _(counts.missed).must_equal Planner::Event.owned_by(user).missed(today).count
end
```

Copy [`test/controllers/planner/missed_events_controller_test.rb`](../files/13-extra-views/test/controllers/planner/missed_events_controller_test.rb).

It includes the shared examples of the step before, and adds the rule (what is on the list and what is not, one example for all of the exclusions), the past occurrences of a series that tracks done and not of one that does not, even with the catch-up off, that a deleted date and a trashed series leave no event on the list, that a ticked event leaves it, and that the Calendar and the Agenda have a button to the list with the count.

Copy [`test/system/planner/missed_events_test.rb`](../files/13-extra-views/test/system/planner/missed_events_test.rb): the shared system examples again, the way from the Calendar and the Agenda, and a series that was never opened whose past days are on the list as soon as the page is opened.

Two files that you have get an example each, the one for the missed events that you left out in the step before:

- [`test/models/planner/back_location_test.rb`](../files/13-extra-views/test/models/planner/back_location_test.rb): "accepts the list of missed events".
- [`test/controllers/planner/shared_item_pages.rb`](../files/13-extra-views/test/controllers/planner/shared_item_pages.rb): "links back to the list of missed events it came from, by its name".

Run the tests of the step:

```bash
bin/rails test test/models/planner test/controllers/planner
```

They fail: an event has no `missed`.

The rule is a scope of the event, like the forgotten one of the task:

```ruby
# app/models/planner/event.rb (after listing_page)
# The events that are active, not in the trash, have `tracks_done` enabled, are
# not done and are dated before `today`, a date in the time zone of the user.
# Use with `owned_by`.
#
# Unsaved occurrences are not included: Series::CatchUp saves the occurrences of
# a series with `tracks_done` once their day has passed.
scope :missed, ->(today) do
  kept.where(state: "active", tracks_done: true, done_at: nil).where(day: ...today)
end
```

The number, in `Planner::Counts`, next to the other:

```ruby
# app/models/planner/counts.rb (after forgotten)
def missed = (@missed ||= Planner::Event.owned_by(@user).missed(@today).count)
```

The controller. The concern asks the including controller for `items` and `back_path`, and this one starts the `items` with the catch-up:

```ruby
# app/controllers/planner/missed_events_controller.rb
# Lists the events that track done, are not done and are dated before today.
# From the list, an event can be marked done, given a new day or abandoned.
#
# The list needs the past occurrences of series saved as events, so this
# controller runs the catch-up itself, whatever HOME_OFFICE_CATCH_UP is set to.
class Planner::MissedEventsController < ApplicationController
  include Planner::PagedAgendaList

  private

  def items
    Planner::CatchUp.run(Current.user, today: Date.current)
    Planner::Event.owned_by(Current.user).missed(Date.current)
  end

  def back_path = planner_calendar_path
end
```

When the catch-up has already run, this is one query that finds nothing to do.

The route, in `config/routes.rb`, next to the other:

```ruby
# config/routes.rb (in namespace :planner, after forgotten_tasks)
resources :missed_events, only: :index
```

In `app/models/planner/back_location.rb`, the pattern takes `missed_events`:

```ruby
# app/models/planner/back_location.rb
ALLOWED = %r{\A/planner/(?<page>calendar|agenda|schedule|todos|forgotten_tasks|missed_events)(?:\?[A-Za-z0-9_=&%.:-]*)?\z}
```

The sidebar entry goes in the group of the events: after the agenda and before the schedule. In `app/models/planner/manifest.rb`:

```ruby
# app/models/planner/manifest.rb (in navigation, between the agenda and the schedule)
Core::NavItem.new(label_key: "planner.nav.missed_events",
  route: :planner_missed_events_path, icon: :warning,
  group_key: "planner.nav.groups.planner",
  badge: ->(user) { Planner::Counts.for(user).missed },
  badge_label_key: "planner.nav.missed_events_badge"),
```

The button is the same as the one of the Schedule. In `app/helpers/planner/counted_buttons_helper.rb`, before `private`:

```ruby
# app/helpers/planner/counted_buttons_helper.rb (after forgotten_tasks_button)
def missed_events_button
  counted_button(
    planner_missed_events_path, t("planner.calendars.show.missed"),
    Planner::Counts.for(Current.user).missed, "missed_events"
  )
end
```

The Calendar and the Agenda have one secondary button already, the way to the other page. The two buttons go side by side in the trailing part of the toolbar, and wrap on a narrow screen.

In `app/views/planner/calendars/show.html.erb`, replace the button in the toolbar:

```erb
<%# app/views/planner/calendars/show.html.erb (in the trailing part of the toolbar) %>
<div class="flex flex-wrap gap-2">
  <%= missed_events_button %>
  <%= render(Core::UI::ButtonComponent.new(variant: :secondary, href: planner_agenda_path(**@period.to_params))) { t(".in_agenda") } %>
</div>
```

And the same in `app/views/planner/agendas/show.html.erb`:

```erb
<%# app/views/planner/agendas/show.html.erb (in the trailing part of the toolbar) %>
<div class="flex flex-wrap gap-2">
  <%= missed_events_button %>
  <%= render(Core::UI::ButtonComponent.new(variant: :secondary, href: planner_calendar_path(**@period.to_params))) { t(".in_calendar") } %>
</div>
```

The texts, in English and then their Italian twins. In `config/locales/planner/en.yml`:

```yaml
# config/locales/planner/en.yml (merge)
planner:
  calendars:
    show:
      missed: Missed events
  items:
    back:
      missed_events: Back to missed events
  missed_events:
    index:
      back: Back to calendar
      empty: Nothing was missed.
      intro: Events you wanted to see done on days that are over. Tick them off, give them a new day or abandon them.
      title: Missed events
  nav:
    missed_events: Missed events
    missed_events_badge:
      one: "%{count} missed event"
      other: "%{count} missed events"
```

The shared view of step 3 builds these keys from the name of the list, as for the forgotten tasks.

In `test/controllers/planner/agendas_controller_test.rb`, the example that counts the badges of the page ("main span.badge") means the badges of priority.

The button of the missed events has a badge too, when there are some, and it is not one of those. Count only the ones that are an image with a label, as the priority badges are:

```ruby
# test/controllers/planner/agendas_controller_test.rb
assert_select "main span.badge[role=img]", count: 1
```

The tests that list the sidebar have one more entry.

In `test/integration/sidebar_navigation_test.rb`, "Missed events" goes between "Agenda" and "Schedule" in both lists.

In `test/models/core/modules_test.rb`, `planner_missed_events_path` goes between `planner_agenda_path` and `planner_schedule_path` in both lists of routes.

Run the tests again: they pass. Optionally, run `bin/ci`.

Commit: `List the missed events`.

## 5. Important events

The agenda reads the events by month, week or day. None of them answers "what do I have to take care of in the next days?" when it is buried in a month of ordinary ones.

This step adds a fourth view of the agenda, Important: the events with the highest priority from today on, as a list, earliest first. It is a tab of the agenda, so it is read as another way to look at the same events, and it has an entry in the sidebar with the number of what is on it.

The page has two choices, as links that keep each other in the address: how far ahead to look (7 days, 30 days, 6 months or a year) and how important an event must be (urgent, or urgent and high). A word the page does not know is the default: an old address must not break it.

A series shows once, with its nearest occurrence that still needs to be done. The page does not list a daily series as seven events, nor make an event for each of the 365 days of the year ahead to find them: the events there are come from the database, the unsaved occurrences from the rule, and the first of each series wins.

Start with the tests.

Copy [`test/models/planner/important_events_test.rb`](../files/13-extra-views/test/models/planner/important_events_test.rb). It checks which events are on the list (urgent, from today to the horizon, earliest first; high ones when asked for; widened by the horizon; the defaults for words it does not know; not what is done, abandoned, cancelled, trashed, another kind of item or another user's), how a series shows (once, with its nearest date; the next date when the nearest is done, abandoned or taken off; an urgent occurrence of a series that is not urgent; not a series that is not important enough, in the trash, another user's or over), and the count.

Copy [`test/controllers/planner/important_events_controller_test.rb`](../files/13-extra-views/test/controllers/planner/important_events_controller_test.rb): the page when there is nothing, the order, a series shown once and drawn from the rule (nothing is saved), the choices read from the address and linked to each other, the tab of the agenda views, the number of queries that does not grow with the events, the tab and the badge with the count of the default list whatever filters the page has, and no badge when there is nothing.

Copy [`test/system/planner/important_events_test.rb`](../files/13-extra-views/test/system/planner/important_events_test.rb): axe in both themes, with events and without, 320 pixels with a title of 255 characters, the way from the agenda and the filters as links, ticking an event that tracks done (it leaves the list and the focus goes to the heading), and the keyboard.

Two files that you have get an example each, the last of the three:

- [`test/models/planner/back_location_test.rb`](../files/13-extra-views/test/models/planner/back_location_test.rb): "accepts the important events, with their filters".
- [`test/controllers/planner/shared_item_pages.rb`](../files/13-extra-views/test/controllers/planner/shared_item_pages.rb): "links back to the important events it came from, by its name".

In `test/models/planner/counts_test.rb`, the last example, in the block `describe "the lists"`:

```ruby
# test/models/planner/counts_test.rb (in describe "the lists")
it "counts the important events" do
  event("Urgent", priority: "urgent")
  _(counts.important).must_equal 1
  _(counts.important).must_equal Planner::ImportantEvents.new(user, today:).count
end
```

Copy [`test/integration/counts_per_page_test.rb`](../files/13-extra-views/test/integration/counts_per_page_test.rb): the page of the important events, which shows the number in the sidebar, in the tab and in its own list, expands the rules of the urgent series two times at most, not three.

Run the tests of the step:

```bash
bin/rails test test/models/planner test/controllers/planner test/integration/counts_per_page_test.rb
```

They fail: there is no `Planner::ImportantEvents`.

Generate the migration for an index that the query uses:

```bash
bin/rails generate migration AddImportantIndexToPlannerItems
```

```ruby
# db/migrate/20261030110000_add_important_index_to_planner_items.rb
class AddImportantIndexToPlannerItems < ActiveRecord::Migration[8.1]
  # Index for the Important list: user and type, then priority, then day.
  def change
    add_index :planner_items, %i[user_id type priority day], name: "index_planner_items_important"
  end
end
```

```bash
bin/rails db:migrate
```

The query to find the events asks for one user, one kind, a priority and a range of days. With this index, SQLite searches on all four. The index that the calendar uses (by day) would do at the size of a personal calendar, and this one is there so the page keeps its time when the calendar grows.

> **Nerd corner: is the query using the index?**
>
> SQLite can tell how it will run a query. In `bin/rails console`, with at least one user in the database:
>
> ```ruby
> Planner::Event.owned_by(User.first).kept.where(state: "active", done_at: nil, priority: "urgent", day: Date.current..Date.current + 6).explain
> ```
>
> Among the lines it prints there is `SEARCH planner_items USING INDEX index_planner_items_important (user_id=? AND type=? AND priority=? AND day>? AND day<?)`: the four conditions are searched in the index. `SCAN planner_items` would mean a pass over the whole table. Run it again after any change to the query or to the index.

The page asks two things that `Planner::Occurrences` made private in chapter 12: to sort events by day and time, and to build the unsaved occurrences of some series. Make them public, in `app/models/planner/occurrences.rb`:

```ruby
# app/models/planner/occurrences.rb
module Planner::Occurrences
  def self.for(user, range)
    rows = Planner::Event.owned_by(user).kept.on_days(range).to_a
    series = Planner::Series.owned_by(user).kept.overlapping(range).to_a
    chronological(rows + unsaved_occurrences(series, range))
  end

  # Sorts by day. On the same day, events without a time come first, then the
  # others by time.
  def self.chronological(events)
    events.sort_by do |event|
      [event.day, event.starts_at ? 1 : 0, event.starts_at.to_i, event.id.to_i]
    end
  end

  # The unsaved occurrences of the series inside the range. It runs one query
  # for each kind of data (exclusions, events), not one for each series.
  def self.unsaved_occurrences(series, range)
    return [] if series.empty?

    ids = series.map(&:id)
    excluded = Planner::SeriesExclusion.where(series_id: ids, excluded_on: range)
      .pluck(:series_id, :excluded_on).group_by(&:first)
    taken = Planner::Event.where(series_id: ids, occurrence_on: range)
      .pluck(:series_id, :occurrence_on).group_by(&:first)
    series.flat_map do |one|
      skip = (excluded.fetch(one.id, []) + taken.fetch(one.id, [])).map(&:last)
      one.unsaved_dates(range, skip:).map { |date| one.build_occurrence(date) }
    end
  end
end
```

The only differences with the file of chapter 12 are the public `chronological`, which is the sort of `for` moved to a method of its own, and the end of the file, which no longer has `private_class_method`.

Now the query object:

```ruby
# app/models/planner/important_events.rb
# The events that matter in the days ahead: events with priority urgent (minimum
# `urgent`) or urgent and high (minimum `high`), from today to the last day of
# the horizon, earliest first.
#
# A series appears once, as its nearest occurrence that is not done. Saved
# events come from the database and unsaved occurrences are built from the rule,
# so this class never saves an occurrence.
class Planner::ImportantEvents
  HORIZONS = %w[7d 30d 6m 1y].freeze
  MINIMUMS = {"urgent" => %w[urgent], "high" => %w[urgent high]}.freeze

  attr_reader :horizon, :minimum

  # An unknown horizon or minimum falls back to the default (the first of
  # HORIZONS and of MINIMUMS), so an old address does not break the page.
  def initialize(user, today:, horizon: nil, minimum: nil)
    @user = user
    @today = today
    @horizon = horizon.presence_in(HORIZONS) || HORIZONS.first
    @minimum = minimum.presence_in(MINIMUMS.keys) || MINIMUMS.keys.first
  end

  # From today to the last day of the horizon.
  def range = @today..last_day

  # Returns the events in the range, earliest first. The unsaved occurrences of
  # series are included.
  def entries
    @entries ||= begin
      nearest = (events + unsaved_occurrences)
        .group_by { |event| event.series_id ? [:series, event.series_id] : [:event, event.id] }
        .values.map { |group| Planner::Occurrences.chronological(group).first }
      Planner::Occurrences.chronological(nearest)
    end
  end

  def count = entries.size

  private

  def last_day
    case horizon
    when "7d" then @today + 6
    when "30d" then @today + 29
    when "6m" then @today.advance(months: 6) - 1
    else @today.advance(years: 1) - 1
    end
  end

  def levels = MINIMUMS.fetch(minimum)

  # Returns the saved events in the range that have the minimum priority, only
  # the first of each series by day. An event that is not in a series counts as
  # a series of its own.
  def events
    wanted = Planner::Event.owned_by(@user).kept
      .where(state: "active", done_at: nil, priority: levels, day: range)
    ranked = wanted.select(<<~SQL.squish)
      planner_items.id AS id,
      ROW_NUMBER() OVER (
        PARTITION BY COALESCE(planner_items.series_id, -planner_items.id)
        ORDER BY planner_items.day, planner_items.starts_at
      ) AS n
    SQL
    ids = Planner::Event.connection.select_values("SELECT id FROM (#{ranked.to_sql}) WHERE n = 1")
    Planner::Event.where(id: ids).to_a
  end

  # Returns the unsaved occurrences in the range of the series whose own
  # priority meets the minimum.
  def unsaved_occurrences
    series = Planner::Series.owned_by(@user).kept.where(priority: levels).overlapping(range).to_a
    Planner::Occurrences.unsaved_occurrences(series, range)
  end
end
```

A few things about it.

The horizon includes its last day: "7 days" is today and the six days after it, and "6 months" ends the day before today's date six months from now.

`events` ranks the events with a window function: `ROW_NUMBER() OVER (PARTITION BY ...)` numbers the events of each series by day, and the query keeps number one. An event that is in no series is a group of its own, which is what `COALESCE(series_id, -id)` says: a series is its id, and a loose event is its own negative id, which no series has. The database does it in one query, however many events there are. SQLite has had window functions since 3.25.

A series whose events are saved is found twice, by its events and by its rule. `entries` takes the nearest of each, so a series that has the saved event of Monday and the unsaved ones of the other days shows Monday, and the next day when Monday is done.

The priority of the series is also the priority of its unsaved occurrences (they are built from its template), and an event of the series that has another priority is found as an event: an urgent occurrence of a normal series shows, alone, and a normal one of an urgent series does not.

The number for the badges, in `Planner::Counts`, next to the others:

```ruby
# app/models/planner/counts.rb (after the initializer)
def important = (@important ||= Planner::ImportantEvents.new(@user, today: @today).count)
```

It is always the count of the default list, with the defaults for the horizon and the minimum: a badge says one number, whatever the filters of the page you are on.

The controller:

```ruby
# app/controllers/planner/important_events_controller.rb
# Lists the urgent events (or the urgent and high ones) from today to a horizon.
# It is a tab of the agenda, after the views of the period.
class Planner::ImportantEventsController < ApplicationController
  def index
    @important_events = Planner::ImportantEvents.new(
      Current.user, today: Date.current, horizon: params[:horizon], minimum: params[:minimum]
    )
    @events_by_day = @important_events.entries.group_by(&:day)
    @link_index = Core::LinkIndex.new(@important_events.entries.filter_map(&:id))
  end
end
```

`filter_map(&:id)` leaves out the unsaved occurrences, which have no id (and no links).

The route, like the ones of the other two lists:

```ruby
# config/routes.rb (in namespace :planner, after resource :schedule)
resources :important_events, only: :index
```

The pages to go back to: in `app/models/planner/back_location.rb`, the pattern is now:

```ruby
# app/models/planner/back_location.rb
ALLOWED = %r{\A/planner/(?<page>calendar|agenda|schedule|todos|forgotten_tasks|missed_events|important_events)(?:\?[A-Za-z0-9_=&%.:-]*)?\z}
```

The agenda has a strip of tabs, the views, built by `period_nav`. Important is one more tab in it. In `app/helpers/planner/calendar_helper.rb`, `period_nav` takes the extra tabs:

```ruby
# app/helpers/planner/calendar_helper.rb
# The navigation both pages share: path is the page's own path helper, so the
# same period nav serves the calendar and the agenda; the labels follow the
# view (month, week or day).
#
# hours: true adds the switch between the hours of the day, for the pages
# that draw a time grid.
#
# extra_views: tabs added after the views of the period, each [label, href,
# current?]. A page that is another way to read the same data, such as
# Important, uses it to appear among the tabs.
def period_nav(period, label:, path:, hours: false, extra_views: [])
  view = period.view
  views = period.views.map do |candidate|
    [t("planner.periods.views.#{candidate}"), path.call(**period.with_view(candidate).to_params), view == candidate]
  end
  nav = Core::UI::PeriodNavComponent.new(
    label:,
    today_href: path.call(**period.to_params.except(:date)),
    previous_link: [t("planner.periods.previous.#{view}"), path.call(**period.previous.to_params)],
    next_link: [t("planner.periods.next.#{view}"), path.call(**period.next.to_params)],
    views: views + extra_views
  )
  switch = hours_switch(period, path:) if hours
  nav.with_aside { switch } if switch
  nav
end
```

Only the first lines and `views:` changed. The helper for the tab and for the choices of the page:

```ruby
# app/helpers/planner/important_events_helper.rb
# The Important tab of the agenda, and the horizon and minimum priority choices
# of the Important page.
module Planner::ImportantEventsHelper
  # Returns [label, href, current?] for the strip of tabs. The label has a badge
  # with the number of important events for the default horizon and minimum.
  def important_events_tab(current: false)
    count = Planner::Counts.for(Current.user).important
    label = safe_join([
      t("planner.important_events.tab"),
      render(Core::UI::BadgeComponent.new(count:, label: t("planner.nav.important_events_badge", count:)))
    ])
    [label, planner_important_events_path, current]
  end

  # Returns the views of the agenda as links to the agenda page, followed by the
  # Important tab marked as current.
  def agenda_views_with_important_events
    views = Planner::Calendar::Period::VIEWS.map do |view|
      [t("planner.periods.views.#{view}"), planner_agenda_path(view:), false]
    end
    views + [important_events_tab(current: true)]
  end

  def important_events_horizon_items(important_events)
    Planner::ImportantEvents::HORIZONS.map do |horizon|
      [
        t("planner.important_events.horizons.#{horizon}"),
        planner_important_events_path(horizon:, minimum: important_events.minimum),
        important_events.horizon == horizon
      ]
    end
  end

  def important_events_minimum_items(important_events)
    Planner::ImportantEvents::MINIMUMS.keys.map do |minimum|
      [
        t("planner.important_events.minimums.#{minimum}"),
        planner_important_events_path(horizon: important_events.horizon, minimum:),
        important_events.minimum == minimum
      ]
    end
  end
end
```

The agenda gets the tab. In `app/views/planner/agendas/show.html.erb`, the `period_nav` line:

```erb
<%# app/views/planner/agendas/show.html.erb %>
<%= render period_nav(@period, label: t(".nav"), path: ->(**params) { planner_agenda_path(**params) }, extra_views: [important_events_tab]) %>
```

The page. The agenda list again, between the tabs and the choices:

```erb
<%# app/views/planner/important_events/index.html.erb %>
<% content_for :title, t(".title") %>
<%# Marking an item done saves it and redirects here; morphing keeps the focus on the checkbox %>
<% turbo_refreshes_with method: :morph, scroll: :preserve %>
<div class="w-full" data-controller="focus-fallback">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
  <nav class="mb-4" aria-label="<%= t(".views") %>">
    <%= render Core::UI::TabsComponent.new(items: agenda_views_with_important_events) %>
  </nav>
  <%= render(Core::UI::PageToolbarComponent.new) do |toolbar| %>
    <% toolbar.with_leading do %>
      <nav aria-label="<%= t(".horizon") %>">
        <%= render Core::UI::TabsComponent.new(items: important_events_horizon_items(@important_events)) %>
      </nav>
    <% end %>
    <% toolbar.with_trailing do %>
      <nav aria-label="<%= t(".minimum") %>">
        <%= render Core::UI::TabsComponent.new(items: important_events_minimum_items(@important_events)) %>
      </nav>
    <% end %>
  <% end %>
  <%= render Core::UI::AgendaListComponent.new(
        days: @events_by_day.keys.map { |date| {date:, entries: entries_by_day(@events_by_day).fetch(date, [])} },
        today: Date.current, empty_text: t(".empty.#{@important_events.horizon}")
      ) %>
  <%= item_dialog %>
</div>
```

On a phone the strip of views of the agenda is hidden, as it is on the agenda (`PeriodNavComponent` shows it from 640 pixels), so the sidebar is how Important is reached there.

The sidebar entry goes first among the lists of the events, in `app/models/planner/manifest.rb`, between the agenda and the missed events:

```ruby
# app/models/planner/manifest.rb (in navigation, between the agenda and the missed events)
Core::NavItem.new(label_key: "planner.nav.important_events",
  route: :planner_important_events_path, icon: :warning,
  group_key: "planner.nav.groups.planner",
  badge: ->(user) { Planner::Counts.for(user).important },
  badge_label_key: "planner.nav.important_events_badge"),
```

The texts. In `config/locales/planner/en.yml`:

```yaml
# config/locales/planner/en.yml (merge)
planner:
  important_events:
    horizons:
      1y: 1 year
      30d: 30 days
      6m: 6 months
      7d: 7 days
    index:
      empty:
        1y: Nothing important in the next year.
        30d: Nothing important in the next 30 days.
        6m: Nothing important in the next 6 months.
        7d: Nothing important in the next 7 days.
      horizon: Horizon
      minimum: Priority
      title: Important
      views: Agenda views
    minimums:
      high: Urgent and high
      urgent: Urgent
    tab: Important
  items:
    back:
      important_events: Back to important
  nav:
    important_events: Important
    important_events_badge:
      one: "%{count} important event"
      other: "%{count} important events"
```

Copy the Italian twins. The keys of the horizons and the empty texts are built inside `t()` from the word in the address, one interpolated part that `i18n-tasks` follows.

The lists of the sidebar and of the routes have one more entry. In `test/integration/sidebar_navigation_test.rb`, "Important" goes between "Agenda" and "Missed events" in both lists, and in `test/models/core/modules_test.rb`, `planner_important_events_path` goes between `planner_agenda_path` and `planner_missed_events_path` in both lists of routes.

Run the tests again: they pass. Optionally, run `bin/ci`.

Commit: `List the important events`.

## 6. "Show in ..." opens at the record

"Show in Calendar", "Show in Schedule" and "Show in Todos" (chapter 11) take a user from a record to the page that holds it.

The address has the day and the view, nothing else: the page opens at the top. An event at 6 pm is below the fold, and so is a todo at the bottom of a long list. The user lands on the right page and has to look for the record.

This step makes the address say which record it is about, and the page show it. The address gets one more parameter, `at`, with the id of the record, or a name of its own for an occurrence of a series that was never saved. The entry it names scrolls to the middle of the screen when the page opens, and its background changes for two seconds.

Everything the step needs exists: an entry is a component that can take a few more options, the Stimulus controller `highlight` of chapter 8 changes the background of an element for a moment (swapping two classes, so a reduced-motion setting needs no special case), and `scroll-into-view` of chapter 11 brings an element into view. This step joins them.

The page does not scroll when the time slots shown in the grid do not contain the event. This happens when the grid does not show the full 24 hours of a day and the event happens in the part that is not shown.
As implemented in chapter 10 the grid will only have indications like "1 entry after 22:00" in this case with a link to make those entries visible.

Start with the tests.

Copy [`test/controllers/planner/reveal_test.rb`](../files/13-extra-views/test/controllers/planner/reveal_test.rb): the calendar, the schedule and the list of todos mark the record that the address names, an occurrence of a series that was never saved (named by its series and date), and nothing when the address names no record of the page, none, or an empty name.

Copy [`test/system/planner/show_in_test.rb`](../files/13-extra-views/test/system/planner/show_in_test.rb).

The browser window is made 700 pixels tall, so that an event at 18:00, an occurrence at 18:00 that was never saved, a task at 18:00 and the last of thirty todos are below the fold; the test goes from the page of the record, presses "Show in", and checks that the entry is on the screen. Without this step, none of them is.

Three tests that you have name the address of "Show in", and now it has `at`:

- In `test/models/core/modules_test.rb`, "tells where each kind lives" expects `/planner/calendar?at=<id>&date=2026-10-07&view=day`, the same for the task in the schedule, and `/planner/todos?at=<id>`, with the ids of the fixtures. A new example there checks the address of an occurrence that was never saved.
- In `test/components/core/ui/links_section_component_test.rb`, the example "has a link to the page that holds each other end" expects the same addresses for the task and the todo.
- In `test/components/core/ui/selection_bar_component_test.rb`, the example "leads to the page and view that hold each record" expects the address of the event with its `at`.

Copy the three files over yours, or make the three edits.

In `test/models/planner/event_test.rb`, put back the block `describe "#reveal_key"` left out in step 4.

In `test/components/core/ui/entry_component_test.rb`, one more example, at the end:

```ruby
# test/components/core/ui/entry_component_test.rb
it "marks the entry it was asked to reveal, and only that one" do
  render_inline(entry(reveal: true))
  assert_selector "div[data-controller='scroll-into-view highlight'][data-scroll-into-view-block-value=center]"
  assert_selector "div[data-highlight-on-class='bg-primary/20'][data-highlight-off-class=bg-base-100]"
  render_inline(entry)
  assert_no_selector "[data-controller]"
end
```

Run the tests of the step:

```bash
bin/rails test test/controllers/planner/reveal_test.rb test/models/core/modules_test.rb test/components
```

They fail: the addresses have no `at`, and an entry takes no `reveal`.

An occurrence of a series that was never saved has no id: the calendar draws it from the rule, and nothing in the database names it. Its page is addressed by its series and the date the rule gave it, so `at` uses the same pair for it. The user cannot tell a saved occurrence from one that was never saved, so "Show in" must work for both. In `app/models/planner/item.rb`, after `occurrence?`:

```ruby
# app/models/planner/item.rb (after occurrence?)
# Names an occurrence by its series and the date the rule gave it. It is the
# same before and after the occurrence is saved.
def occurrence_key = ("series-#{series_id}-#{occurrence_on.iso8601}" if occurrence?)

# The value of `at` in an address that asks a page to show this item: the id of
# a saved item, or the occurrence key of an unsaved occurrence, which has no
# id.
def reveal_key = (new_record? && occurrence?) ? occurrence_key : id.to_s
```

The address first. In `app/models/planner/manifest.rb`, in `linkable_kinds`, the three addresses say which record to show:

```ruby
# app/models/planner/manifest.rb (in linkable_kinds)
# Default URIs for Items.
#
# Each address carries `at=<id>`, so the target page shows that record.
#
# A todo has no view or date, it simply defaults to the todos page.
homes = {
  "event" => ->(item) { routes.planner_calendar_path(view: "day", date: item.day.iso8601, at: item.reveal_key) },
  "task" => ->(item) { routes.planner_schedule_path(view: "day", date: item.day.iso8601, at: item.reveal_key) },
  "todo" => ->(item) { routes.planner_todos_path(at: item.reveal_key) }
}
```

Nothing else in the pages has to read `at`: a page that is asked for a period (a date and a view) builds the links to its neighbors from the period, and those links have no `at`. Going to the next day leaves it behind, as it should.

The entry knows whether it is the one.

In `app/components/core/ui/entry_component.rb`, the header says what the new option is for:

```ruby
# app/components/core/ui/entry_component.rb (in the comment of the class, after commands)
# reveal: true when the address of the page asks for this entry (`at=<id>`).
# When the page opens, the entry scrolls to the center of the screen and its
# background is highlighted for two seconds.
```

The two controllers, and the classes that one of them swaps, as data attributes of the entry:

```ruby
# app/components/core/ui/entry_component.rb (after STRIP_ICON)
# Controllers and classes that mark the entry named by the address:
# `scroll-into-view` scrolls it to the center of the screen and `highlight`
# swaps the background classes. The classes are written in full in this file so
# that Tailwind includes them in the stylesheet.
#
# `highlight` comes last on purpose. It removes itself from the list when it
# finishes, and Stimulus reconnects a controller whose position in the list
# changes, which would scroll the page a second time.
REVEAL = {
  controller: "scroll-into-view highlight",
  highlight_on_class: "bg-primary/20",
  highlight_off_class: "bg-base-100",
  scroll_into_view_block_value: "center"
}.freeze
```

Tailwind builds only the classes that it finds written in a file under `app/`, and the swap is made by JavaScript, so the two class names are written here in full.

```ruby
# app/components/core/ui/entry_component.rb (the new option, its variable and the root element)
def initialize(title:, href:, starts_at: nil, ends_at: nil, time_zone: nil, done: false, muted: false, compact: false, link_data: {}, statuses: [], show_time: true, reveal: false)
  # ...
  @reveal = reveal
end

def call
  tag.div(class: "@container relative h-full min-w-0", title: tooltip, data: (REVEAL if @reveal)) do
    safe_join([lead, tag.div(title_link), time].compact)
  end
end
```

`data: nil` adds nothing, so the other entries are the same as before.

`scroll-into-view` brings its element to the start of the screen. For an entry that is under the sticky header of the page, the middle is a better place, and the controller gets a value for it. Replace `app/javascript/controllers/scroll_into_view_controller.js`:

```javascript
// app/javascript/controllers/scroll_into_view_controller.js
import { Controller } from "@hotwired/stimulus"

// Scrolls its element into view when it connects, for content that appears
// below the visible part of the page: a dialog that just opened, or the record
// named by a link.
//
// `block` is where the element ends up in the scrolling area: "start" (the
// default) or "center".
export default class extends Controller {
  static values = { block: { type: String, default: "start" } }

  // Waits for the next frame: right after rendering a new page, Turbo focuses
  // its heading and scrolls to the top, which would undo a scroll made while the
  // controller connects.
  connect() {
    requestAnimationFrame(() => this.element.scrollIntoView({ block: this.blockValue }))
  }
}
```

The panel of the links of chapter 11 uses it without a value and stays as it was.

Which entry is the one: the helper that builds the entries of every page. In `app/helpers/planner/entries_helper.rb`, `entry_attributes` gets one more key and the helper a small method:

```ruby
# app/helpers/planner/entries_helper.rb (the end of the hash of entry_attributes)
      commands: (select_command(item) unless unsaved_occurrence?(item)),
      reveal: reveal?(item)
    }
  end

  # True when the address asks for this item: `at` holds its id or, for an
  # occurrence of a series, its occurrence key (see Planner::Item#reveal_key).
  def reveal?(item) = params[:at].present? && [item.id&.to_s, item.occurrence_key].include?(params[:at])
```

The calendar, the schedule and the list of todos all draw their entries from `entry_attributes`, so all three have it. The component takes the option, since the hash is passed to it as it is.

A preview, to see it in Lookbook. In `test/components/previews/core/ui/entry_component_preview.rb`, before `without_time`:

```ruby
# test/components/previews/core/ui/entry_component_preview.rb (before without_time)
# The entry named by `at` in the address: it scrolls to the center of the screen
# and its background is highlighted for two seconds
def revealed
  render(entry(title: "Evening class", reveal: true, starts_at: Time.utc(2026, 10, 7, 18), ends_at: Time.utc(2026, 10, 7, 19), time_zone: "UTC"))
end
```

Run the tests again: they pass. Optionally, run `bin/ci`.

Look at it. Make an event for today at 6 pm and shrink the window of the browser so that the event is below the fold. Open the event, press "Show in Calendar": the page opens with the event in the middle of the screen, and its background is tinted for a moment. Do the same with a task and "Show in Schedule", and with a todo at the end of a long list. With the preferences of your system on "reduce motion", nothing moves differently: the page jumps and the tint comes and goes at once, since there is no animation to reduce.

Look at the entry in Lookbook at its narrowest and shortest cards in the calendar too: the tint is a background, so it adds nothing to the space of the entry.

Commit: `Open "Show in" on the record`.

## 7. Demo items for the lists

The three lists are empty until something is late. This step gives the demo user a few items for them, as the seeds of the chapters before did for the pages, so there is something to look at and to tick.

What the demo user has already helps.

The tasks have "Renew the passport" (5 days ago) and "Return the library book" (12 days ago), and both are forgotten.

"Piano practice", the series of chapter 12, tracks done and began a week ago: the first request of the day makes its days before yesterday into events, and they are missed.

Two more events are needed. In `db/seeds.rb`, the list of the demo events gets two lines at its end, and the loop that makes them takes a priority:

```ruby
# db/seeds.rb (the list of events, and the line of the loop that assigns them)
# A few events around today for the list to show. Two are for the lists of late
# and important events: an invoice that was not sent, and an urgent deadline.
[
  # ... the events of the chapters before ...
  {title: "Rent paid last month", days: -20, tracks_done: true, done: true},
  {title: "Send the invoice", days: -4, tracks_done: true},
  {title: "Client deadline", days: 3, priority: :urgent}
].each do |attrs|
  Planner::Event.create!(user: demo_user, title: attrs[:title]) do |event|
    event.assign_attributes(day: Date.current + attrs[:days], tracks_done: attrs.fetch(:tracks_done, 0),
      state: attrs.fetch(:state, "active"), priority: attrs.fetch(:priority, :normal))
```

Only the last two lines of the list and the two lines of `assign_attributes` are new. "Send the invoice" tracks done and is four days ago, so it is missed. "Client deadline" is urgent and in three days, so it is on the important list, with "Planning", which is urgent too and is today.

The comment of the practice at the end of the file says what the catch-up does to it:

```ruby
# db/seeds.rb (the comment before the practice's occurrences)
# Piano practice has one occurrence done, one with notes of its own and one
# skipped. It has `tracks_done` enabled and started a week ago, so the first
# request of the day saves the other past occurrences as events, and the Missed
# events list shows them.
```

The test. In `test/seeds_test.rb`, the example "creates demo events for the demo user only, one set however often it runs" counts the events that are not part of a series: ten now. Change the number:

```ruby
# test/seeds_test.rb (in "creates demo events for the demo user only, one set however often it runs")
_(Planner::Event.owned_by(demo).kept.where(series_id: nil).count).must_equal 10
```

And one more example, before the one about the todo list:

```ruby
# test/seeds_test.rb (before "gives the demo user a todo list in order, ...")
it "gives the demo user something for the lists of what is late and of what is important, and a series to catch up" do
  load_seed_as_development
  demo = User.find_by!(email_address: "demo-user@example.com")
  _(Planner::Event.owned_by(demo).missed(Date.current).map(&:title)).must_include "Send the invoice"
  _(Planner::Task.owned_by(demo).forgotten(Date.current).count).must_be :>=, 2
  _(Planner::ImportantEvents.new(demo, today: Date.current).entries.map(&:title)).must_include "Client deadline"
  piano = Planner::Series.find_by!(user: demo, title: "Piano practice")
  _(piano.materialized_through).must_be_nil
end
```

The last line says that nothing caught the series up while seeding: the first request will.

Run `bin/rails test test/seeds_test.rb`. They pass. Then run the seeds twice and start the server:

```bash
bin/rails db:seed
bin/rails db:seed
bin/dev
```

Sign in as `demo-user@example.com` and look.

The sidebar has a number beside Important (the urgent events of the next seven days), Missed events and Forgotten tasks.

The first request already made the days of the piano practice into events: open Missed events and "Piano practice" is there once for each of the days before yesterday, with "Send the invoice".

On the page of the missed events, tick one: it leaves the list, the number in the sidebar goes down by one, and the focus goes to the heading. Open one in the dialog, give it another day, and it leaves too.

Open the Forgotten tasks from the Schedule, and the Important events from the Agenda: change the horizon to a year and the priority to "Urgent and high", and the address keeps both.

Optionally, run `bin/ci`.

Commit: `Add demo items for the lists of what is late and what is important`.

## 8. The Planner menu in sub-headings

The Planner group of the sidebar has seven entries now: the calendar and its lists, the schedule and its list, and the todos. They read as one line of words. This step divides them with three headings, Events, Tasks and Todos. The entry of the todos is called "Todo list", so that it does not repeat its heading.

The headings are text, not links or buttons: static, always open, in the order of the entries. A heading is drawn above each run of entries that share a subgroup, even a run of one: the Todos are a run of their own. An entry with no subgroup has no heading. Each run is a list of its own, and the heading names it (`aria-labelledby`), so a screen reader says the name of the list before its entries.

Start with the tests.

In `test/components/core/ui/sidebar_component_test.rb`, a block at the end:

```ruby
# test/components/core/ui/sidebar_component_test.rb (at the end of the describe)
describe "sub-headings" do
  def subgrouped
    item = Core::UI::SidebarComponent::Item
    [Core::UI::SidebarComponent::Group.new("Planner", [
      item.new("Calendar", "/planner/calendar", :calendar, nil, "Events"), item.new("Agenda", "/planner/agenda", :list, nil, "Events"),
      item.new("Schedule", "/planner/schedule", :checklist, nil, "Tasks"), item.new("Forgotten", "/planner/forgotten_tasks", :warning, nil, "Tasks"),
      item.new("Todo list", "/planner/todos", :queue_list, nil, "Todos")
    ])]
  end

  it "draws a static heading before each run of items, each run its own list labelled by it" do
    render_sidebar("/planner/agenda", groups: subgrouped)
    assert_selector "nav p.menu-title", count: 4, visible: :all
    assert_selector "nav p#subgroup-events", text: "Events", visible: :all
    assert_selector "nav ul[aria-labelledby=subgroup-events] a", count: 2, visible: :all
    assert_selector "nav ul[aria-labelledby=subgroup-tasks] a", text: "Forgotten", visible: :all
    assert_no_selector "nav p#subgroup-events a, nav p#subgroup-events button", visible: :all
  end

  it "draws a heading above a run of one item" do
    render_sidebar("/", groups: subgrouped)
    assert_selector "nav p#subgroup-todos", text: "Todos", visible: :all
    assert_selector "nav ul[aria-labelledby=subgroup-todos] a", count: 1, text: "Todo list", visible: :all
  end

  it "draws no heading for an item with no subgroup, and gives its list the group's label" do
    item = Core::UI::SidebarComponent::Item
    render_sidebar("/", groups: [Core::UI::SidebarComponent::Group.new("Planner", [item.new("Calendar", "/c", :calendar)])])
    assert_selector "nav p.menu-title", count: 1, visible: :all
    assert_selector "nav ul[aria-labelledby=group-planner] a", count: 1, text: "Calendar", visible: :all
  end

  it "still marks the current page inside a subgroup" do
    render_sidebar("/planner/schedule", groups: subgrouped)
    assert_selector "nav ul[aria-labelledby=subgroup-tasks] a[aria-current=page]", text: "Schedule", visible: :all
  end
end
```

In `test/integration/sidebar_navigation_test.rb`, the headings that the sidebar of an admin shows:

```ruby
# test/integration/sidebar_navigation_test.rb (in "puts an admin's Admin group after Home and before the bottom block")
assert_equal ["Planner", "Events", "Tasks", "Todos", "Admin"], css_select("nav#sidebar p.menu-title").map { |title| title.text.squish }
```

The entry of the todos is called "Todo list" now, under the heading "Todos". Four tests that you have name the old label:

- In `test/integration/sidebar_navigation_test.rb`, "Todos" is "Todo list" in both lists of links.
- In `test/controllers/planner/todos_controller_test.rb`, the example "is the last entry of the Planner group of the sidebar, after the list of forgotten tasks" looks for "Todo list" in the three places where it looked for "Todos".
- In `test/controllers/planner/schedules_controller_test.rb`, the example "is the first entry of the Tasks group, before the forgotten tasks and the Todos" expects `["Schedule", "Forgotten tasks", "Todo list"]` and slices up to "Todo list".
- In the same `todos_controller_test.rb`, the Italian example becomes:

```ruby
# test/controllers/planner/todos_controller_test.rb (in the Italian block)
it "calls the list Da fare and its sidebar entry Lista under the heading Da fare, and says empty without a plural" do
  get planner_todos_path
  assert_select "h1", "Da fare"
  assert_select "nav#sidebar p.menu-title", text: "Da fare"
  assert_select "nav#sidebar a", text: "Lista"
  Planner::Todo.owned_by(admin).delete_all
  get planner_todos_path
  assert_select "main", text: /La lista è vuota\. Aggiungi il primo\./
end
```

Copy the four files over yours if you prefer. Run them:

```bash
bin/rails test test/components/core/ui/sidebar_component_test.rb test/integration/sidebar_navigation_test.rb test/controllers/planner/todos_controller_test.rb test/controllers/planner/schedules_controller_test.rb
```

They fail: an item has no subgroup.

A navigation item says its subgroup by a key of the texts, as it says its group.

In `app/models/core/nav_item.rb`:

```ruby
# app/models/core/nav_item.rb
Core::NavItem = Data.define(
  :label_key, :route, :icon, :group_key, :admin, :placement, :badge,
  :badge_label_key, :subgroup_key
) do
  # placement: :main (the top of the sidebar) or :footer (beside the account box
  # at the bottom).
  #
  # badge: a callable that takes the user and returns a number. The entry
  # shows a counter with that number beside its label when the number is
  # above zero.
  #
  # badge_label_key: words it for readers, with `count`.
  #
  # subgroup_key: key of a heading drawn above a run of consecutive items of the
  # group that have the same key. The heading is plain text. An item without a
  # subgroup_key has no heading.
  def initialize(
    label_key:, route:, icon:, group_key: nil, admin: false, placement: :main,
    badge: nil, badge_label_key: nil, subgroup_key: nil
  ) = super
end
```

The helper passes the translated heading to the sidebar.

In `app/helpers/core/navigation_helper.rb`, `sidebar_item`:

```ruby
# app/helpers/core/navigation_helper.rb (in sidebar_item)
Core::UI::SidebarComponent::Item.new(
  t(item.label_key), public_send(item.route), item.icon, nav_badge(item),
  (t(item.subgroup_key) if item.subgroup_key)
)
```

The component. Its items have a subgroup, and a method divides the items of a group into runs:

```ruby
# app/components/core/ui/sidebar_component.rb (the first lines)
class Core::UI::SidebarComponent < ApplicationComponent
  Group = Data.define(:label, :items)
  Badge = Data.define(:count, :label)
  Item = Data.define(:label, :path, :icon, :badge, :subgroup) do
    def initialize(label:, path:, icon:, badge: nil, subgroup: nil) = super
  end
  Run = Data.define(:heading, :items)
```

```ruby
# app/components/core/ui/sidebar_component.rb (after group_id)
def subgroup_id(run) = "subgroup-#{run.heading.parameterize}"

# Splits the items of a group into runs of consecutive items with the same
# `subgroup`. The subgroup is the heading of its run, even for a run of one
# item. Items without a subgroup have no heading.
def runs(group)
  group.items.chunk_while { |a, b| a.subgroup == b.subgroup }.map do |items|
    Run.new(items.first.subgroup, items)
  end
end
```

`chunk_while` cuts the items where the subgroup changes. Two runs of one subgroup that are apart would get the same heading id, so the manifest keeps the entries of a subgroup together.

The template draws a list for each run, with its heading when it has one. In `app/components/core/ui/sidebar_component.html.erb`, replace the `ul` of a group:

```erb
<%# app/components/core/ui/sidebar_component.html.erb (inside the loop of the groups, after the title of the group) %>
<% runs(group).each do |run| %>
  <% if run.heading %><p id="<%= subgroup_id(run) %>" class="menu-title px-3 pt-3 pb-0 text-xs text-base-content/70"><%= run.heading %></p><% end %>
  <ul class="menu w-full p-0" <%= tag.attributes(aria: {labelledby: (run.heading ? subgroup_id(run) : (group_id(group) if group.label))}) %>>
    <% run.items.each do |item| %>
      <li>
        <%= link_to item.path, class: ["min-h-6", ("font-bold menu-active" if current?(item))], aria: {current: ("page" if current?(item))} do %>
          <%= render Core::UI::IconComponent.new(name: item.icon) %><%= item.label %><%= render Core::UI::BadgeComponent.new(count: item.badge.count, label: item.badge.label) if item.badge %>
        <% end %>
      </li>
    <% end %>
  </ul>
<% end %>
```

The heading is smaller than the title of the group (`text-xs`), so it reads as part of it.

The manifest. In `app/models/planner/manifest.rb`, each entry gets its subgroup: `subgroup_key: "planner.nav.subgroups.events"` on the calendar, the agenda, Important and the missed events, `subgroup_key: "planner.nav.subgroups.tasks"` on the schedule and the forgotten tasks, and `subgroup_key: "planner.nav.subgroups.todos"` on the todos. [The file of this chapter](../files/13-extra-views/app/models/planner/manifest.rb) has them in place.

The texts. In `config/locales/planner/en.yml`:

```yaml
# config/locales/planner/en.yml (merge)
planner:
  nav:
    subgroups:
      events: Events
      tasks: Tasks
      todos: Todos
    todos: Todo list
```

Copy the Italian twins. The entry of the todos is "Lista" in Italian, under the heading "Da fare".

`subgroup_key:` is a new name for the scanner of chapter 4. In `config/i18n-tasks.yml`:

```yaml
# config/i18n-tasks.yml (in the scanner at the end)
patterns: [['\b(?:label|group|subgroup|badge_label)_key:\s*%{key}', "%{key}"]] %>
```

A preview to look at the sidebar with the headings, in Lookbook. In `test/components/previews/core/ui/sidebar_component_preview.rb`, a new example and a private method with the groups:

```ruby
# test/components/previews/core/ui/sidebar_component_preview.rb (before private)
# The Planner group divided by sub-headings (Events, Tasks, Todos).
def open_panel_with_sub_headings
  render(Core::UI::SidebarComponent.new(groups: subgrouped_groups, footer_items:, current_path: "/planner/schedule", open: true)) { "member@example.com" }
end
```

```ruby
# test/components/previews/core/ui/sidebar_component_preview.rb (after private)
def subgrouped_groups
  item = Core::UI::SidebarComponent::Item
  badge = Core::UI::SidebarComponent::Badge
  [
    Core::UI::SidebarComponent::Group.new(nil, [item.new("Home", "/", :home)]),
    Core::UI::SidebarComponent::Group.new("Planner", [
      item.new("Calendar", "/planner/calendar", :calendar, nil, "Events"), item.new("Agenda", "/planner/agenda", :list, nil, "Events"),
      item.new("Important", "/planner/important_events", :warning, badge.new(3, "3 important events"), "Events"),
      item.new("Missed events", "/planner/missed_events", :warning, badge.new(12, "12 missed events"), "Events"),
      item.new("Schedule", "/planner/schedule", :checklist, nil, "Tasks"), item.new("Forgotten tasks", "/planner/forgotten_tasks", :warning, badge.new(2, "2 forgotten tasks"), "Tasks"),
      item.new("Todo list", "/planner/todos", :queue_list, nil, "Todos")
    ])
  ]
end
```

Run the tests again: they pass. Optionally, run `bin/ci`.

Open Lookbook and look at the sidebar with headings, in both themes, and at the panel that opens from the menu button at 320 pixels. The headings are readable and the current page is marked. The numbers beside the entries are not cut off.

Commit: `Divide the menu in sub-headings`.

## 9. Final checks

Run `bin/ci`, then check what the tests cannot.

Run `bin/rails db:seed`. Run it again whenever the data becomes messy.

The checks go in order, and the first one starts before you sign in.

### The past of a series becomes events

Right after seeding, before opening any page, run this in `bin/rails console`:

```ruby
piano = Planner::Series.find_by!(title: "Piano practice")
piano.materialized_through
Planner::Event.where(series_id: piano.id).count
```

You should see `nil` and 2: seeding does not run the catch-up, and the two events are the ones the seeds made.

Keep the console open, sign in as `demo-user@example.com` and open any page. Then run these two lines again:

```ruby
piano.reload.materialized_through
Planner::Event.where(series_id: piano.id).count
```

Expect yesterday's date and 8. The first request of a signed-in user ran the catch-up and saved the six other past days.

"Team standup" does not track done, so its past is not saved. Check it:

```ruby
standup = Planner::Series.find_by!(title: "Team standup")
Planner::Event.where(series_id: standup.id).count
```

Expect 0. Open the calendar on a past day: it still shows the standup on the days that are gone.

### A series that starts in the past

Make a daily event that tracks done and begins 10 days ago. Open any page, then the Missed events. You should find 10 events of it, one for each day. Ticking them off is the way to import a paper history.

Now make the same event with a start two years back. The Day field should refuse it.

### Editing a series does not change its past

Count the events of "Piano practice" in the console:

```ruby
Planner::Event.where(title: "Piano practice").count
```

Edit "Piano practice" from a day last week with "this and following", and change the time. Look at the calendar: the days before the one you edited should keep the old time, and the days from it on should have the new time.

Reload the page a few times and run the count again. It should be the same number as before: the catch-up does not make a day twice.

### A series in the trash

Delete "Piano practice" with "All events", restore it from the trash, and open the Missed events. The list should be the same as before.

A series that stays in the trash for weeks resumes from yesterday when it is restored, so those weeks are not missed. The test of step 1 checks that by moving the clock. By hand you can't wait weeks, so this check only shows that deleting and restoring changes nothing in the list.

### Missed events

Tick one event in the list, abandon another in its dialog, and give a third a new day. Each one should leave the list, the number in the sidebar should go down by one, and the focus should go to the heading of the page.

To see a long title, make an event with 255 characters in the console:

```ruby
Planner::Event.create!(user: User.find_by!(email_address: "demo-user@example.com"), title: "a" * 255, day: Date.yesterday, tracks_done: true)
```

Open the page at 320 pixels wide. The page should not scroll sideways.

### Forgotten tasks and Important events

Do the same with Forgotten tasks: tick one task, abandon another in its dialog, give a third a new day, and look at the page at 320 pixels wide. The results should be the same as for the Missed events.

Open Important from the Agenda, choose the horizon "1 year" and the priority "Urgent and high", and reload. The address should keep both choices, and a series that is urgent should appear once.

### "Show in" opens at the record

Make the browser window short enough to hide the evening, open an event at 6 pm, and press "Show in Calendar". Repeat with a task and "Show in Schedule", with a todo at the bottom of a long list and "Show in Todos", and with an occurrence of "Team standup" or any other series that was never saved: open it from the calendar and press "Show in Calendar" on its page. The button works the same for all of them. Each page should open with the record in the middle of the screen, and its background should change for a moment.

### The menu

Open the panel at 320 pixels wide, in both themes, and magnify the screen to 200%. You should see the headings Events, Tasks and Todos, the entry under Todos called "Todo list", and nothing cut off.

### Lookbook

Open Lookbook and look at the sidebar with headings (`open_panel_with_sub_headings`) and at the entry (`revealed`). Both should render as their comments describe.

### Content Security Policy

Open the console of the browser on the three lists and on the Important page. It should show no Content Security Policy errors.

What these checks and the tests cannot say is how a screen reader announces the badges, the headings of the menu, and a list that loses an entry when it is ticked. Try it with one if you can. Touch devices and browsers other than the one the system tests use are also still to be tried.

## Checkpoint

Where you are: [`files/13-extra-views/`](../files/13-extra-views/) holds the files of this chapter.

`bin/ci` passes.

The past of a series that tracks done is made of events, caught up on the first request of the day, and a series is never rewritten behind its watermark.

There are three lists of what is late or matters, Forgotten tasks, Missed events and Important, each with its number in the sidebar and a button or a tab on the page beside it. "Show in" opens the page at the record.

The menu is in sub-headings.

Next: [Chapter 14](14-home-dashboard.md) makes the home page a dashboard.
