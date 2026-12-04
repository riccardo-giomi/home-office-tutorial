# 12 - Recurrence

Recurring events are things like: a rent that is due on the 5th of every month, a gym session every Monday and Wednesday, a birthday every year. Until now every single event would have to be created and managed independently.

This chapter lets a single event repeat. A user writes a rule once, daily, weekly, monthly or yearly, with an interval and an end, and the calendar and the agenda show the occurrences.

Any of them can be opened, ticked, linked, edited or deleted. An edit or a delete says which occurrences it is about: this one, this and the following ones, this and the earlier ones (delete only), or all. A series goes to the trash as one row.

The rule is the only new idea. Everything an occurrence shows or does is what an event already shows or does.

## What you will have at the end

- The `rrule` gem behind `Planner::Recurrence::Expander`, a small adapter with its own contract tests, and `Planner::Recurrence::Rule`, the rules the app offers, which it reads, writes and says in words.
- `planner_series` and `planner_series_exclusions`, two columns on `planner_items` and `Planner::Series`: the template of the occurrences, the rule and the span in which it shows.
- Ghosts: occurrences that nobody has touched, unsaved `Planner::Event`s built from the series each time a page asks. `Planner::Series::Occurrences` and `Planner::Occurrences` build them, and `materialize` saves one, once.
- An address for an occurrence by its series and its date, and `OccurrencesController`, which serves the pages of an event for an event that may not exist yet.
- Ticking, abandoning and linking an occurrence: the change saves the ghost, once, however many requests arrive together.
- The calendar and the agenda showing the occurrences, with a chip in the status strip of every entry that repeats.
- `Planner::Recurrence::Form`, the repeat fields of the new event form (`Core::UI::ChoiceComponent`, a Stimulus controller that shows what the frequency uses and reads the rule back in words), and a series made from the form.
- `Planner::Recurrence::Edit`: the edit form of an occurrence asks which events the change is about, and splits or changes the series.
- `Planner::Recurrence::Delete`: the same for the delete confirmation, with a fourth choice.
- Series in the trash: one row for what went in together, restore, empty and purge.
- Demo series in the development seeds, with one of each kind of rule and a few of the states worth trying, to have fixed entries to look at while you try the edits and the deletes.
- Tests for all of it, including accessibility checks in both themes and checks at 320 pixels.

## The files for this chapter

Every file this chapter adds or changes is in [`files/12-recurrence/`](../files/12-recurrence/), at the same path it has in the application: 82 files.

The text shows the parts that teach something and links the locale files and most tests. When in doubt, compare your file with the copy there.

The migration file name in the directory carries the timestamp of the original application. Yours will have the timestamp of the day you generate it.

Many files grow over two or more steps: the locale files, `Planner::Series`, the events controller, the form partial of events and the tests that cover them. The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter. Where a test file in `files/` has examples for a later step, the text says which ones to leave out for now and in which step they come back.

The Italian texts: the first time a step adds texts, copy their Italian twins from [`core/it.yml`](../files/12-recurrence/config/locales/core/it.yml) (or [`planner/it.yml`](../files/12-recurrence/config/locales/planner/it.yml), where the step says so) into your own file, and run `bundle exec i18n-tasks normalize`.

The twins have the same names as the English keys.

## Decisions of this chapter

- Only events repeat. A task has a day to do it on, and a todo has none. An event that exists and is not part of a series cannot become one: the repeat fields are on the form of a new event and on the forms of the occurrences of a series.
- Nothing runs in the background and there is no window of dates. The occurrences of a series are computed from its rule each time a page asks for a range of days. They are ghosts: unsaved events, built from the series. A ghost becomes a row only when someone touches it: tick, abandon, edit, link or delete. Reading a page never writes.
- A ghost is a `Planner::Event`, so the page of an event, its form, its dialog, its entry in the calendar and their tests are reused as they are. The address of a ghost is its series and the date the rule gave it, because it has no id.
- A row made from a ghost keeps the date the rule gave it, `occurrence_on`, even when the event is moved to another day, so the old date does not become a ghost again. A date that was deleted is kept in `planner_series_exclusions` for the same reason, and it outlives the row.
- The rule is stored as RFC 5545 text, `FREQ=WEEKLY;BYDAY=MO,WE`, but only the rules that the form offers can be read back. Anything else, including the same rule written in another order, does not parse and the series is invalid. The expansion library is behind an adapter with a contract, so another library has to pass the same tests.
- A series has the day it starts, `starts_on`, and may have the day its occurrences end, `ends_on`, and the first day that shows, `from_on`. "This and following" does not change what happened: it ends the series the day before the occurrence and starts another one, of the same chain. All the parts of a chain share the `chain_id` of the first, and "all events" means the whole chain.
- Editing "this and following" with a new day moves the rule for good: the rent that was due on the 5th is due on the 8th from now on. Editing "all" never moves a day, and a change of the rule collapses the chain into one series again. An occurrence that the changed rule no longer gives becomes an event of its own. No event is deleted by an edit.
- The scope decides what the form of an occurrence can change. The rule belongs to several events, so its fields are off for "this event". The day belongs to the event, so it is off for "all events", and the start of the whole series is moved from its first event, with "this and following". The weekdays of a series are the ones of its rule: they follow the day only on the form of a new event.
- A series that tracks done is ticked off one event at a time, so the form refuses one that starts more than a year back.
- Deleting is also by scope, and nothing is destroyed. The date of a deleted occurrence is skipped for good, and its event, if it has one, goes to the trash. "Following" and "past" cut the series. A series left with nothing is trashed.
- Everything that one action trashes shares one moment, `deleted_at`. That is how the trash groups a series with its parts and its events in one row, and how a restore brings back what went in together and leaves alone what was trashed before.
- A ghost cannot be linked, because a link joins two records and a ghost is not one. Its page has a button that saves it and shows the Links section. It has no pin and no number of links either.
- Dates and times are the series' own. The series keeps the time zone of the event it was made from, and an occurrence is at the same wall-clock time every day, also across a change of the clock. A time that does not exist on a day moves forward, and a time that happens twice is the first.
- That an event repeats is one more chip of the status strip of chapter 11: the icon of a loop and, when the entry has room, the word "Repeats". The strip decides by its own width what to show, so the repeat adds nothing to the entry: no new line, no new rule.

---

## 1. Rules and the dates they give

A repeating event starts with a rule. This step has two pieces and no database: `Planner::Recurrence::Rule`, the rules the app offers, and `Planner::Recurrence::Expander`, which turns a rule into dates.

The expansion is the hard part of recurrence, with its time zones and its months with no 31st, and a good library does it. The tutorial uses [`rrule`](https://github.com/square/ruby-rrule), an implementation of the RFC 5545 rules. Add it, at the version the tests of this chapter were checked with:

```bash
bundle add rrule --version "= 0.8.0"
```

Write above the new line in the `Gemfile` why its version is held:

```ruby
# Gemfile
# Keep pinned and update deliberately: the Expander's contract tests
# (time zones, clock changes, short months) were checked with this version.
gem "rrule", "= 0.8.0"
```

The library is used in one place only, the `Expander`, which is a module with one method. Nothing else touches the library: the rest of the app asks the `Expander`. The contract of the `Expander` is a set of tests that any implementation has to pass, so a different library can replace this one by passing them.

Start with the tests.

Copy [`test/support/expander_contract.rb`](../files/12-recurrence/test/support/expander_contract.rb). It is a module of examples, included by a test that says which expander it tests.

The examples are the rules that the app offers, each over a range: every N days, chosen weekdays, every other week, the months with no 31st, the second Tuesday, the last Friday, a 29 February, an end by date and by count, and the two ends of the range. The last ones are the traps of time: a series keeps one date a week across the Sundays on which the clock changes, a start at a time that does not exist (02:30 on the day the clocks go forward) or happens twice, and a late evening in a zone far from UTC, which must not slide to the next day.

Copy [`test/models/planner/recurrence/rrule_expander_test.rb`](../files/12-recurrence/test/models/planner/recurrence/rrule_expander_test.rb), which includes the contract and names the expander.

Copy [`test/models/planner/recurrence/rule_test.rb`](../files/12-recurrence/test/models/planner/recurrence/rule_test.rb). It checks that every offered rule goes to its text and back, that text which is not offered does not parse, that the day-based parts follow the anchor day unless the user chose them, which rules are valid, and the summary in words, in English and in Italian.

Run them:

```bash
bin/rails test test/models/planner/recurrence
```

They fail: there is no `Planner::Recurrence`.

The namespace first:

```ruby
# app/models/planner/recurrence.rb
# Repeating events.
#
# The rule a user writes (Rule) and the dates it produces (Expander).
module Planner::Recurrence
end
```

The rule is a value, so it is a `Data` class: immutable, compared by its attributes. It has what the form offers and nothing else. It also reads and writes the text that will be stored.

```ruby
# app/models/planner/recurrence/rule.rb
# What a user says about how an event repeats.
#
# Daily, weekly on some weekdays, monthly on a day or on the nth weekday, yearly
# on a date, each with an interval and an end (never, on a date, after N
# times). It reads and writes the RRULE text the series stores, and only the
# rules it offers: anything else does not parse.
class Planner::Recurrence::Rule < Data.define(:frequency, :interval, :weekdays, :month_day, :nth_weekday, :month, :until_on, :count)
  FREQUENCIES = %w[daily weekly monthly yearly].freeze
  WEEKDAYS = %w[MO TU WE TH FR SA SU].freeze
  NTH_WEEKDAY = /\A(-1|[1-4])(#{WEEKDAYS.join("|")})\z/
  INTERVALS = 1..99
  COUNTS = 1..999

  def initialize(frequency:, interval: 1, weekdays: [], month_day: nil, nth_weekday: nil, month: nil, until_on: nil, count: nil) = super

  # A rule whose day-based parts follow the anchor date, unless the user chose
  # them.
  def self.for_anchor(anchor, frequency:, monthly: "day", **attributes)
    attributes = attributes.compact_blank
    case frequency.to_s
    when "weekly"
      attributes[:weekdays] = [WEEKDAYS.fetch(anchor.cwday - 1)] if attributes[:weekdays].blank?
    when "monthly"
      if monthly.to_s == "weekday"
        nth = ((anchor.day - 1) / 7) + 1
        attributes[:nth_weekday] ||= "#{(nth == 5) ? -1 : nth}#{WEEKDAYS.fetch(anchor.cwday - 1)}"
      else
        attributes[:month_day] ||= anchor.day
      end
    when "yearly"
      attributes[:month] ||= anchor.month
      attributes[:month_day] ||= anchor.day
    end
    new(frequency: frequency.to_s, **attributes)
  end

  # The rule a text says, or nil when the text is not one of the offered rules
  # (including one written in another order).
  def self.parse(text)
    parts = text.to_s.split(";").to_h { |part| part.split("=", 2) }
    byday = parts["BYDAY"].to_s
    frequency = parts["FREQ"].to_s.downcase
    rule = new(
      frequency:, interval: Integer(parts.fetch("INTERVAL", 1)),
      weekdays: (frequency == "weekly") ? byday.split(",") : [],
      nth_weekday: (byday.presence if frequency == "monthly"),
      month_day: (Integer(parts["BYMONTHDAY"]) if parts["BYMONTHDAY"]),
      month: (Integer(parts["BYMONTH"]) if parts["BYMONTH"]),
      until_on: (Date.strptime(parts["UNTIL"], "%Y%m%d") if parts["UNTIL"]),
      count: (Integer(parts["COUNT"]) if parts["COUNT"])
    )
    rule if rule.valid? && rule.to_rrule == text
  rescue ArgumentError, TypeError
    nil
  end

  def to_rrule
    parts = ["FREQ=#{frequency.upcase}"]
    parts << "INTERVAL=#{interval}" if interval != 1
    parts << "BYDAY=#{weekdays.join(",")}" if weekdays.any?
    parts << "BYDAY=#{nth_weekday}" if nth_weekday
    parts << "BYMONTH=#{month}" if month
    parts << "BYMONTHDAY=#{month_day}" if month_day
    parts << "UNTIL=#{until_on.strftime("%Y%m%d")}" if until_on
    parts << "COUNT=#{count}" if count
    parts.join(";")
  end

  # The attributes that are wrong, as symbols.
  def errors
    errors = []
    errors << :frequency unless FREQUENCIES.include?(frequency)
    errors << :interval unless INTERVALS.cover?(interval)
    errors << :count unless count.nil? || COUNTS.cover?(count)
    errors << :count if count && until_on
    errors.concat(day_errors)
  end

  def valid? = errors.empty?

  # The rule in words, like "Every 2 weeks on Mon, Wed, until 3 Dec 2026".
  def summary
    on = case frequency
    when "weekly" then words("on_weekdays", days: weekdays.map { |day| weekday_name(day) }.join(", "))
    when "monthly" then monthly_summary
    when "yearly" then words("on_date", day: month_day, month: I18n.t("date.abbr_month_names")[month])
    end
    ending = if until_on then words("until", date: I18n.l(until_on, format: "%-d %b %Y"))
    elsif count then words("times", count:)
    end
    # i18n-tasks-use t("planner.recurrence.summary.every.daily")
    # i18n-tasks-use t("planner.recurrence.summary.every.weekly")
    # i18n-tasks-use t("planner.recurrence.summary.every.monthly")
    # i18n-tasks-use t("planner.recurrence.summary.every.yearly")
    [[words("every.#{frequency}", count: interval), on].compact.join(" "), ending].compact.join(", ")
  end

  private

  def monthly_summary
    return words("on_month_day", day: month_day) unless nth_weekday

    # i18n-tasks-use t("planner.recurrence.summary.nth.1")
    # i18n-tasks-use t("planner.recurrence.summary.nth.2")
    # i18n-tasks-use t("planner.recurrence.summary.nth.3")
    # i18n-tasks-use t("planner.recurrence.summary.nth.4")
    # i18n-tasks-use t("planner.recurrence.summary.nth.-1")
    words("on_nth_weekday", nth: words("nth.#{nth_weekday[/\A-?\d/]}"), weekday: weekday_name(nth_weekday[-2, 2]))
  end

  # The short name of a weekday code ("MO"). The names start on Sunday.
  def weekday_name(code) = I18n.t("date.abbr_day_names")[(WEEKDAYS.index(code) + 1) % 7]

  def day_errors
    case frequency
    when "weekly"
      (weekdays.any? && weekdays.all? { |day| WEEKDAYS.include?(day) }) ? [] : [:weekdays]
    when "monthly"
      errors = []
      errors << :nth_weekday if nth_weekday && !NTH_WEEKDAY.match?(nth_weekday)
      errors << :month_day if month_day.nil? == nth_weekday.nil? || (month_day && !(1..31).cover?(month_day))
      errors
    when "yearly"
      errors = []
      errors << :month unless month.is_a?(Integer) && (1..12).cover?(month)
      errors << :month_day unless month_day.is_a?(Integer) && (1..31).cover?(month_day)
      errors
    else
      []
    end
  end

  def words(key, **options) = I18n.t("planner.recurrence.summary.#{key}", **options)
end
```

Three of its methods deserve a look.

`for_anchor` builds a rule for an event on a given day. A weekly rule with no weekday chosen is on the weekday of the anchor, a monthly one is on the day of the month of the anchor, or on the nth weekday if the user chose that, and a yearly one is on its date. The form will not have to ask the user for what the day already says.

`parse` is strict on purpose. It reads the text, builds a rule and accepts it only if the rule is valid and writes back exactly the same text. A rule that the app does not offer, such as `FREQ=DAILY;BYHOUR=3`, or an offered one written in another order, is `nil`. The text in the database is then always something that this class wrote.

`errors` answers with the names of the attributes that are wrong, as symbols, and the form will turn them into messages. An end by date and an end by count together are an error: one rule has one end.

The expander:

```ruby
# app/models/planner/recurrence/expander.rb
# The dates a rule produces.
#
# It is the one place that knows the expansion library, and it is pure: no
# database. Another implementation has to pass the same contract
# (test/support/expander_contract.rb).
module Planner::Recurrence::Expander
  UNTIL = /;?UNTIL=(\d{8})/

  # The local dates in `between` (both ends included), ascending.
  #
  # The rule is read from the anchor at `start_time` in `time_zone` (midnight
  # when `start_time` is nil), so a wall-clock time that does not exist on a day
  # moves forward.
  def self.dates(rrule:, starts_on:, start_time:, time_zone:, between:)
    # ActiveSupport's zone moves a time that does not exist forward and takes
    # the first of a time that happens twice. TZInfo's local_time raises for
    # both, and for a midnight that is skipped.
    zone = ActiveSupport::TimeZone[time_zone] or raise ArgumentError, "unknown time zone: #{time_zone}"
    until_on = Date.strptime(rrule[UNTIL, 1], "%Y%m%d") if rrule.match?(UNTIL)
    hour, minute = start_time ? start_time.split(":").map(&:to_i) : [0, 0]
    anchor = zone.local(starts_on.year, starts_on.month, starts_on.day, hour, minute).to_time
    rule = RRule::Rule.new(rrule.sub(UNTIL, ""), dtstart: anchor, tzid: time_zone)

    from = zone.local(between.first.year, between.first.month, between.first.day).to_time
    to = zone.local(between.last.year, between.last.month, between.last.day, 23, 59, 59).to_time
    rule.between(from, to).map(&:to_date).select do |date|
      between.cover?(date) && (until_on.nil? || date <= until_on)
    end
  end
end
```

It takes the text of the rule, the day the series starts, the time it starts at and its zone, and the range of days wanted, and gives the local dates in the range, both ends included, in order.

Two details are there on purpose.

The rule is anchored at the start time in the zone of the series, so a Monday at 18:00 stays at 18:00 on both sides of a change of the clock, and `ActiveSupport::TimeZone` is the one that moves a time that does not exist forward and takes the first of a time that happens twice, where `TZInfo` raises.

And `UNTIL` is taken out of the text and applied to the dates by the `Expander`, because the library reads it as an instant and would drop the last day when the series has a time.

The words of the summary are in the locale files. In `config/locales/planner/en.yml`, under `planner`:

```yaml
# config/locales/planner/en.yml (new, under planner)
recurrence:
  summary:
    every:
      daily:
        one: Every day
        other: Every %{count} days
      monthly:
        one: Every month
        other: Every %{count} months
      weekly:
        one: Every week
        other: Every %{count} weeks
      yearly:
        one: Every year
        other: Every %{count} years
    nth:
      "-1": last
      "1": 1st
      "2": 2nd
      "3": 3rd
      "4": 4th
    on_date: on %{day} %{month}
    on_month_day: on day %{day}
    on_nth_weekday: on the %{nth} %{weekday}
    on_weekdays: on %{days}
    times:
      one: once
      other: "%{count} times"
    until: until %{date}
```

Copy the Italian twin from `planner/it.yml` and normalize.

`words` looks them up with `I18n.t("planner.recurrence.summary.#{key}")`. `i18n-tasks` follows that one interpolated part, which covers `on_weekdays`, `until` and the others, but not the keys of two parts, such as `every.weekly` and `nth.2`: the hints above the two lines that build them mark those as used.

The names of the months and weekdays are the ones of `rails-i18n`. In `config/i18n-tasks.yml`, the `date` line of chapter 2 gains `abbr_month_names`:

```yaml
# config/i18n-tasks.yml (in ignore_missing, replacing the date line)
- "date.{day_names,abbr_day_names,abbr_month_names}"
```

Run the tests again. They pass. Optionally, run `bin/ci`.

Commit: `Expand recurrence rules`.

## 2. Series tables and records

A repeating event is stored as a series: the template of its occurrences, the rule and the span in which it shows. This step makes the tables and the model, and the columns that say which series made an event.

A series is not an entity and cannot be linked: it is not something the user finds in a list, it is the reason some events exist. Its occurrences are events, and they are the ones that can be linked.

Start with the tests.

Copy [`test/models/planner/series_test.rb`](../files/12-recurrence/test/models/planner/series_test.rb). Leave out for now two blocks: `describe "when it is made from the form"`, at the start, which comes back in step 10, and `describe ".from_event"`, at the end, which comes back in step 8. The rest checks the validations, the chain, what the database refuses when the model is skipped, and the trash.

In `test/models/user_deletion_test.rb`, the test that deletes a user gets a series with a skipped date and an event of it before the deletion:

```ruby
# test/models/user_deletion_test.rb (before the user is deleted)
series = Planner::Series.create!(user: member, title: "Rent", starts_on: Date.new(2026, 10, 5), time_zone: "Europe/Rome", rrule: "FREQ=MONTHLY;BYMONTHDAY=5")
series.exclusions.create!(user_id: member.id, excluded_on: Date.new(2026, 11, 5))
Planner::Event.create!(user: member, title: "Rent", day: Date.new(2026, 10, 5), series:, occurrence_on: Date.new(2026, 10, 5))
```

And one more expectation after it:

```ruby
# test/models/user_deletion_test.rb (after the user is deleted)
_([Planner::Series.where(user_id: member.id).count, Planner::SeriesExclusion.where(user_id: member.id).count]).must_equal [0, 0]
```

Run the tests. They fail: there is no series.

Generate the migration:

```bash
bin/rails generate migration CreatePlannerSeries
```

Replace its contents:

```ruby
# db/migrate/20261010120000_create_planner_series.rb
class CreatePlannerSeries < ActiveRecord::Migration[8.1]
  def change
    create_table :planner_series do |t|
      t.references :user, null: false, foreign_key: {on_delete: :cascade}, index: false
      t.integer :chain_id
      t.string :title, null: false
      t.text :notes
      t.integer :priority, null: false, default: 1
      t.date :starts_on, null: false
      t.date :from_on
      t.date :ends_on
      t.integer :tracks_done, null: false, default: 0
      t.string :start_time
      t.integer :duration_minutes
      t.string :time_zone, null: false
      t.string :rrule, null: false
      t.integer :lock_version, null: false, default: 0
      t.datetime :deleted_at
      t.timestamps
      t.index [:id, :user_id], unique: true
      t.index [:user_id, :chain_id]
      t.index [:user_id, :deleted_at], where: "deleted_at IS NOT NULL", name: "index_planner_series_trash"
      t.check_constraint "length(trim(title)) BETWEEN 1 AND 255", name: "chk_planner_series_title"
      t.check_constraint "priority BETWEEN 0 AND 3", name: "chk_planner_series_priority"
      t.check_constraint "tracks_done IN (0, 1)", name: "chk_planner_series_tracks_done"
      t.check_constraint "(start_time IS NULL) = (duration_minutes IS NULL) AND (duration_minutes IS NULL OR duration_minutes > 0)", name: "chk_planner_series_times"
      t.check_constraint "start_time IS NULL OR start_time GLOB '[0-2][0-9]:[0-5][0-9]'", name: "chk_planner_series_start_time"
      t.check_constraint "ends_on IS NULL OR ends_on >= starts_on", name: "chk_planner_series_ends"
      t.check_constraint "from_on IS NULL OR from_on >= starts_on", name: "chk_planner_series_from"
      t.check_constraint "starts_on = date(starts_on) AND (from_on IS NULL OR from_on = date(from_on)) AND (ends_on IS NULL OR ends_on = date(ends_on))", name: "chk_planner_series_date_format"
      t.check_constraint "length(rrule) BETWEEN 1 AND 255", name: "chk_planner_series_rrule"
    end
    add_foreign_key :planner_series, :planner_series, column: [:chain_id, :user_id], primary_key: [:id, :user_id]

    create_table :planner_series_exclusions do |t|
      t.integer :series_id, null: false
      t.integer :user_id, null: false
      t.date :excluded_on, null: false
      t.index [:series_id, :excluded_on], unique: true
      t.check_constraint "excluded_on = date(excluded_on)", name: "chk_planner_series_exclusions_date_format"
    end
    add_foreign_key :planner_series_exclusions, :planner_series, column: [:series_id, :user_id], primary_key: [:id, :user_id], on_delete: :cascade

    add_column :planner_items, :series_id, :integer
    add_column :planner_items, :occurrence_on, :date
    add_index :planner_items, [:series_id, :occurrence_on], unique: true
    add_foreign_key :planner_items, :planner_series, column: [:series_id, :user_id], primary_key: [:id, :user_id]
    add_check_constraint :planner_items, "(series_id IS NULL) = (occurrence_on IS NULL)", name: "chk_planner_items_series_pair"
    add_check_constraint :planner_items, "series_id IS NULL OR type = 'Planner::Event'", name: "chk_planner_items_series_events"
    add_check_constraint :planner_items, "occurrence_on IS NULL OR occurrence_on = date(occurrence_on)", name: "chk_planner_items_occurrence_format"
  end
end
```

Most of it is the rules of the series, written in the database as well as in the model, as in the chapters before.

A series has the fields an item has, so it could be the template of any of them: the title, the notes, the priority, whether it tracks done, and the time of day as `start_time` and `duration_minutes`, with the zone it is in. It has no column for the kind of item it makes, so it makes one kind only, events: the check constraint on `planner_items` below and `build_occurrence` in step 3 both say so. It has the day it starts, `starts_on`, and the two ends of the span in which it shows: `from_on` and `ends_on`. Both are optional. The rule is `rrule`.

`chain_id` points the parts of a series that was split in two at the first of them. The foreign key is composite, `(chain_id, user_id)` pointing at `(id, user_id)`, the same trick as the links of chapter 11: a chain cannot reach another user's series, and for that `(id, user_id)` is unique.

A skipped date is a row of `planner_series_exclusions`, with the series and the date. It has the `user_id` too, for the composite key, and it goes with the series when the series is deleted.

An event gets `series_id` and `occurrence_on`: the series that made it, and the date the rule gave it. They come together or not at all, only events can have them, and `[series_id, occurrence_on]` is unique, so a date has one event at most. That last index is what makes touching a ghost safe when two requests arrive together; step 3 relies on it.

`lock_version` on the series is for two requests that change it at the same time: the second one fails instead of overwriting the first, and step 11 says so in words.

Migrate:

```bash
bin/rails db:migrate
```

Now the models. The event gets its side of the association.

In `app/models/planner/item.rb`, after `belongs_to :user`:

```ruby
# app/models/planner/item.rb (after belongs_to :user)
# Set only on the events a series made. `occurrence_on` is the date the rule
# gave the event, and it stays when the event moves.
#
# No inverse: an unsaved occurrence must not join `series.events`,
# or saving the series would save it.
belongs_to :series, class_name: "Planner::Series", optional: true, inverse_of: false
```

`inverse_of: false` matters. With an inverse, building an occurrence with `series: series` would add it to `series.events`, and saving the series would then save every ghost built from it. The test for it is in step 3.

And after `done?`:

```ruby
# app/models/planner/item.rb (after done?)

# Whether this is an instance of a repeating series.
def occurrence? = series_id.present?
```

The exclusion is small:

```ruby
# app/models/planner/series_exclusion.rb
# A date a series skips.
#
# It is an occurrence of a recurring events series that was deleted on its own.
#
# The skip outlives the occurrence's row, so the unsaved occurrence of a purged
# row does not come back.
class Planner::SeriesExclusion < ApplicationRecord
  belongs_to :series, class_name: "Planner::Series", inverse_of: :exclusions

  validates :excluded_on, presence: true
end
```

The series, for now without what later steps add:

```ruby
# app/models/planner/series.rb
# An event that repeats.
#
# It holds the template of the occurrences, the rule that gives their dates and
# the span that limits them (`starts_on`, `from_on`, `ends_on`). It is not an
# entity and cannot be linked: its occurrences are events, saved when someone
# touches them (see Planner::Series::Occurrences).
#
# A series split by "this and following" becomes a chain of parts that share the
# `chain_id` of the first. "All events" means every part of the chain.
class Planner::Series < ApplicationRecord
  include Core::SoftDeletable

  belongs_to :user
  has_many :events, class_name: "Planner::Event", foreign_key: :series_id, inverse_of: :series, dependent: nil
  has_many :exclusions, class_name: "Planner::SeriesExclusion", foreign_key: :series_id, inverse_of: :series, dependent: nil

  enum :priority, {low: 0, normal: 1, high: 2, urgent: 3}, default: :normal, validate: true

  normalizes :title, with: ->(title) { title.strip }

  validates :title, presence: true, length: {maximum: 255}
  validates :tracks_done, inclusion: {in: [0, 1]}
  validates :starts_on, presence: true
  validates :time_zone, inclusion: {in: ->(_) { Core::EffectivePreferences::ZONES }}
  validates :start_time, format: {with: Planner::Timed::CLOCK_TIME}, allow_nil: true
  validates :start_time, presence: true, if: :duration_minutes?
  validates :duration_minutes, presence: true, numericality: {only_integer: true, greater_than: 0}, if: :start_time?
  validate :rule_is_offered
  validate :span_is_ordered
  validate :ends_the_same_day

  scope :owned_by, ->(user) { where(user:) }

  def self.table_name = "planner_series"

  # The rule the stored text says, or nil when the text is not one of the
  # offered rules.
  def rule = Planner::Recurrence::Rule.parse(rrule)

  def rule=(rule)
    self.rrule = rule.to_rrule
  end

  def tracks_done? = tracks_done == 1

  # The `chain_id` of a part, or its own id when it is the first part. A series
  # that was never split is a chain of one.
  def chain_key = chain_id || id

  # Every part of the chain, earliest first.
  def chain
    self.class.where(user_id:, id: chain_key).or(self.class.where(user_id:, chain_id: chain_key))
      .order(:starts_on, :id).to_a
  end

  private

  def rule_is_offered
    errors.add(:rrule, :invalid) unless rule
  end

  # The time of day plus the duration must end before midnight, as for an event
  # (Planner::Timed).
  def ends_the_same_day
    return unless start_time&.match?(Planner::Timed::CLOCK_TIME) && duration_minutes.is_a?(Integer)

    hours, minutes = start_time.split(":").map(&:to_i)
    errors.add(:duration_minutes, :same_day) if (hours * 60) + minutes + duration_minutes > 24 * 60
  end

  def span_is_ordered
    errors.add(:ends_on, :before_start) if ends_on && starts_on && ends_on < starts_on
    errors.add(:from_on, :before_start) if from_on && starts_on && from_on < starts_on
    errors.add(:from_on, :after_end) if from_on && ends_on && starts_on && from_on > ends_on && ends_on >= starts_on
  end
end
```

Plain Rails, with two things to note.

The accessors `rule` and `rule=` give and take a `Planner::Recurrence::Rule`, and convert it from and to the text in the `rrule` column. The gem's own rule object is not seen here: only the `Expander` knows it. `rule` is `nil` when the text is not one the app offers, and then the series is invalid (`rule_is_offered`). The `rrule` text itself is still an attribute, and some code passes it on as it is, the `Expander` for one.

The second thing: a series includes `Core::SoftDeletable`, so it goes to the trash and back like the entities, with `deleted_at`, `trash`, `restore`, `kept` and `trashed`. The table has `deleted_at`, and that is all the concern needs: the series has no entity.

The error messages. In `config/locales/planner/en.yml`, merged into `activerecord.errors.models`:

```yaml
# config/locales/planner/en.yml (merge into activerecord.errors.models)
planner/series:
  attributes:
    duration_minutes:
      same_day: must end on the day it starts
    ends_on:
      before_start: must not be before the first day
    from_on:
      after_end: must not be after the last day
      before_start: must not be before the first day
    rrule:
      invalid: is not a repeat rule this app offers
```

Copy the Italian twin and normalize.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Commit: `Series tables and records`.

## 3. Ghosts and materialization

A recurring series makes events without making them. The rule and the template say what the occurrences are, and the pages draw them when asked. This step is the model of that: the dates of a series in a range, an unsaved event for a date, the row for a date if there is one, and the saving of that event.

An occurrence that nobody has touched is the ghost of the introduction: it exists only as an unsaved event built from the template. From here on this text calls it an unsaved occurrence.

Start with the tests.

Copy [`test/models/planner/series_occurrences_test.rb`](../files/12-recurrence/test/models/planner/series_occurrences_test.rb). It covers `dates` (the rule inside a range, clipped to the span of the series, less the skipped ones and the dates that have a row, whatever the state of the row, or had one before it moved), `build_occurrence` (an unsaved event with the template and the times of that day, which is not saved when the series is, and which keeps the wall-clock time on the day the clocks go forward), `occurrence` and `materialize`, including the one that loses a race.

Copy [`test/models/planner/occurrences_test.rb`](../files/12-recurrence/test/models/planner/occurrences_test.rb). It covers what a calendar asks for: the rows and the unsaved occurrences of a range together, a row instead of its unsaved occurrence on the day it moved to, nothing for a trashed row, a trashed series, another user's series or a day outside the span, and a number of queries that does not grow with the number of series.

Run them. They fail.

The occurrences of one series are a concern of the series, so they are in their own file, included by the model:

```ruby
# app/models/planner/series/occurrences.rb
# The occurrences of a series.
#
# A date is a ghost until someone touches it: an occurrence that exists only
# as an unsaved event built from the template. `materialize` makes one real,
# once, however many requests ask at the same time.
#
# A date that has a row (in any state, trashed included) or a skip is never an
# unsaved occurrence. A row keeps the date the rule gave it (`occurrence_on`)
# when it moves, so its old date does not become an unsaved occurrence again.
module Planner::Series::Occurrences
  extend ActiveSupport::Concern

  included do
    scope :overlapping, ->(range) do
      where(starts_on: ..range.last).where("planner_series.ends_on IS NULL OR planner_series.ends_on >= ?", range.first)
    end
  end

  # The dates the rule gives inside `range` and the visible span, less the
  # skipped ones.
  #
  # `skip`, a list of dates, spares the two queries that find them when the
  # caller asked for many series at once.
  def dates(range, skip: nil)
    window = [range.first, starts_on, from_on].compact.max..[range.last, ends_on].compact.min
    return [] if window.first > window.last

    found = Planner::Recurrence::Expander.dates(rrule:, starts_on:, start_time:, time_zone:, between: window)
    found - (skip || skipped(found))
  end

  # An unsaved event, as it would be if the date were touched now.
  def build_occurrence(date)
    event = Planner::Event.new(user_id:, series: self, occurrence_on: date, day: date, title:, notes:, priority:, tracks_done:)
    if start_time
      starts = ActiveSupport::TimeZone[time_zone].parse("#{date} #{start_time}")
      event.assign_attributes(starts_at: starts.utc, ends_at: (starts + duration_minutes.minutes).utc, time_zone:)
    end
    event
  end

  # The row for the date, else an unsaved occurrence, else nil (the rule does
  # not give the date, or it is skipped).
  def occurrence(date)
    events.includes(:entity).find_by(occurrence_on: date) || (build_occurrence(date) if dates(date..date).any?)
  end

  # The row for the date, made now if it was unsaved.
  #
  # Safe to call twice at once: the call that lost reads the winner.
  def materialize(date)
    found = occurrence(date) or raise ActiveRecord::RecordNotFound, "#{date} is not an occurrence of series #{id}"
    return found if found.persisted?

    found.save!
    found
  rescue ActiveRecord::RecordNotUnique
    events.includes(:entity).find_by!(occurrence_on: date)
  end

  private

  def skipped(found)
    exclusions.where(excluded_on: found).pluck(:excluded_on) + events.where(occurrence_on: found).pluck(:occurrence_on)
  end
end
```

`dates` is the rule seen through the span of the series. The window is the range asked for, cut to the day the series starts, to the first day that shows and to the last. The dates the rule gives in it are the candidates; the skipped ones, and the dates that have an event, are taken away, because a date with an event is shown by the event. `skip:` lets a caller that asks for many series at once bring those dates itself, with two queries for all of them.

`build_occurrence` makes an unsaved occurrence: a `Planner::Event.new` with the day, the template and, if the series has a time, the instants in the zone of the series. Building the instants from the wall-clock time of each day is what keeps 18:00 at 18:00 in July and in January.

`occurrence` is what a page that names a date asks for: the row, else an unsaved occurrence, else nothing.

`materialize` saves an unsaved occurrence. It is safe to call twice at once, because of the unique index of step 2: the second insert raises `RecordNotUnique`, and the call that lost reads the row that won. That is the whole of the race.

Include it in the series, after the validations:

```ruby
# app/models/planner/series.rb (after validate :ends_the_same_day)

include Planner::Series::Occurrences
```

And the other file, which a page asks for the events of a range:

```ruby
# app/models/planner/occurrences.rb
# What a calendar or an agenda shows for a range of days.
#
# The events of the user (rows) and the unsaved occurrences of their series,
# together. The number of queries is fixed, however many series there are.
module Planner::Occurrences
  def self.for(user, range)
    rows = Planner::Event.owned_by(user).kept.on_days(range).to_a
    series = Planner::Series.owned_by(user).kept.overlapping(range).to_a
    (rows + unsaved_occurrences(series, range)).sort_by do |event|
      [event.day, event.starts_at ? 1 : 0, event.starts_at.to_i, event.id.to_i]
    end
  end

  def self.unsaved_occurrences(series, range)
    return [] if series.empty?

    ids = series.map(&:id)
    excluded = Planner::SeriesExclusion.where(series_id: ids, excluded_on: range)
      .pluck(:series_id, :excluded_on).group_by(&:first)
    taken = Planner::Event.where(series_id: ids, occurrence_on: range)
      .pluck(:series_id, :occurrence_on).group_by(&:first)
    series.flat_map do |one|
      skip = (excluded.fetch(one.id, []) + taken.fetch(one.id, [])).map(&:last)
      one.dates(range, skip:).map { |date| one.build_occurrence(date) }
    end
  end
  private_class_method :unsaved_occurrences
end
```

`Planner::Occurrences.for(user, range)` is what the calendar and the agenda will ask. It reads the rows of the range and the series that overlap it, and asks `exclusions` and the events for all of them at once, so the number of queries does not depend on the number of series. The result is sorted by day, all-day first, then by start.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Commit: `Ghosts and materialization`.

## 4. One place for item addresses

An event has an address made from its id. An unsaved occurrence has no id: its address is its series and the date the rule gave it. Before there is anything to open, this step gathers the places that make the address of an item, so that the next steps change one helper and not eight views and controllers.

It is a refactor: nothing the user sees changes, and every test that passes now keeps passing. There are no new tests.

In `app/helpers/planner/items_helper.rb`, at the top of the module:

```ruby
# app/helpers/planner/items_helper.rb (at the top of the module)
# The address of an item's page.
#
# An unsaved occurrence (one nobody has touched yet) has no id: its address is
# its series and the date the rule gave it. Anything else has its own.
def item_path(item, **options)
  return polymorphic_path(item, **options) unless unsaved_occurrence?(item)

  planner_series_occurrence_path(item.series_id, item.occurrence_on.iso8601, **options)
end

def edit_item_path(item, **options)
  return polymorphic_path([:edit, item], **options) unless unsaved_occurrence?(item)

  edit_planner_series_occurrence_path(item.series_id, item.occurrence_on.iso8601, **options)
end

# Where ticking the box goes. An unsaved occurrence is saved by the tick.
def completion_path(item)
  return planner_item_completion_path(item) unless unsaved_occurrence?(item)

  planner_series_occurrence_completion_path(item.series_id, item.occurrence_on.iso8601)
end

# The element id of the box: the item's own, or its series and date for a
# unsaved occurrence, which has no id. Ids stay unique.
def completion_box_id(item)
  unsaved_occurrence?(item) ? "done_series_#{item.series_id}_#{item.occurrence_on.iso8601}" : "done_item_#{item.id}"
end

def state_path(item)
  return planner_item_state_path(item) unless unsaved_occurrence?(item)

  planner_series_occurrence_state_path(item.series_id, item.occurrence_on.iso8601)
end

# An occurrence of a series that is not saved yet.
def unsaved_occurrence?(item) = item.new_record? && item.occurrence?
```

Every other item has `series_id` nil, so `unsaved_occurrence?` is false and the helpers give the same addresses as before. A new event, which is not saved and has no series, is not an unsaved occurrence either.

The state button uses the state address. In the same file, in `state_button`:

```ruby
# app/helpers/planner/items_helper.rb (in state_button)
form_with url: state_path(item), method: :patch do
```

The controllers that redirect to an item's page need the same helper. A controller can ask the views' helper, which keeps it in one place. In `app/controllers/concerns/planner/item_pages.rb`, before `item_copy`:

```ruby
# app/controllers/concerns/planner/item_pages.rb (before item_copy)
# The address of an item's page, the one the views use (an unsaved occurrence
# has no id).
def item_path(item, **options) = helpers.item_path(item, **options)
```

In `app/controllers/planner/items_controller.rb`, in `update`:

```ruby
# app/controllers/planner/items_controller.rb (in update)
redirect_to item_path(@item, back: back_param), notice: kind_t("updated")
```

And in `app/controllers/planner/states_controller.rb`:

```ruby
# app/controllers/planner/states_controller.rb (in update)
redirect_to item_path(item, back: back_param), status: :see_other
```

In the entries, `Planner::EntriesHelper` uses the item's address for the link, and the helpers of the check for its form and its id. In `entry_attributes`:

```ruby
# app/helpers/planner/entries_helper.rb (in entry_attributes)
href: item_path(item, back: request.fullpath),
```

And `completion_check`:

```ruby
# app/helpers/planner/entries_helper.rb (replace completion_check)
def completion_check(item)
  form_with url: completion_path(item), method: :patch, data: {controller: "auto-submit"} do
    render Core::UI::CheckboxComponent.new(name: "done", checked: item.done?, label: t("planner.calendars.show.done_label", title: item.title),
      id: completion_box_id(item), data: {action: "auto-submit#submit"})
  end
end
```

In the page of an item, the edit button. In `app/views/planner/items/_show_content.html.erb`:

```erb
<%# app/views/planner/items/_show_content.html.erb (the edit button) %>
<%= render(Core::UI::ButtonComponent.new(href: edit_item_path(item, back: back_param))) { kind_t(item, "edit") } %>
```

And in the edit page, the back link and the form of the delete confirmation. In `app/views/planner/items/edit.html.erb`:

```erb
<%# app/views/planner/items/edit.html.erb (in the page header: back_href) %>
back_href: item_path(@item, back: back_param)
```

```erb
<%# app/views/planner/items/edit.html.erb (the form of the confirmation) %>
<%= form_with url: item_path(@item), method: :delete do %>
```

Optionally, run the whole suite, `bin/ci`. It passes, and nothing looks different.

Commit: `One place for item addresses`.

## 5. Open an occurrence

The pages of an event are all there: the details, the dialog, the edit form. This step lets them be asked for an occurrence by its series and its date, whether it has an event yet or not.

The address is `/planner/series/:series_id/occurrences/:on`, with the date as `2026-10-12`. An unsaved occurrence is shown without saving anything. The first change that matters, an update, saves it.

Start with the tests. Copy [`test/controllers/planner/occurrences_controller_test.rb`](../files/12-recurrence/test/controllers/planner/occurrences_controller_test.rb). It is a focused file. The behavior of the pages themselves is covered by the tests of the events controller, which the new controller inherits; this one covers what differs: that an unsaved occurrence is shown and saves nothing, that the row is shown when the date has one, that a date the rule does not give, a skipped one, a malformed one, a trashed row, another user's series and a trashed series are all 404, that the first change saves the unsaved occurrence as an event and keeps its place in the series, that moving it to another day keeps the date the rule gave, and that the request can never choose the series, the date, the owner or the state.

Run it. It fails: there is no route.

Add the route. In `config/routes.rb`, in the `planner` namespace, after `resources :events`:

```ruby
# config/routes.rb (in namespace :planner, after resources :events)
# An unsaved occurrence has no id: it is named by its series and the date
# the rule gave it.
resources :series, only: [] do
  resources :occurrences, only: %i[show edit update], param: :on do
    resource :completion, only: :update
    resource :state, only: :update
  end
end
```

`param: :on` names the date segment: nested under the occurrence, its routes ask for `occurrence_on`.

`resources :series, only: []` has no routes of its own: there is no page of a series, only of its occurrences.

The route helpers are the ones step 4 calls: `planner_series_occurrence_path(series, on)`, `edit_planner_series_occurrence_path(series, on)` and, for the done box and the state buttons of the page, the completion and state helpers of the occurrence.

The controllers behind those two are the ones of the items, and step 6 teaches them the new addresses.

The controller:

```ruby
# app/controllers/planner/occurrences_controller.rb
# Serves the event pages (show, edit, update) for an event that may not exist
# yet.
#
# An occurrence is saved as an event when an update on it makes its existence as
# a distinct record important.
#
# Note that other controllers can also materialize an occurrence: when it is
# marked as "done" in CompletionsController for example.
class Planner::OccurrencesController < Planner::EventsController
  def update
    super
  rescue ActiveRecord::RecordNotUnique
    # Another request saved this occurrence first: the change goes to that one.
    @item = @item.series.occurrence(@item.occurrence_on)
    super
  end

  private

  # One occurrence of a series, named by the series and the date the rule gave
  # it.
  def set_item
    series = Planner::Series.owned_by(Current.user).kept.find(params[:series_id])
    @item = series.occurrence(Date.iso8601(params[:on])) || raise(ActiveRecord::RecordNotFound)
    raise ActiveRecord::RecordNotFound if @item.persisted? && @item.trashed?
  rescue Date::Error
    raise ActiveRecord::RecordNotFound
  end
end
```

It is an events controller. The show page, the edit page and the update are the ones of events, with the same views, the same dialog, the same permitted fields and the same redirects.

The only thing that changes is how the item is found: by the series, owned by the user and kept, and the date. A date that the rule does not give, or that a skip took out, is a 404, and so is a row in the trash. The date is read with `Date.iso8601`, and what does not parse is a 404 too.

`update` has a second chance. If the item was an unsaved occurrence, the save inserts a row, and if another request inserted it first, the unique index raises. The change is then made to the row that won, as if the first request had not been there.

Three small changes make the views work for an item that is not saved.

The title of the edit page is the title the page was opened with, whatever has been typed since, and an unsaved occurrence has no stored title: it uses the one from its series.

In `app/helpers/planner/items_helper.rb`, after `state_path`:

```ruby
# The title the page was opened with, whatever has been typed since.
#
# The occurrence of a series has no title of its own, it uses the one from
# its series.
def item_title_was(item) = item.new_record? ? item.series&.title || item.title : item.title_was
```

In `app/views/planner/items/edit.html.erb`, the three places that used `@item.title_was` use it:

```erb
<%# app/views/planner/items/edit.html.erb (the title, the header and the warning) %>
<% content_for :title, kind_t(@item, "edit_title", title: item_title_was(@item)) %>
...
title: kind_t(@item, "edit_title", title: item_title_was(@item)), back_href: item_path(@item, back: back_param)
...
<p class="mb-4"><%= kind_t(@item, "delete_warning", title: item_title_was(@item)) %></p>
```

The form of an item posts to the item's address, and a occurrence's form is an update, with `PATCH`, though the record is new. In `app/views/planner/items/_form.html.erb`:

```erb
<%# app/views/planner/items/_form.html.erb (the first line) %>
<%= form_with model: item, url: item_path(item), method: (:patch if unsaved_occurrence?(item)), id: "item-form" do |form| %>
```

For a new event, `item_path` is the address of the collection and the method is the default, so the form is what it was.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

There is nothing in the interface that leads to an occurrence yet. To see one, make a series in the console and open it:

```bash
bin/rails console
```

```ruby
series = Planner::Series.create!(user: User.find_by!(email_address: "demo-user@example.com"), title: "Piano practice", starts_on: Date.current, time_zone: "Europe/Rome",
  rrule: "FREQ=DAILY", start_time: "20:00", duration_minutes: 45)
puts Rails.application.routes.url_helpers.planner_series_occurrence_path(series, Date.current.iso8601)
```

The last line prints the address of today's occurrence. Sign in and open it.

The page has the details of an event called Piano practice, with its edit button, and nothing was saved: `Planner::Event.count` is as before. Press the edit button, change the notes, save: now there is an event, with the series and the date it came from. Leave the series where it is: the next steps show it.

Commit: `Open an occurrence`.

## 6. Tick, abandon and link an occurrence

Opening an occurrence saves nothing. A tick, an abandon and a link need an event to exist, so each saves the unsaved occurrence as part of its own change, once. This step adds the three, and what the page of an unsaved occurrence says about links.

Start with the tests. Copy [`test/controllers/planner/occurrence_changes_test.rb`](../files/12-recurrence/test/controllers/planner/occurrence_changes_test.rb). It ticks, abandons and links through the addresses of an unsaved occurrence: the first tick saves one event, done, and a second does not make a second; ticking the months ahead one by one saves each on its own; the row that is already there is ticked, and so is the one another request saved first; a series that does not track done saves nothing; in the dialog the page behind refreshes and the details redraw with the saved event; a date the rule does not give, another user's series and a trashed series are 404 and nothing is saved. It also checks that an address by item id is not turned into an address by series by a query string.

Copy [`test/components/core/ui/links_placeholder_component_test.rb`](../files/12-recurrence/test/components/core/ui/links_placeholder_component_test.rb) and [`its preview`](../files/12-recurrence/test/components/previews/core/ui/links_placeholder_component_preview.rb).

Run them. They fail.

The routes. Step 5 added the completion and the state to the occurrence. The materialization joins them. In `config/routes.rb`, in the block of `resources :occurrences`:

```ruby
# config/routes.rb (in resources :occurrences, after resource :state)
resource :materialization, only: :create
```

The completions and the states already have controllers, with an address by item id (`/planner/items/:item_id/completion`). The same controllers serve the addresses of the occurrence. The part they share is finding the item:

```ruby
# app/controllers/concerns/planner/item_lookup.rb
# Finds the item a change is about.
#
# The route names it either by id, for any item, or by series and date, for an
# occurrence of a series: the row if the date has one, an unsaved occurrence
# otherwise. Only an address by series reaches the second case, whatever the
# query string says.
#
# `changing` yields the item to the block that changes it. If the item was
# unsaved and another request saved it first, it yields the row that won, so
# the block runs again on that one.
module Planner::ItemLookup
  extend ActiveSupport::Concern

  private

  def find_item
    # What the address says, not what the query string adds: only an address by
    # series names a series.
    named = request.path_parameters
    return Planner::Item.owned_by(Current.user).kept.find(named[:item_id]) unless named.key?(:series_id)

    series = Planner::Series.owned_by(Current.user).kept.find(named[:series_id])
    item = series.occurrence(Date.iso8601(named[:occurrence_on].to_s)) || raise(ActiveRecord::RecordNotFound)
    raise ActiveRecord::RecordNotFound if item.persisted? && item.trashed?

    item
  rescue Date::Error
    raise ActiveRecord::RecordNotFound
  end

  # Yields the item to the block that changes it.
  #
  # When the item was unsaved and another request saved it first, yields the
  # row that won, and the block runs again on that one.
  def changing(item)
    yield item
  rescue ActiveRecord::RecordNotUnique
    raise if item.persisted?

    yield item.series.occurrence(item.occurrence_on)
  end
end
```

`find_item` reads the address, and not the parameters: `request.path_parameters` has only what the route captured. That matters: a query string `?series_id=1` added to an address by item id would otherwise switch the lookup to the series branch. The test with the query string is there for it.

`changing` yields an item to the block that changes it and, if the item was an unsaved occurrence and the save lost the race, yields the row that won, so the block runs again on that one. A change runs on the unsaved event and the save inserts it, so a change that is refused, or invalid, saves nothing.

The controllers. In `app/controllers/planner/completions_controller.rb`:

```ruby
# app/controllers/planner/completions_controller.rb
class Planner::CompletionsController < ApplicationController
  include Planner::ItemPages
  include Planner::ItemLookup

  def update
    item = find_item
    if item.tracks_done? && item.active?
      done = params[:done] == "1"
      item = changing(item) do |target|
        target.mark_done(done)
        target.save!
        target
      end
      flash[:notice] = item.done? ? t(".done", title: item.title) : t(".not_done", title: item.title)
    else
      flash[:alert] = t(".refused")
    end
    return redraw_dialog(item) if in_dialog?

    redirect_back_or_to default_back_path(item), status: :see_other
  end
end
```

And in `app/controllers/planner/states_controller.rb`:

```ruby
# app/controllers/planner/states_controller.rb
# Abandon, cancel and reopen: each model defines its own rules
# (Item#change_state), this only reports what happened.
class Planner::StatesController < ApplicationController
  include Planner::ItemPages
  include Planner::ItemLookup

  # What was done, by the state the item is in afterwards
  DONE = {"abandoned" => "abandoned", "cancelled" => "cancelled", "active" => "reopened"}.freeze

  def update
    changed = false
    item = changing(find_item) do |target|
      changed = target.change_state(params[:state])
      target
    end
    if changed
      flash[:notice] = item_copy(item, DONE.fetch(item.state))
    else
      flash[:alert] = t(".refused")
    end
    return redraw_dialog(item) if in_dialog?

    redirect_to item_path(item, back: back_param), status: :see_other
  end
end
```

The materialization is the third change, for what only needs the event to exist, the links:

```ruby
# app/controllers/planner/materializations_controller.rb
# Makes an unsaved occurrence a real event now, for what needs one to exist
# (links).
#
# The page then shows the event.
class Planner::MaterializationsController < ApplicationController
  include Planner::ItemPages
  include Planner::ItemLookup

  def create
    item = find_item
    item = item.series.materialize(item.occurrence_on) if item.new_record?
    return redraw_dialog(item) if in_dialog?

    redirect_to item_path(item, back: back_param), status: :see_other
  end
end
```

The page of an unsaved occurrence cannot have a Links section: a link joins two records, and an unsaved occurrence is not one. It has instead a heading, a sentence that says the link would belong to this event only, and the usual "Add link" button, which makes the event and shows the real section. The user is not told about the saving: nothing happens until the button is pressed, and the text is about what matters to them. The component:

```ruby
# app/components/core/ui/links_placeholder_component.rb
# Stands in for the Links section of a record that does not exist yet.
#
# That is an occurrence of a repeating event nobody has touched. It has the same
# heading, a sentence that says why, and what the page puts inside it (the
# button that makes the record).
class Core::UI::LinksPlaceholderComponent < ApplicationComponent
  def initialize(text:, id: "links-placeholder")
    @text = text
    @id = id
  end

  def call
    tag.div(id: @id, role: "group", "aria-labelledby": "#{@id}-heading", class: "mt-8") do
      safe_join([
        tag.h2(t("core.ui.links_section.placeholder_heading"), id: "#{@id}-heading", class: "mb-2 text-lg font-semibold"),
        tag.p(@text, class: "mb-2"),
        content
      ])
    end
  end
end
```

In the page of an item, `app/views/planner/items/_show_content.html.erb`, the Links section at the end becomes:

```erb
<%# app/views/planner/items/_show_content.html.erb (replace the last line, links_section) %>
<% if unsaved_occurrence?(item) %>
  <%= render(Core::UI::LinksPlaceholderComponent.new(text: t("planner.items.show.links_placeholder"))) do %>
    <%= form_with url: planner_series_occurrence_materialization_path(item.series_id, item.occurrence_on.iso8601) do %>
      <%= hidden_field_tag :back, back_param if back_param %>
      <%= render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary)) { t("core.ui.links_section.add") } %>
    <% end %>
  <% end %>
<% else %>
  <%= links_section(item.id) %>
<% end %>
```

The texts, in `config/locales/planner/en.yml`, merged into `planner.items.show`:

```yaml
# config/locales/planner/en.yml (merge into planner.items.show)
links_placeholder: This event repeats. A link belongs to this event only, not to the whole series.
```

And in `config/locales/core/en.yml`, merged into `core.ui.links_section`:

```yaml
# config/locales/core/en.yml (merge into core.ui.links_section)
placeholder_heading: Links
```

Copy the Italian twins and normalize.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Today's occurrence became an event in step 5, so use tomorrow's. In the console, print its address:

```ruby
puts Rails.application.routes.url_helpers.planner_series_occurrence_path(Planner::Series.last, Date.tomorrow.iso8601)
```

Open it. Below the details is "Links" with the sentence and the button "Add link". Press it: the page reloads with the real Links section, and `Planner::Series.last.events.count` is 2.

Commit: `Tick, abandon and link recurring events`.

## 7. Show recurring events

The occurrences of a series are in the calendar and the agenda, on every day the rule gives, as entries like any others, with a loop icon in the status strip that says the event repeats.

The entry needs nothing new for it. Chapter 11 made the strip of statuses a row of chips that decides by its own width what to show, and a chip is a plain hash. That an event repeats is one more chip, `{icon: :repeat, label: "Repeats"}`. Wide enough, it has its word. Narrower, only the icon, which has "Repeats" as its name for a screen reader and as a tooltip. In a box of the week that is cut short it is the icon, and nothing else on the line moves.

Start with the tests.

In `test/controllers/planner/calendars_controller_test.rb` and `test/controllers/planner/agendas_controller_test.rb`, a block at the end of the `describe` of each, from the copies in [`calendars_controller_test.rb`](../files/12-recurrence/test/controllers/planner/calendars_controller_test.rb) and [`agendas_controller_test.rb`](../files/12-recurrence/test/controllers/planner/agendas_controller_test.rb): `describe "recurring events"`.

Both check that an unsaved occurrence is shown on each day the rule gives and links to its own address, with the chip, and that nothing was saved by looking; that an event made from an unsaved occurrence is shown once, in place of the unsaved occurrence, linking to the event; that a moved occurrence is shown on its new day only; and that a deleted date, a trashed series and another user's series show nothing. The agenda block also checks that the done boxes of unsaved occurrences have an element id each, and that an unsaved occurrence has neither the pin nor a number of links while the event made from it has both.

In `test/system/planner/recurrence_test.rb`, copy the file from [`files/`](../files/12-recurrence/test/system/planner/recurrence_test.rb) and leave out for now the blocks `describe "the repeat fields of the event form"` (step 10), `describe "editing an occurrence for more than itself"` (steps 11 and 12), `describe "the weekdays of an occurrence"` (step 11) and `describe "the trash"` (step 13).

Cutting a block can leave two blank lines in a row, which Standard flags. Many editors fix it on save; to be sure, run `bin/rails standard:fix`.

What is left checks, in both themes, that the calendar, the agenda and the pages of an occurrence have no accessibility violations, that opening an occurrence in the dialog saves nothing, that the pages fit a 320 pixel screen, and that ticking an unsaved occurrence in the agenda or in its dialog saves only that one, and linking it from its dialog saves it and shows the Links section.

Copy the previews. [`entry_component_preview.rb`](../files/12-recurrence/test/components/previews/core/ui/entry_component_preview.rb) gains the examples `repeating` and `repeating_compact`, and its worst case, `ALL_STATUSES`, now has all four chips. In [`entry_strip_preview.rb`](../files/12-recurrence/test/components/previews/core/ui/entry_strip_preview.rb) the chip joins the worst case too: `REPEATS`, and `EVERY_STATUS` with it.

Run the tests of the step. They fail.

The loop is an icon. In `Core::UI::IconComponent`, the comment at the top and a new path, after `pin`:

```ruby
# app/components/core/ui/icon_component.rb (the comment at the top, the end of PATHS)
# `pin` and `repeat` are from Tabler Icons (MIT), drawn on the same 24 px grid.
...
    pin: "M15 4.5l-4 4l-4 1.5l-1.5 1.5l7 7l1.5 -1.5l1.5 -4l4 -4M9 15l-4.5 4.5M14.5 4l5.5 5.5",
    repeat: "M4 12v-3a3 3 0 0 1 3 -3h13m-3 -3l3 3l-3 3M20 12v3a3 3 0 0 1 -3 3h-13m3 3l-3 -3l3 -3"
```

The word, in `config/locales/core/en.yml`, merged into `core.ui.entry`:

```yaml
# config/locales/core/en.yml (merge into core.ui.entry)
repeats: Repeats
```

Copy the Italian twin and normalize.

The chip. In `Planner::EntriesHelper`, `entry_statuses` gets one line, between the priority and the links:

```ruby
# app/helpers/planner/entries_helper.rb (in entry_statuses, after the priority)
(item.occurrence? ? {icon: :repeat, label: t("core.ui.entry.repeats")} : nil),
```

The order is the order of importance: what happened to the event, its priority, that it repeats, how many links it has.

An entry also has a command at the end of its line, the pin that selects the record. An unsaved occurrence is not a record and cannot be selected. In `entry_attributes`:

```ruby
# app/helpers/planner/entries_helper.rb (in entry_attributes, replace commands:)
commands: (select_command(item) unless unsaved_occurrence?(item))
```

An unsaved occurrence has no id, so it has no links to count either: `link_status` asks the index for the links of an id that is `nil` and gets none. The controllers hand the index the ids of what is on the page, and only the saved ones have an id.

The calendar and the agenda read their events from `Planner::Occurrences`. In `app/controllers/planner/calendars_controller.rb`:

```ruby
# app/controllers/planner/calendars_controller.rb (in show, replace the two lines of the events and the index)
@events_by_day = Planner::Occurrences.for(Current.user, @period.grid_range).group_by(&:day)
@link_index = Core::LinkIndex.new(@events_by_day.values.flatten.filter_map(&:id))
```

And in `app/controllers/planner/agendas_controller.rb`:

```ruby
# app/controllers/planner/agendas_controller.rb (in show, replace the two lines of the events and the index)
@events_by_day = Planner::Occurrences.for(Current.user, @period.range).group_by(&:day)
@link_index = Core::LinkIndex.new(@events_by_day.values.flatten.filter_map(&:id))
```

The schedule and the todo list read tasks and todos, which never repeat.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Open the calendar at the month of the series of step 5: a Piano practice on every day, with the loop icon.

Open the week and the day: in the boxes the icon is on the line above the title.

Open the agenda: the loop icon is first, then its word description.

In Lookbook, open **Entry Strip** and **Entry**, the examples with the loop icon and the ones with every status: where the pin is drawn, the row of chips and the pin must not cover each other. Look at the shortest and the narrowest cards: the worst case now has four chips.

Click on "Piano practice": the dialog opens with its details. Press **Add link**: the dialog stays open with the Links section, and the loop icon is on the event in the agenda, with the pin too, because now it is a record.

Commit: `Show recurring events in the calendar and the agenda`.

## 8. The repeat fields model

A user says that an event repeats with a few fields on the form of a new event: how often, every how many, on which days, until when. This step is the model of those fields. The form itself comes in step 10.

`Planner::Recurrence::Form` is a plain model: `ActiveModel` with attributes, no table. The fields are `repeat[frequency]`, `repeat[interval]` and the others. It has the same names, labels and messages as any other model, and works with the same error summary.

Start with the tests.

Copy [`test/models/planner/recurrence/form_test.rb`](../files/12-recurrence/test/models/planner/recurrence/form_test.rb).

Leave out for now two examples, "compares by what matters for the frequency, not by what a hidden field sends" and "is built back from a rule, to fill the form of a series"; they come back in step 11.

The rest checks that the form does not repeat by default, that it reads what the request typed as strings, that the day-based parts come from the anchor, that the fields of another frequency are ignored (a hidden field still sends its value), that an end it was not asked for is ignored, that it says what is wrong on the attribute that is wrong, and that it has no rule when it does not repeat.

In `test/models/planner/series_test.rb`, put back the block `describe ".from_event"`, which makes a series from an event that is valid and not saved, and a rule.

Run them. They fail.

The form, without what step 11 adds:

```ruby
# app/models/planner/recurrence/form.rb
# What the Repeat fields of the event form send (`repeat[...]`), as strings.
#
# It turns them into a Rule for an anchor day. The form is a plain model, so the
# fields, the labels and the error messages work like any other.
class Planner::Recurrence::Form
  include ActiveModel::Model
  include ActiveModel::Attributes

  attribute :frequency, :string, default: "never"
  attribute :interval, :integer, default: 1
  attribute :weekdays, default: -> { [] }
  attribute :monthly, :string, default: "day"
  attribute :ends, :string, default: "never"
  attribute :until_on, :date
  attribute :count, :integer

  def self.model_name = ActiveModel::Name.new(self, nil, "Repeat")

  def repeating? = frequency.present? && frequency != "never"

  # The rule these fields describe for an event on `anchor`.
  #
  # It is nil when the fields do not repeat, or when they are wrong (see
  # `errors`).
  def rule_for(anchor)
    errors.clear
    return unless repeating?

    check_ends(anchor)
    errors.add(:interval, :out_of_range) unless Planner::Recurrence::Rule::INTERVALS.cover?(interval)
    return if errors.any?

    rule = Planner::Recurrence::Rule.for_anchor(anchor, frequency:, interval:, weekdays: (Array(weekdays).compact_blank if frequency == "weekly"), monthly:,
      until_on: (until_on if ends == "until"), count: (count if ends == "count"))
    rule.errors.each { |attribute| errors.add(RULE_ERRORS.fetch(attribute, :frequency), (attribute == :weekdays) ? :blank : :invalid) }
    rule if errors.empty?
  end

  private

  RULE_ERRORS = {frequency: :frequency, weekdays: :weekdays, interval: :interval, count: :count}.freeze

  def check_ends(anchor)
    case ends
    when "until"
      errors.add(:until_on, until_on ? :before_start : :blank) if until_on.nil? || until_on < anchor
    when "count"
      errors.add(:count, :out_of_range) unless Planner::Recurrence::Rule::COUNTS.cover?(count)
    end
  end
end
```

`rule_for(anchor)` is the one method that matters. It answers with the `Rule` the fields describe for an event on that day, or with `nil` when the fields do not repeat or are wrong, and then `errors` says what. It clears the errors first, so it can be asked again. The checks that are about the fields, an end date before the event, a number of times out of range, an interval out of range, are made here, in words of the form: `until_on` is blank, `count` is out of range. The ones that `Rule#errors` finds are turned into the errors of the field they came from.

The rule is built with `Rule.for_anchor`, and only from what the frequency uses: a weekly rule takes the weekdays, and a daily one does not, even if the request has them. That is the case of a hidden field, which the browser still sends.

The messages. In `config/locales/planner/en.yml`, under `en`:

```yaml
# config/locales/planner/en.yml (new, under en)
activemodel:
  attributes:
    repeat:
      count: Number of times
      frequency: Repeats
      interval: Interval
      until_on: Last day
      weekdays: Days of the week
  errors:
    models:
      repeat:
        attributes:
          count:
            out_of_range: must be a number from 1 to 999
          frequency:
            invalid: is not a way to repeat
          interval:
            out_of_range: must be a number from 1 to 99
          until_on:
            before_start: must not be before the first day
            blank: must be a date
          weekdays:
            blank: needs at least one day
```

`activemodel` is the namespace of the models that are not tables. `i18n-tasks` cannot see its keys being used, the same as `activerecord`'s.

In `config/i18n-tasks.yml`, in `ignore_unused`, before `activerecord.*`:

```yaml
# config/i18n-tasks.yml (in ignore_unused, before activerecord.*)
- "activemodel.*"
```

Copy the Italian twins and normalize.

A series is made from an event that is valid and a rule. In `app/models/planner/series.rb`, after `table_name` and before `rule`:

```ruby
# app/models/planner/series.rb (after table_name)
  # Builds a series from an event that is valid but not saved, and a rule.
  #
  # The event is the template and gives the first day. An all-day event has no
  # time zone, so the series takes the user's time zone for the request.
  def self.from_event(event, rule)
    timed = event.starts_at && event.ends_at
    new(
      user_id: event.user_id, title: event.title, notes: event.notes, priority: event.priority,
      tracks_done: event.tracks_done, starts_on: event.day,
      time_zone: event.time_zone || Time.zone.name,
      start_time: (event.start_time if timed),
      duration_minutes: (((event.ends_at - event.starts_at) / 60).to_i if timed),
      rrule: rule.to_rrule
    )
  end
```

An all-day event has no zone of its own, so the series takes the one of the request. The event is the template and the first day: the title, the notes, the priority, whether it tracks done, the day and, for an event with times, the time of day and the length in minutes.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Commit: `Repeat fields model`.

## 9. Choice component for radio and check box groups

The repeat fields have groups of choices: radio buttons for how the month repeats and how it ends, and check boxes for the weekdays.

The form components so far have one control with its label (`FieldComponent`) and a fieldset for a group (`FieldsetComponent`). A group needs one more: a single choice, with its label beside it, whether it is a radio button or one box of a list.

Start with the tests. Copy [`test/components/core/ui/choice_component_test.rb`](../files/12-recurrence/test/components/core/ui/choice_component_test.rb) and [`its preview`](../files/12-recurrence/test/components/previews/core/ui/choice_component_preview.rb). The test draws a radio button inside its own label, checked when the model has the value; a box of a list, named with brackets and checked when the model has the value among others, with no hidden field; a control that is described by its hint; and a control that takes data attributes.

Run them. They fail.

```ruby
# app/components/core/ui/choice_component.rb
# One choice of a group, with its label beside it.
#
# It is a radio button (one value among several) or a check box of a list
# (`weekdays[]`). The group itself is a FieldsetComponent, whose legend names
# it. The label is the click target, 24 px high at least.
class Core::UI::ChoiceComponent < ApplicationComponent
  TYPES = %i[radio_button check_box].freeze

  def initialize(form:, attribute:, value:, label:, type:, hint: nil, **input_options)
    raise ArgumentError, "unknown type: #{type}" unless TYPES.include?(type)

    @form = form
    @attribute = attribute
    @value = value
    @label = label
    @type = type
    @hint = hint
    @input_options = input_options
  end

  def call
    tag.div(class: "mb-1") do
      safe_join([tag.label(safe_join([control, tag.span(@label)]), class: "inline-flex min-h-6 items-center gap-2"), hint].compact)
    end
  end

  private

  def control_id = @form.field_id(@attribute, @value.to_s.downcase)

  def hint_id = "#{control_id}_hint"

  def hint = (tag.p(@hint, id: hint_id, class: "ml-7 text-sm text-base-content/80") if @hint)

  def control
    options = {class: ((@type == :radio_button) ? "radio" : "checkbox"), "aria-describedby": (hint_id if @hint)}.merge(@input_options).compact
    if @type == :radio_button
      @form.radio_button(@attribute, @value, options)
    else
      checked = Array(@form.object.public_send(@attribute)).include?(@value)
      @form.check_box(@attribute, options.merge(multiple: true, checked:), @value, nil)
    end
  end
end
```

The label wraps the control and its text, so the whole label is the click target, and it is at least 24 pixels high (`min-h-6`), the minimum size of a target. The group is a `FieldsetComponent`, whose legend names it.

A hint, when there is one, is the description of the control.

The ids come from the form builder (`field_id`), so a page with two forms of the same model does not repeat them.

A check box of a list has to be `name[]` and has no hidden field, which Rails adds by default to send an unchecked box: here, an empty list is no weekday, and the form decides what that means. That is why the box is built with `multiple: true`, a checked state taken from the model, and a `nil` for the unchecked value.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Open Lookbook and look at **Choice**: a group of three radio buttons and a list of check boxes, with one hint.

Commit: `Choice component for radio and check box groups`.

## 10. Repeat fields on the event form

A user makes a series the way they make an event: with the form of a new event, which now has the repeat fields.

They are a select for how often and, depending on the choice, the interval, the weekdays, the monthly mode and the end, with a sentence under them that says the rule in words as it changes.

Saving a repeating event makes a series.

The fields work without JavaScript: every field shows and the server ignores the ones that the frequency does not use. A Stimulus controller shows only the fields in use and reads the rule back, in a polite live region. The words come from the server, from the same `Rule#summary` the lists use, so there is one place that knows a rule.

Start with the tests.

In `test/controllers/planner/events_controller_test.rb`, put the block `describe "repeating events"` from [`the copy`](../files/12-recurrence/test/controllers/planner/events_controller_test.rb).

It checks that the new form offers the fields set to "does not repeat", that the weekdays start from the first weekday of the user, that the fields are not offered to an event that exists or to one made to be linked, that saving makes a series and not an event and sends the user to the first day, that an all-day event makes a series too, that "does not repeat" makes a plain event, that every wrong thing is said at once with what was typed kept, that the request cannot choose the owner of the series or its place in a chain, that a series that tracks done cannot start more than a year back, said on the day field, and that junk in the fields is a 422 and not a crash.

In `test/models/planner/series_test.rb`, put back the block `describe "when it is made from the form"`: a series that tracks done starts at most a year back, and only when it is made from the form.

Copy [`test/controllers/planner/recurrence_summaries_controller_test.rb`](../files/12-recurrence/test/controllers/planner/recurrence_summaries_controller_test.rb).

In `test/components/core/ui/error_summary_component_test.rb`, two examples at the end: the summary lists the errors of other records too, each linked to its own field, and it shows when only another record has errors.

In `test/system/planner/recurrence_test.rb`, put back the block `describe "the repeat fields of the event form"`: that only the fields the frequency and the end use are shown, that the rule is read back in words in a polite live region as it changes, that a series is made from the form, that what was typed is kept and the errors are in the summary, accessibility in both themes, 320 pixels, and the dialog.

Run the tests of the step. They fail.

The error summary lists the errors of one record. The repeat fields are another record, the `Form`, and their errors have to be in the same summary, each linked to its own field. In `app/components/core/ui/error_summary_component.rb`, replace the class with:

```ruby
# app/components/core/ui/error_summary_component.rb
class Core::UI::ErrorSummaryComponent < ApplicationComponent
  # also: other records whose fields sit in the same form, like the repeat
  # fields of the event form. Their errors are listed after the record's own,
  # each linked to its own field.
  def initialize(record:, id: "error-summary", autofocus: true, also: [])
    @records = [record, *also]
    @id = id
    @autofocus = autofocus
  end

  def render? = @records.any? { |record| record.errors.any? }

  # [message, field id or nil]; the id matches form_with's default for a model
  def items
    @records.flat_map do |record|
      record.errors.map do |error|
        [error.full_message, (error.attribute == :base) ? nil : "#{record.model_name.param_key}_#{error.attribute}"]
      end
    end
  end
end
```

And its template says how many from the list, not from one record. In `app/components/core/ui/error_summary_component.html.erb`:

```erb
<%# app/components/core/ui/error_summary_component.html.erb (the heading) %>
<h2 class="font-bold"><%= t("core.ui.error_summary.title", count: items.size) %></h2>
```

The form of an item passes the repeat fields to the summary. In `app/views/planner/items/_form.html.erb`:

```erb
<%# app/views/planner/items/_form.html.erb (the summary) %>
<%= render Core::UI::ErrorSummaryComponent.new(record: item, also: [@repeat_form].compact) %>
```

Only the events controller sets `@repeat_form`, so the form of a task or a todo has nothing to add.

The sentence under the fields comes from a controller that answers in plain text. In `config/routes.rb`, in the `planner` namespace, before `resources :events`:

```ruby
# config/routes.rb (in namespace :planner, before resources :events)
resource :recurrence_summary, only: :show
```

```ruby
# app/controllers/planner/recurrence_summaries_controller.rb
# The Repeat fields of the event form, said in words (plain text).
#
# The form reads the rule back to its user as they change it. The words are
# Planner::Recurrence::Rule#summary: one place speaks them, here and in the
# lists.
class Planner::RecurrenceSummariesController < ApplicationController
  def show
    anchor = Date.iso8601(params[:day].to_s)
    rule = Planner::Recurrence::Form.new(**repeat_params).rule_for(anchor)
    render plain: rule&.summary.to_s
  rescue Date::Error
    render plain: ""
  end

  private

  def repeat_params
    params.fetch(:repeat, {})
      .permit(:frequency, :interval, :monthly, :ends, :until_on, :count, weekdays: [])
      .to_h.symbolize_keys
  end
end
```

The page sends the fields as they are and the day of the event. The controller builds a `Form` from them and says its rule, or nothing when the rule is not complete or the day cannot be read. It is a GET, with no side effect.

The fields. Two helpers in `Planner::ItemsHelper`, after `unsaved_occurrence?`:

```ruby
# app/helpers/planner/items_helper.rb (after unsaved_occurrence?)
# The seven weekdays of the repeat fields, as [code, name], starting from the
# first weekday of the user.
def repeat_weekdays
  names = I18n.t("date.day_names")
  first = effective_preferences.first_weekday
  (0..6).map { |offset| (first + offset) % 7 }.map do |wday|
    [Planner::Recurrence::Rule::WEEKDAYS.fetch((wday - 1) % 7), names.fetch(wday)]
  end
end

# The rule of the repeat fields in words, for a form drawn again with what was
# typed. Nothing when the fields say nothing yet.
def repeat_summary(form, item) = form.rule_for(item.day || Date.current)&.summary
```

And the partial, `app/views/planner/events/_repeat_fields.html.erb`:

```erb
<%# app/views/planner/events/_repeat_fields.html.erb %>
<%# The Repeats fields (repeat[...]). Every field shows without JavaScript; repeat-fields hides what the chosen frequency does not
    use and reads the rule back in words, from the server, so the words are the ones the lists use. %>
<%# A new form starts with the weekday of its day ticked: the rule of a weekly event is on that day unless told otherwise %>
<% repeat_form.weekdays = [Planner::Recurrence::Rule::WEEKDAYS.fetch(item.day.cwday - 1)] if never && repeat_form.weekdays.blank? && item.day %>
<%= fields_for :repeat, repeat_form do |repeat| %>
  <div data-controller="repeat-fields" data-repeat-fields-url-value="<%= planner_recurrence_summary_path %>">
    <%= render(Core::UI::FieldsetComponent.new(legend: t("planner.repeat.legend"), id: "repeat-fields")) do %>
      <%= render Core::UI::FieldComponent.new(form: repeat, attribute: :frequency, label: Planner::Recurrence::Form.human_attribute_name(:frequency), as: :select,
            choices: [*("never" if never), *Planner::Recurrence::Rule::FREQUENCIES].map { |frequency| [t("planner.repeat.frequencies.#{frequency}"), frequency] },
            data: {repeat_fields_target: "frequency"}) %>
      <div data-repeat-fields-target="part" data-frequencies="daily weekly monthly yearly">
        <%= render Core::UI::FieldComponent.new(form: repeat, attribute: :interval, label: Planner::Recurrence::Form.human_attribute_name(:interval), as: :number_field,
              hint: t("planner.repeat.interval_hint"), min: 1, max: 99) %>
      </div>
      <div data-repeat-fields-target="part" data-frequencies="weekly">
        <%= render(Core::UI::FieldsetComponent.new(legend: Planner::Recurrence::Form.human_attribute_name(:weekdays), id: "repeat-weekdays")) do %>
          <% repeat_weekdays.each do |code, name| %>
            <%= render Core::UI::ChoiceComponent.new(form: repeat, attribute: :weekdays, value: code, label: name, type: :check_box) %>
          <% end %>
        <% end %>
      </div>
      <div data-repeat-fields-target="part" data-frequencies="monthly">
        <%= render(Core::UI::FieldsetComponent.new(legend: t("planner.repeat.monthly.legend"), id: "repeat-monthly")) do %>
          <% %w[day weekday].each do |mode| %>
            <%= render Core::UI::ChoiceComponent.new(form: repeat, attribute: :monthly, value: mode, label: t("planner.repeat.monthly.#{mode}"), type: :radio_button) %>
          <% end %>
        <% end %>
      </div>
      <div data-repeat-fields-target="part" data-frequencies="daily weekly monthly yearly">
        <%= render(Core::UI::FieldsetComponent.new(legend: t("planner.repeat.ends.legend"), id: "repeat-ends")) do %>
          <% %w[never until count].each do |mode| %>
            <%= render Core::UI::ChoiceComponent.new(form: repeat, attribute: :ends, value: mode, label: t("planner.repeat.ends.#{mode}"), type: :radio_button) %>
          <% end %>
          <div data-repeat-fields-target="end" data-ends="until">
            <%= render Core::UI::DateFieldComponent.new(form: repeat, attribute: :until_on, label: Planner::Recurrence::Form.human_attribute_name(:until_on)) %>
          </div>
          <div data-repeat-fields-target="end" data-ends="count">
            <%= render Core::UI::FieldComponent.new(form: repeat, attribute: :count, label: Planner::Recurrence::Form.human_attribute_name(:count), as: :number_field, min: 1, max: 999) %>
          </div>
        <% end %>
      </div>
      <p data-repeat-fields-target="summary" aria-live="polite" class="mb-2 font-semibold"><%= repeat_summary(repeat_form, item) %></p>
    <% end %>
  </div>
<% end %>
```

Every part that depends on the frequency is a `div` with the frequencies that use it, `data-frequencies="weekly"`, and every part that depends on the end, `data-ends="until"`. They are the targets of the Stimulus controller. A new form starts with the weekday of its day ticked, because a weekly event is on that day unless told otherwise.

The sentence at the end is the live region (`aria-live="polite"`), drawn on the server with what the form has, and then kept up to date by the controller.

The select has "Does not repeat" only in the form of a new event (`never`): an event of a series that is edited has a rule, and it cannot be turned into none from there. The partial is used by the form of an occurrence in the next step.

A small Ruby-nerd note: in the partial you'll see [*("never" if never), *Planner::Recurrence::Rule::FREQUENCIES]. The first splat applies to ("never" if never), which is either the string "never" or nil. A splatted string stays whole, so it adds one element, "never". A splatted nil expands into nothing. So [*("never" if never)] is either ["never"] or [], and never [nil], which would put an empty option in the select.

The form of an event adds the partial after its own fields. `Planner::EventsController` and its views, `app/views/planner/events/_extra_fields.html.erb`:

```erb
<%# app/views/planner/events/_extra_fields.html.erb (after the tracks_done field) %>
<%# An event that exists and is not part of a series cannot become a repeating one, and one made to be linked is a single event %>
<% if item.new_record? && linked_source.nil? %>
  <%= render "planner/events/repeat_fields", item:, never: true %>
<% end %>
```

An event made to be linked (`linked_to` in the request, chapter 11) is one event, and shows no repeat fields.

The Stimulus controller:

```javascript
// app/javascript/controllers/repeat_fields_controller.js
import { Controller } from "@hotwired/stimulus"

// The Repeat fields of the event form.
//
// It shows only the fields that the chosen frequency and end use. Without this
// controller every field shows, and the server ignores the ones that do not
// apply.
//
// It also reads the rule back in words, in a polite live region. The words come
// from the server, the one place that knows them: the same text the lists show.
export default class extends Controller {
  static targets = ["frequency", "part", "end", "summary"]
  static values = { url: String }

  connect() {
    this.form = this.element.closest("form")
    this.listener = (event) => {
      if (this.concerns(event.target)) this.update(event)
    }
    this.form.addEventListener("input", this.listener)
    this.form.addEventListener("change", this.listener)
    this.showFields()
  }

  disconnect() {
    this.form.removeEventListener("input", this.listener)
    this.form.removeEventListener("change", this.listener)
    clearTimeout(this.timer)
  }

  // The repeat fields and the day (the day-based parts of the rule follow it).
  concerns(field) {
    return field.name?.startsWith("repeat[") || field.name?.endsWith("[day]")
  }

  update(event) {
    this.followDay(event?.target)
    this.showFields()
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.refreshSummary(), 250)
  }

  // Until the user ticks a weekday, the one ticked is the weekday of the day
  // they chose.
  followDay(field) {
    if (field?.name === "repeat[weekdays][]")
      return void (this.weekdaysChosen = true)
    if (this.weekdaysChosen || !field?.name?.endsWith("[day]") || !field.value)
      return

    const code = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"][
      new Date(`${field.value}T12:00:00`).getDay()
    ]
    this.element
      .querySelectorAll("input[name='repeat[weekdays][]']")
      .forEach((box) => {
        box.checked = box.value === code
      })
  }

  showFields() {
    const frequency = this.frequencyTarget.value
    const ends = this.element.querySelector(
      "input[name='repeat[ends]']:checked"
    )?.value
    this.partTargets.forEach((part) => {
      part.hidden = !part.dataset.frequencies.split(" ").includes(frequency)
    })
    this.endTargets.forEach((end) => {
      end.hidden = end.dataset.ends !== ends
    })
  }

  async refreshSummary() {
    const turn = (this.turn = (this.turn || 0) + 1)
    const params = new URLSearchParams()
    for (const [name, value] of new FormData(this.form)) {
      if (name.startsWith("repeat[")) params.append(name, value)
    }
    params.set("day", this.form.querySelector("[name$='[day]']")?.value || "")
    try {
      const response = await fetch(`${this.urlValue}?${params}`, {
        headers: { Accept: "text/plain" }
      })
      // A slower answer to an older question must not replace the newer one.
      if (response.ok && turn === this.turn)
        this.summaryTarget.textContent = await response.text()
    } catch {
      // The words are a help, not the form: offline or failing, the form still
      // saves.
    }
  }
}
```

`showFields` hides the parts that the frequency or the end do not use, and runs when the controller connects, so what was typed before an error is still shown correctly.

`update` runs when a repeat field or the day changes: it shows and hides, follows the day for the weekday, and asks the server for the sentence after a quarter of a second without typing. The answers can arrive out of order, so each request has a number and only the latest is written. If the request fails, the form still saves: the words are helpful but not required.

Stimulus loads the controller on its own by its name, from `app/javascript/controllers/`.

The events controller makes the series. In `app/controllers/planner/events_controller.rb`:

```ruby
# app/controllers/planner/events_controller.rb
class Planner::EventsController < Planner::ItemsController
  helper_method :repeat_form

  # An event that repeats makes a series, not an event.
  #
  # Its first occurrence is unsaved, like the others. An event made to be linked
  # is always a single event, whatever the repeat fields say.
  def create
    return super unless repeating?

    @item = item_class.new(item_params.merge(user: Current.user))
    @item.validate
    rule = repeat_form.rule_for(@item.day) if @item.day
    if @item.errors.empty? && rule
      series = Planner::Series.from_event(@item, rule)
      if series.save(context: :entry)
        return dialog_done(kind_t("created")) if in_dialog?

        return redirect_to back_path_or_default(@item), notice: kind_t("created")
      end
      series.errors.each do |error|
        if error.attribute == :starts_on
          @item.errors.add(:day, error.message)
        else
          @item.errors.add(:base, error.full_message)
        end
      end
    end
    render :new, status: :unprocessable_content
  end

  private

  def item_class = Planner::Event

  def permitted_attributes = super + [:day, :start_time, :end_time, :tracks_done]

  def repeating? = params[:linked_to].blank? && repeat_form.repeating?

  # What the repeat fields sent, as strings.
  #
  # Anything that is not a plain value is left out.
  def repeat_form
    @repeat_form ||= if params[:repeat].present?
      permitted = params.slice(:repeat)
        .permit(repeat: [:frequency, :interval, :monthly, :ends, :until_on, :count, {weekdays: []}])
      Planner::Recurrence::Form.new(**(permitted[:repeat]&.to_h || {}).symbolize_keys)
    else
      Planner::Recurrence::Form.new
    end
  end
end
```

The new event is validated first, like any other event, so its errors and the repeat fields' errors are shown together. The rule is built for the day of the event.

Only if both are fine is the series made, with the event as the template: `Planner::Series.from_event`. Nothing else is saved: the first event of the series is an unsaved occurrence like the rest, and the series is in the calendar from the next page. If the series itself refuses, its reasons are copied to the event, like `save_and_link` does: the one about the first day goes to the day field, so the error summary links to it, and the others go to the form as a whole.

The series is saved with the context `entry`, the one of a series made from the form. A series that tracks done is ticked off one event at a time, so one that starts more than a year back is almost certainly a typo. The check is for the form: a series made another way, in a test or in the console, starts whenever it wants. In `app/models/planner/series.rb`, after the other `validate` lines:

```ruby
# app/models/planner/series.rb (after the other validate lines)
  validate :start_is_recent, on: :entry, if: :tracks_done?
```

After `include Planner::Series::Occurrences`:

```ruby
# app/models/planner/series.rb (after include Planner::Series::Occurrences)
  # How far back a series that tracks done can start, when it is made from the
  # form (`save(context: :entry)`).
  #
  # Such a series is ticked off one event at a time, so a start more than a year
  # back is almost certainly a typo.
  TRACKED_HISTORY = 1.year
```

And in the private part, before `rule_is_offered`:

```ruby
# app/models/planner/series.rb (in private, before rule_is_offered)
  def start_is_recent
    errors.add(:starts_on, :too_far_back) if starts_on && starts_on < Date.current - TRACKED_HISTORY
  end
```

The permitted parameters are listed key by key. The request can send neither the `user_id` of the series nor its `chain_id`, and a value that is not a plain one, a hash for example, is left out.

The texts, in `config/locales/planner/en.yml`, under `planner`:

```yaml
# config/locales/planner/en.yml (new, under planner)
repeat:
  ends:
    count: After a number of times
    legend: Ends
    never: Never
    until: On a date
  frequencies:
    daily: Daily
    monthly: Monthly
    never: Does not repeat
    weekly: Weekly
    yearly: Yearly
  interval_hint: Every 2 means every other day, week, month or year.
  legend: Repeat
  monthly:
    day: The same day of the month
    legend: Monthly on
    weekday: The same weekday of the month, such as the 2nd Tuesday
```

And the message of the series that starts too far back, in `activerecord.errors.models.planner/series.attributes`:

```yaml
# config/locales/planner/en.yml (merge into activerecord.errors.models.planner/series.attributes)
starts_on:
  too_far_back: must not be more than a year back for an event that tracks done
```

Copy the Italian twins and normalize.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Open the form of a new event: "Repeat" with a select, "Does not repeat".

Choose "Weekly": the days of the week appear, with the day of the event ticked, and the sentence "Every week on" with that day under them, such as "Every week on Mon".

Tick Wednesday, set the interval to 2 and choose "After a number of times": the sentence follows.

Save: the series is in the calendar, on both days, every second week.

Change the day of the event with the weekly rule chosen and the ticked weekday follows it, until a weekday is ticked by hand.

Choose "Daily" and an end date before the event: the error summary lists the end date, linked to its field, and the form is as it was.

Tick "Show a done checkbox", choose "Daily" and set the day two years back: the error summary lists the day, linked to its field.

Commit: `Repeat fields on the event form`.

## 11. Edit this, following or all

An event in a recurring series can be changed as its own occurrence, or used to alter part or all of the series itself. This is the center of recurrence: the edit form of an occurrence shows the rule of its series, asks which events the change is about, and applies it to them.

There are three scopes.

**This event** is a plain update of the occurrence, as since step 5: the others stay as they are.

**This and following events** splits the series at the occurrence: the old part ends the day before and a new part, in the same chain, takes over from there.

**All events** changes every part of the chain.

The form decides, and a request that says nothing means "this event", the safest default.

Start with the tests.

Copy [`test/models/planner/recurrence/edit_test.rb`](../files/12-recurrence/test/models/planner/recurrence/edit_test.rb). It is long, because the cases are many.

Splitting: that the old part ends the day before and the new part is of the same chain; that changing the first occurrence changes the series itself; that a new day moves the rule for good and the old day is gone from then on; that a new day on or before the occurrence before it is refused; that an invalid occurrence changes nothing; that the touched rows from the occurrence on move to the new part; that a row keeps what it had unless the change was about it; that a row the new rule no longer gives becomes an event of its own, with its state; that the skipped dates the new rule still gives are carried over; that a count is shared out; that nothing changed splits nothing; and the cases that came up while testing it.

Leave out for now the example "does not restart a count, nor detach the events a delete of the past trashed, when the first one left is edited" (in `describe "this and following"`): it deletes with the class of step 12, and it comes back there.

For "all": the template of every part changes and the day is ignored, an unsaved occurrence stays unsaved, and a new rule puts the chain back in one series, with the template of the part that was edited.

The last day of a series: for "all", it can be before the occurrence that was edited, which stays as an event of its own, and it cannot be before the first day of the series; for "following", it cannot be before the occurrence, and the message says to choose "all".

And that the events that were done are forgotten when the events stop tracking it: all of them for "all", and for "following" only the ones from the occurrence on.

Copy [`test/controllers/planner/series_scopes_test.rb`](../files/12-recurrence/test/controllers/planner/series_scopes_test.rb) and leave out for now the block `describe "deleting"`, at the end, which comes in step 12.

It checks the edit page of an unsaved occurrence and of an event, which offers the rule of the series and the three scopes with "this event" chosen, and does not offer them for an event outside a series; "this event" as the default, refusing a change of the rule with the message that says which scopes can make it; and "this and following" and "all" through the form, including the dialog.

In `test/models/planner/recurrence/form_test.rb`, put back the two examples left out in step 8: "compares by what matters for the frequency, not by what a hidden field sends" and "is built back from a rule, to fill the form of a series".

In `test/system/planner/recurrence_test.rb`, put back the block `describe "editing an occurrence for more than itself"` and leave out its second example, "removes this and the following events from the delete confirmation, which asks which ones" (step 12).

The others check moving the day for good from the dialog, the rule switched off for one event and the day switched off for all of them, and the page at 320 pixels and in both themes.

Put back also the block `describe "the weekdays of an occurrence"`: the weekdays of a series stay as its rule says when the day changes, on the form of an occurrence, for one event (which moves, with its time, on its own) and for the following ones; and on the form of a new event they follow the day until one is ticked by hand.

Run the tests of the step. They fail.

The form gets two methods it did not have. It can be built from a rule, to show the rule of a series that exists, and it can say whether two forms describe the same rule, by what matters for the frequency: the same rule typed with another hidden field is the same.

In `app/models/planner/recurrence/form.rb`, after `model_name`:

```ruby
# app/models/planner/recurrence/form.rb (after model_name)
  # Creates a new form from the given recurrence rule.
  def self.from_rule(rule)
    ends = if rule.until_on then "until"
    elsif rule.count then "count"
    else "never"
    end
    new(frequency: rule.frequency, interval: rule.interval, weekdays: rule.weekdays, monthly: (rule.nth_weekday ? "weekday" : "day"),
      ends:, until_on: rule.until_on, count: rule.count)
  end
```

And before `repeating?`:

```ruby
# app/models/planner/recurrence/form.rb (before repeating?)
  # What the fields say about the recurrence rule.
  #
  # What does not matter for the frequency chosen is left out, because a hidden
  # field still sends its value.
  def signature
    {frequency:, interval:, weekdays: (Array(weekdays).compact_blank.sort if frequency == "weekly"), monthly: (monthly if frequency == "monthly"),
     ends:, until_on: (until_on if ends == "until"), count: (count if ends == "count")}
  end
```

```ruby
# app/models/planner/recurrence/form.rb (before repeating?, after signature)
  def same_rule_as?(other) = signature == other.signature
```

The scope has its own small model, for the same reasons the repeat fields have:

```ruby
# app/models/planner/recurrence/scope_choice.rb
# Which events of a series are going to be changed by an edit or a delete
# (`apply[scope]`).
#
# This one, this and the ones after it, this and the ones before it (delete
# only), or all of them.
class Planner::Recurrence::ScopeChoice
  include ActiveModel::Model
  include ActiveModel::Attributes

  EDIT = %w[this following all].freeze
  DELETE = %w[this following past all].freeze

  attribute :scope, :string, default: "this"

  def self.model_name = ActiveModel::Name.new(self, nil, "Apply")

  # What the request asked for, as long as it is one of `allowed`.
  #
  # Otherwise the safest: this event only.
  def self.of(value, allowed: EDIT) = new(scope: (value if allowed.include?(value)) || "this")
end
```

`of` takes what the request sent and keeps it only if it is one of the allowed ones; anything else is "this". The two lists are the allowed values of edit and delete actions. The name is `of`, not `from`: a class method called `from` looks like a query to Brakeman, which would flag it as SQL injection.

The group of radio buttons, a partial. `app/views/planner/series/_scope_fields.html.erb`:

```erb
<%# app/views/planner/series/_scope_fields.html.erb %>
<%# Which events of the series the change is about. scopes: the ones to offer; choice: a Planner::Recurrence::ScopeChoice;
    kind: "edit" or "delete", whose hints to show; id and namespace keep the ids unique when a page has two of these groups %>
<%= fields_for :apply, choice, namespace: local_assigns[:namespace] do |apply| %>
  <%= render(Core::UI::FieldsetComponent.new(legend: t("planner.series.scope.legend"), id: local_assigns.fetch(:id, "apply-scope"))) do %>
    <% scopes.each do |scope| %>
      <%= render Core::UI::ChoiceComponent.new(form: apply, attribute: :scope, value: scope, label: t("planner.series.scope.#{scope}"), hint: t("planner.series.scope.hints.#{local_assigns.fetch(:kind, "edit")}.#{scope}"), type: :radio_button) %>
    <% end %>
  <% end %>
<% end %>
```

It takes the scopes to offer and the choice; `kind` selects the hints, which are different for an edit and a delete; `id` and `namespace` keep the ids unique when a page has two of these groups, as the edit page will have, once step 12 puts one in the confirmation of the delete.

The form of an event now has, for an occurrence, the rule of its series and the scopes. `app/views/planner/events/_extra_fields.html.erb`:

```erb
<%# app/views/planner/events/_extra_fields.html.erb %>
<%= render Core::UI::FieldComponent.new(form:, attribute: :tracks_done, label: item.class.human_attribute_name(:tracks_done), as: :check_box) %>
<%# An event of a series shows the rule of its series and asks which events the change is about. An event that exists and
    is not part of one cannot become a repeating one, and one made to be linked is a single event %>
<% if item.occurrence? %>
  <%= render "planner/events/repeat_fields", item:, never: false %>
  <%= render "planner/series/scope_fields", scopes: Planner::Recurrence::ScopeChoice::EDIT, choice: scope_choice %>
<% elsif item.new_record? && linked_source.nil? %>
  <%= render "planner/events/repeat_fields", item:, never: true %>
<% end %>
```

The center, `Planner::Recurrence::Edit`. It is a plain object: it takes the series, the occurrence, the scope, the attributes that were posted and the repeat fields that were posted, and it does the change in a transaction.

```ruby
# app/models/planner/recurrence/edit.rb
# Changes a repeating event for more than itself.
#
# "This and following" splits the series at the occurrence: the old part ends
# the day before, and a new part of the same chain takes over. "All" changes the
# whole chain. The change of the occurrence alone ("this event") is a plain
# update of the event, and it is not made here.
#
# The rules, which the user sees in the results:
#
# - Touched rows (the events a series made) get only what was changed in the
#   form, so a row edited on its own keeps its other fields. The edited event
#   gets everything posted.
# - The day belongs to the rule. "Following" can move it: the new part is
#   anchored on the new day, so the day-based part of the rule follows it.
#   "All" ignores it.
# - A row that the changed rule no longer gives becomes an event of its own.
#   Nothing is deleted.
# - A rule change on "all" puts the chain back into one series.
class Planner::Recurrence::Edit
  SCOPES = %w[this following all].freeze
  FIELDS = %i[title notes priority tracks_done].freeze

  # series: the part the occurrence belongs to.
  # item: the occurrence (unsaved or an event), not yet changed.
  # attributes: what the form posted for the event.
  # form: the repeat fields it posted.
  def initialize(series:, item:, scope:, attributes:, form:)
    raise ArgumentError, "unknown scope: #{scope}" unless %w[following all].include?(scope)

    @series = series
    @item = item
    @scope = scope
    @attributes = attributes
    @form = form
  end

  # True when it changed everything it should.
  #
  # Otherwise nothing changed, and the reasons are in the errors of the item and
  # of the form.
  def call
    original = snapshot
    @item.assign_attributes((@scope == "all") ? @attributes.except(:day) : @attributes)
    return false unless @item.valid?

    @changed = snapshot.reject { |name, value| name == :day || original[name] == value }.keys
    @day_moved = @scope == "following" && @item.day != original[:day]
    return true if @changed.empty? && !@day_moved && @form.same_rule_as?(Planner::Recurrence::Form.from_rule(@series.rule))

    done = false
    Planner::Series.transaction do
      done = (@scope == "following") ? following : all
      raise ActiveRecord::Rollback unless done
    end
    done
  rescue ActiveRecord::StaleObjectError
    refuse(:base, :stale_series)
  rescue ActiveRecord::RecordNotUnique
    refuse(:day, :taken)
  rescue ActiveRecord::RecordInvalid => error
    error.record.errors.full_messages.each { |message| @item.errors.add(:base, message) }
    false
  end

  private

  def snapshot
    {title: @item.title, notes: @item.notes.to_s, priority: @item.priority, tracks_done: @item.tracks_done, day: @item.day, start_time: @item.start_time.to_s, end_time: @item.end_time.to_s}
  end

  def refuse(attribute, type, **options)
    @item.errors.add(attribute, type, **options)
    false
  end

  def times_changed? = @changed.include?(:start_time) || @changed.include?(:end_time)

  # What a series takes from the change.
  def series_changes
    @series_changes ||= FIELDS.select { |name| @changed.include?(name) }.to_h { |name| [name, (name == :notes) ? @item.notes.presence : @item.public_send(name)] }.tap do |changes|
      next unless times_changed?

      timed = @item.starts_at && @item.ends_at
      changes.merge!(start_time: (@item.start_time if timed), duration_minutes: (((@item.ends_at - @item.starts_at) / 60).to_i if timed))
    end
  end

  # What a touched row takes from the change.
  def row_changes
    @row_changes ||= FIELDS.select { |name| @changed.include?(name) }.to_h { |name| [name, @item.public_send(name)] }.tap do |changes|
      changes.merge!(start_time: @item.start_time.to_s, end_time: @item.end_time.to_s) if times_changed?
    end
  end

  def following
    day = @item.occurrence_on
    anchor = @day_moved ? @item.day : day
    previous = @series.dates([@series.from_on, @series.starts_on].compact.max..(day - 1), skip: []).last
    if previous && anchor <= previous
      return refuse(:day, :not_after_previous, date: I18n.l(previous, format: "%-d %b %Y"))
    end

    rule = new_rule(anchor, day, previous)
    return false unless rule

    changes_for_later = later_parts(day)
    old_ends_on = @series.ends_on
    if previous
      @series.update!(ends_on: [day, anchor].min - 1)
      target = Planner::Series.create!(@series.slice(:user_id, :title, :notes, :priority, :tracks_done, :start_time, :duration_minutes, :time_zone)
        .merge(series_changes).merge(starts_on: anchor, ends_on: old_ends_on, rrule: rule.to_rrule, chain_id: @series.chain_key))
      Planner::Event.where(series_id: @series.id, occurrence_on: day..).update_all(series_id: target.id)
      Planner::SeriesExclusion.where(series_id: @series.id, excluded_on: day..).update_all(series_id: target.id)
    elsif @series.from_on && anchor == day
      # The earlier days are hidden, not gone: the anchor, and with it a count,
      # stays where it was.
      @series.update!(series_changes.merge(rrule: rule.to_rrule))
      target = @series
    else
      @series.update!(series_changes.merge(starts_on: anchor, from_on: nil, rrule: rule.to_rrule))
      target = @series
    end
    save_item(target, anchor)
    reconcile(target)
    changes_for_later.each { |part| change_in_place(part) }
    true
  end

  def all
    parts = @series.chain.reject(&:trashed?)
    return collapse(parts) unless @form.same_rule_as?(Planner::Recurrence::Form.from_rule(@series.rule))

    parts.each { |part| change_in_place(part) }
    true
  end

  # The rule from the new day on.
  #
  # The series' own when nothing about it was touched, else what the fields say.
  def new_rule(anchor, day, previous)
    old = @series.rule
    rule = (@form.same_rule_as?(Planner::Recurrence::Form.from_rule(old)) && anchor == day) ? old : rule_from_form(anchor, too_early: :before_occurrence)
    return unless rule

    # A count is shared out: the new part has what the earlier one did not use.
    if previous && rule.count && rule.count == old.count
      used = Planner::Recurrence::Expander.dates(rrule: @series.rrule, starts_on: @series.starts_on, start_time: @series.start_time, time_zone: @series.time_zone, between: @series.starts_on..(day - 1)).size
      rule = rule.with(count: old.count - used)
    end
    rule
  end

  # The parts of the chain that begin after the occurrence.
  #
  # They take the changes of the template, not a new rule.
  def later_parts(day) = @series.chain.reject { |part| part.trashed? || part.id == @series.id || part.starts_on <= day }

  def change_in_place(part)
    part.update!(series_changes) if series_changes.any?
    apply_to_rows(Planner::Event.where(series_id: part.id))
  end

  def apply_to_rows(rows)
    return if row_changes.empty?

    rows.each { |row| row.update!(row_changes) }
  end

  # Saves the edited event with everything posted, on the new part, and on the
  # new day if it moved.
  def save_item(target, anchor)
    unless @item.persisted?
      # An unsaved occurrence that the new rule does not give on its day would
      # vanish. It stays, as an event of its own.
      keep_alone unless target.dates(anchor..anchor, skip: []).any?
      return
    end

    @item.series_id = target.id
    @item.occurrence_on = anchor if @day_moved
    @item.save!
  end

  def keep_alone
    @item.series = nil
    @item.occurrence_on = nil
    @item.save!
  end

  # The rule of the fields.
  #
  # None given is said in words: a request that skips the select can ask for
  # "does not repeat".
  def rule_from_form(anchor, **options)
    rule = @form.rule_for(anchor, **options)
    @form.errors.add(:frequency, :invalid) if rule.nil? && @form.errors.empty?
    rule
  end

  # Touched rows that the rule no longer gives leave the series. The others take
  # the changes.
  def reconcile(target)
    # Events in the trash stay as they are: a delete of the past trashed them on
    # purpose.
    rows = Planner::Event.where(series_id: target.id).kept.to_a
    return if rows.empty?

    produced = target.dates(rows.map(&:occurrence_on).min..rows.map(&:occurrence_on).max, skip: []).to_set
    kept, gone = rows.partition { |row| produced.include?(row.occurrence_on) }
    Planner::Event.where(id: gone.map(&:id)).update_all(series_id: nil, occurrence_on: nil) if gone.any?
    apply_to_rows(kept.reject { |row| row.id == @item.id })
  end

  # A new rule for the whole chain.
  #
  # The first part keeps its anchor and takes everything over, with the template
  # of the part that was edited. The last day of the rule can be any day from
  # the first one the series shows, not only from the occurrence that was
  # edited.
  def collapse(parts)
    root = parts.find { |part| part.chain_id.nil? } || parts.first
    rule = rule_from_form(@item.occurrence_on, not_before: [root.starts_on, root.from_on].compact.max)
    return false unless rule

    last = parts.max_by(&:starts_on)
    (parts - [root]).each do |part|
      Planner::Event.where(series_id: part.id).update_all(series_id: root.id)
      Planner::SeriesExclusion.where(series_id: part.id).where.not(excluded_on: root.exclusions.select(:excluded_on)).update_all(series_id: root.id)
      part.destroy!
    end
    # A count shared out between the parts is the count of the whole again,
    # unless the user typed another.
    rule = rule.with(count: root.rule.count) if rule.count && root.rule.count && @form.count == @series.rule.count
    template = @series.slice(:title, :notes, :priority, :tracks_done, :start_time, :duration_minutes)
    root.update!(template.merge(series_changes).merge(rrule: rule.to_rrule, ends_on: last.ends_on))
    save_item(root, @item.occurrence_on)
    reconcile(root)
    true
  end
end
```

It is long, and nearly every line is a rule of what the user expects. Read it in this order:

`call` assigns what the form posted to the occurrence, and validates it, before touching the series: an invalid occurrence changes nothing.

It then compares the occurrence with how it was, field by field, to know what the user changed: only that is carried to the other events.

If the day moved with "following", or any field or the rule changed, it does the work in a transaction; if nothing changed, it does nothing, and does not split the series for no reason.

`following` is the split. `previous` is the last date before the occurrence. If the new day (the anchor) is on or before it, it refuses: the new part would overlap the old one. Otherwise it ends the old part before the new one starts, creates the new one with the rule from the anchor on, in the same chain, and moves the rows and skipped dates from the occurrence on to it. The parts of the chain that already begin after the occurrence keep their own rule and take the changes of the template. If there is no earlier date, the series itself is changed, not split: there is nothing to keep. When the first remaining event is edited after a "delete past", the series keeps its anchor, so a count does not start again.

`new_rule` is the rule from the new day on. It is the series' own when nothing about it was touched, and what the fields say otherwise. A count is shared out: the new part has the times that the old part did not use.

`save_item` saves the edited event with everything posted, on the new part and the new day if it moved. If it was an unsaved occurrence and the new rule does not give its day, it stays as an event of its own: it would vanish otherwise.

`reconcile` looks at the rows of the new part: the ones the rule no longer gives become events of their own, and the others take the changes. Nothing is deleted. The rows in the trash are left alone: a delete of the past put them there on purpose.

`all` changes every part of the chain. If the rule is the same, each part takes the changes, in place. If it changed, `collapse` puts the chain back in one series: the first part takes everything over, with the template of the part that was edited and the rows and skipped dates of the others, which are then deleted: everything they held has moved.

The last day of the rule is checked against a different day for each scope. "Following" starts a new part at the occurrence, so a last day before it leaves nothing, and the message says to choose "all". "All" ends the whole series, so the last day can be any day from the first one the series shows, also one before the occurrence that was edited: that occurrence, if the rule no longer gives its day, stays as an event of its own, like the saved events after the new end. Nothing is deleted by an edit. A series that was cut before, by a delete, keeps its cut: the last day can shorten it, not stretch it.

When the events stop tracking done, the events that were done forget it: an `Event` clears its `done_at` when `tracks_done` is off, and the rows the change reaches are saved through the model.

The errors are the ones of the occurrence, so the form shows them in the usual place: a day that is taken by another event of the series says so in words, and so does a series changed by someone else meanwhile, with `lock_version`.

The events controller decides. In `app/controllers/planner/events_controller.rb`, the helpers, with `scope_choice`:

```ruby
# app/controllers/planner/events_controller.rb (first line of the class)
helper_method :repeat_form, :scope_choice
```

An update, after `create`:

```ruby
# app/controllers/planner/events_controller.rb (after create)
# Changes an occurrence of a series.
#
# For this event only, it is the plain update. For the following events or
# all of them, Planner::Recurrence::Edit makes the change. The rule belongs to
# the series, so one event alone cannot change it.
def update
  return super unless @item.occurrence?
  return super if scope_choice.scope == "this" && !rule_changed?

  if scope_choice.scope == "this"
    repeat_form.errors.add(:frequency, :needs_scope)
  elsif series_edit.call
    return dialog_done(kind_t("updated")) if in_dialog?

    return redirect_to back_path_or_default(@item), notice: kind_t("updated")
  end
  render :edit, status: :unprocessable_content
end
```

And in the private part, the form can now show the rule of an occurrence's series, and there are three more methods:

```ruby
# app/controllers/planner/events_controller.rb (replace repeat_form and add the others)
def repeat_form
  @repeat_form ||= if params[:repeat].present?
    permitted = params.slice(:repeat)
      .permit(repeat: [:frequency, :interval, :monthly, :ends, :until_on, :count, {weekdays: []}])
    Planner::Recurrence::Form.new(**(permitted[:repeat]&.to_h || {}).symbolize_keys)
  elsif @item&.occurrence?
    Planner::Recurrence::Form.from_rule(occurrence_series.rule)
  else
    Planner::Recurrence::Form.new
  end
end

def scope_choice = @scope_choice ||= Planner::Recurrence::ScopeChoice.of(params.dig(:apply, :scope))

def rule_changed?
  params[:repeat].present? &&
    !repeat_form.same_rule_as?(Planner::Recurrence::Form.from_rule(occurrence_series.rule))
end

def series_edit
  Planner::Recurrence::Edit.new(series: occurrence_series, item: @item, scope: scope_choice.scope,
    attributes: item_params.to_h.symbolize_keys, form: repeat_form)
end

# The series the occurrence belongs to.
#
# An unsaved occurrence carries it. An event is looked up, which is a 404 for
# a trashed or foreign one.
def occurrence_series
  @occurrence_series ||= @item.new_record? ? @item.series : Planner::Series.owned_by(Current.user).kept.find(@item.series_id)
end
```

`update` has three outcomes.

For an event that is not an occurrence, or for "this event" with the rule as it was, it is the plain update, as before.

For "this event" with the rule changed, nothing is saved and the form says that the rule can only change for several events.

For the other two scopes, `Recurrence::Edit` is called, if it fails the form is shown again with the errors. Both the `OccurrencesController`, which inherits all of this, and the address by item id of an event that has a series, use it.

The form learns to check the last day against another day. In `app/models/planner/recurrence/form.rb`, replace `rule_for` and `check_ends`:

```ruby
# app/models/planner/recurrence/form.rb (replace rule_for)
  # The rule these fields describe for an event on `anchor`.
  #
  # The last day must not be before `not_before`, the first day the rule can
  # give (the anchor unless the caller says otherwise), or `too_early` is the
  # error. It is nil when the fields do not repeat, or when they are wrong (see
  # `errors`).
  def rule_for(anchor, not_before: anchor, too_early: :before_start)
    errors.clear
    return unless repeating?

    check_ends(not_before, too_early)
    errors.add(:interval, :out_of_range) unless Planner::Recurrence::Rule::INTERVALS.cover?(interval)
    return if errors.any?

    rule = Planner::Recurrence::Rule.for_anchor(anchor, frequency:, interval:, weekdays: (Array(weekdays).compact_blank if frequency == "weekly"), monthly:,
      until_on: (until_on if ends == "until"), count: (count if ends == "count"))
    rule.errors.each { |attribute| errors.add(RULE_ERRORS.fetch(attribute, :frequency), (attribute == :weekdays) ? :blank : :invalid) }
    rule if errors.empty?
  end
```

```ruby
# app/models/planner/recurrence/form.rb (replace check_ends)
  def check_ends(not_before, too_early)
    case ends
    when "until"
      errors.add(:until_on, until_on ? too_early : :blank) if until_on.nil? || until_on < not_before
    when "count"
      errors.add(:count, :out_of_range) unless Planner::Recurrence::Rule::COUNTS.cover?(count)
    end
  end
```

The rule keeps being built for the anchor, so the day-based parts follow it. Only the limit of the last day can be given apart.

Now the fields themselves follow the scope. A rule belongs to several events, so for "this event" the repeat fields are switched off. The day of an event is its own, so for "all events" the day is switched off. And the weekdays of a series that exists are the ones of its rule: they follow the day only on the form of a new event, where they are a suggestion. The partial tells the controller which form it is. In `app/views/planner/events/_repeat_fields.html.erb`, the first `div`:

```erb
<%# app/views/planner/events/_repeat_fields.html.erb (replace the first div) %>
  <div data-controller="repeat-fields" data-repeat-fields-url-value="<%= planner_recurrence_summary_path %>" data-repeat-fields-follow-day-value="<%= never %>">
```

In `app/javascript/controllers/repeat_fields_controller.js`, add to the comment above the class:

```javascript
// app/javascript/controllers/repeat_fields_controller.js (end of the comment above the class)
//
// On the form of an occurrence of a series it also follows the scope chosen
// ("Apply to"): the rule is for several events, so its fields are off for "This
// event", and the day is the event's own, so it is off for "All events".
```

Replace the values:

```javascript
// app/javascript/controllers/repeat_fields_controller.js (replace static values)
  static values = { url: String, followDay: Boolean }
```

In `connect`, after `this.showFields()`:

```javascript
// app/javascript/controllers/repeat_fields_controller.js (in connect, after this.showFields())
    this.followScope()
```

Replace `concerns`, `update` and `followDay`, and add `followScope` after them:

```javascript
// app/javascript/controllers/repeat_fields_controller.js (replace concerns, update and followDay)
  // The repeat fields, the day (the day-based parts of the rule follow it) and
  // the scope.
  concerns(field) {
    return (
      field.name?.startsWith("repeat[") ||
      field.name?.endsWith("[day]") ||
      field.name === "apply[scope]"
    )
  }

  update(event) {
    this.followDay(event?.target)
    this.followScope()
    this.showFields()
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.refreshSummary(), 250)
  }

  // On the form of a new event, until the user ticks a weekday, the one ticked
  // is the weekday of the day they chose. The weekdays of an event that is
  // already part of a series are the ones of its rule, and stay.
  followDay(field) {
    if (!this.followDayValue) return
    if (field?.name === "repeat[weekdays][]")
      return void (this.weekdaysChosen = true)
    if (this.weekdaysChosen || !field?.name?.endsWith("[day]") || !field.value)
      return

    const code = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"][
      new Date(`${field.value}T12:00:00`).getDay()
    ]
    this.element
      .querySelectorAll("input[name='repeat[weekdays][]']")
      .forEach((box) => {
        box.checked = box.value === code
      })
  }

  // The fields that the scope chosen cannot change are off: the rule for "This
  // event", the day for "All events". A form with no scope has them all on.
  followScope() {
    const scope = this.form.querySelector(
      "input[name='apply[scope]']:checked"
    )?.value
    this.ruleOff = scope === "this"
    if (!scope) return

    this.element.querySelectorAll("input, select").forEach((field) => {
      field.disabled = this.ruleOff
    })
    const day = this.form.querySelector("[name$='[day]']")
    if (day) day.disabled = scope === "all"
  }
```

And at the start of `refreshSummary`:

```javascript
// app/javascript/controllers/repeat_fields_controller.js (start of refreshSummary)
    // The fields are off, so there is nothing to read back.
    if (this.ruleOff) return

```

A field that is off is not sent, so the server sees no repeat fields for "this event" and does the plain update. The refusal of a changed rule for one event stays in the controller for a request that does not come from this form. Without JavaScript every field is on, and the server's message says what to choose.

The texts, in `config/locales/planner/en.yml`. The scopes, under `planner`:

```yaml
# config/locales/planner/en.yml (merge into planner)
series:
  scope:
    all: All events
    following: This and following events
    hints:
      edit:
        all: 'Every event of the series, including earlier and later ones. The day cannot be changed: to move the start, edit the first event with “This and following events”.'
        following: This event and every later one, from the day you set. A number of times counts from this one.
        this: Only this event. The other events and the recurrence rule are not changed.
    legend: Apply to
    this: This event
```

The errors of the edit, in `activerecord.errors.models.planner/item.attributes`:

```yaml
# config/locales/planner/en.yml (merge into activerecord.errors.models.planner/item.attributes)
base:
  stale_series: Someone changed this series while you were editing. Reload the page and try again.
day:
  not_after_previous: must come after %{date}, the last day of the earlier part
  taken: is already taken by another event of the series
```

The message of a last day that is too early for "this and following events", in `activemodel.errors.models.repeat.attributes.until_on`:

```yaml
# config/locales/planner/en.yml (merge into activemodel.errors.models.repeat.attributes.until_on)
before_occurrence: must not be before this event. To end the whole series earlier, choose All events
```

And the message of the repeat fields, in `activemodel.errors.models.repeat.attributes.frequency`:

```yaml
# config/locales/planner/en.yml (merge into activemodel.errors.models.repeat.attributes.frequency)
needs_scope: "can only change for several events: choose This and following events or All events"
```

Copy the Italian twins and normalize.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Open the agenda at the series of step 10 and press an occurrence two weeks ahead.

Press **Edit event**: the form has the rule of its series, switched off because "Apply to" has "This event" chosen.

Change the notes and save: only that event changed, and the others have the old notes.

Edit it again, change the **Day** to the next day and the times to 19:30 to 20:00, and save: only that event moved, and the rule and the weekdays of the series are as they were.

Edit another, change the title, choose "This and following events": the repeat fields are on, and that event and every later one have the new title, and earlier ones have the old.

Edit one more, choose "This and following events" and change its **Day** to a later day of the same week: the ticked weekdays do not change. Save: the events before that one are as they were, the days in between have no event, and from the new day on the series is on the days of its rule.

Choose "All events": the **Day** is switched off.

Edit an occurrence, choose "All events" and set "Ends" to "On a date", with a date before that occurrence and after the first day of the series: it saves, and that occurrence stays as an event of its own. With "This and following events" the same date is refused, and the message says to choose "All events".

Commit: `Edit this, following or all events of a series`.

## 12. Delete this, following, past or all

The delete confirmation of an occurrence asks the same question as the edit form, with a fourth answer: **this event**, **this and following events**, **this and past events**, or **all events**. Nothing is destroyed: events and series go to the trash, and the date of a deleted occurrence is skipped for good.

Start with the tests.

Copy [`test/models/planner/recurrence/delete_test.rb`](../files/12-recurrence/test/models/planner/recurrence/delete_test.rb).

Per scope:

"this event" skips the date for good, so an unsaved occurrence is not drawn again, trashes the row if there is one, keeps the date skipped when the row is purged, brings the date back when the row is restored, and skips a date once however many times it is asked.

"Following" ends the series the day before and trashes the rows from there on, with the later parts of the chain whole, and trashes the series itself when nothing would be left. "Past" starts the series the day after, trashes the earlier rows, finds the next date of a rule that gives one rarely, instead of trashing the whole series, and trashes the earlier parts of the chain.

"All" trashes every part and every row with one moment, leaving what was trashed before. And a series changed meanwhile is said in words, and a scope it does not know raises.

In `test/models/planner/recurrence/edit_test.rb`, put back the example left out in step 11, "does not restart a count, nor detach the events a delete of the past trashed, when the first one left is edited".

In `test/controllers/planner/series_scopes_test.rb`, put back the block `describe "deleting"`: the confirmation offers the four scopes with "this event" chosen, with ids of their own; an unsaved occurrence's date is skipped by default and no event is saved; the row of an event is trashed also through its own address; "following" and "past" cut the series and say so; "all" moves the series to the trash and says so; a junk scope is "this event"; the dialog closes and the page behind refreshes; another user's series and a date the rule does not give are 404.

In `test/system/planner/recurrence_test.rb`, put back the example "removes this and the following events from the delete confirmation, which asks which ones".

Run them. They fail.

The route. In `config/routes.rb`, the occurrences also take a delete:

```ruby
# config/routes.rb (in resources :occurrences, replace the only: option)
resources :occurrences, only: %i[show edit update destroy], param: :on do
```

`Planner::Recurrence::Delete` is the counterpart of `Edit`: a plain object that takes the series, the occurrence and the scope.

```ruby
# app/models/planner/recurrence/delete.rb
# Removes events of a series, the scope saying which: this one, this and the
# following ones, this and the earlier ones, all.
#
# Nothing is destroyed. Events and series go to the trash, and a date that is
# skipped stays skipped.
#
# - This one: its date is skipped for good (so its unsaved occurrence does not
#   come back, even when its event is purged later), and its event, if it has
#   one, goes to the trash.
# - Following and past cut the series (`ends_on`, `from_on`) and trash the
#   events made from the cut part. They also take the whole parts of the chain
#   beyond the cut. The cut itself stays: a series cannot be un-cut from the
#   trash.
# - A series with nothing left after a cut is trashed instead of being left
#   empty.
# - Everything trashed by one action shares one moment (`deleted_at`), which is
#   how the trash groups it and how a restore finds what went together. What had
#   been trashed earlier keeps its own.
class Planner::Recurrence::Delete
  SCOPES = Planner::Recurrence::ScopeChoice::DELETE

  def initialize(series:, item:, scope:)
    raise ArgumentError, "unknown scope: #{scope}" unless SCOPES.include?(scope)

    @series = series
    @item = item
    @scope = scope
    @day = item.occurrence_on
    @moment = Time.current
  end

  # True when it removed what it should.
  #
  # Otherwise nothing changed, and the reason is in the errors of the item.
  def call
    Planner::Series.transaction { send(:"remove_#{@scope}") }
    true
  rescue ActiveRecord::StaleObjectError
    @item.errors.add(:base, :stale_series)
    false
  end

  private

  def remove_this
    Planner::SeriesExclusion.create_with(user_id: @series.user_id).find_or_create_by!(series_id: @series.id, excluded_on: @day)
    @item.trash if @item.persisted?
  end

  def remove_following
    visible_from = [@series.from_on, @series.starts_on].compact.max
    if @series.dates(visible_from..(@day - 1), skip: []).any?
      @series.update!(ends_on: @day - 1)
    else
      trash_part(@series)
    end
    trash_rows(Planner::Event.where(series_id: @series.id, occurrence_on: @day..))
    parts.select { |part| part.starts_on > @day }.each { |part| trash_part(part) }
  end

  def remove_past
    if next_date
      @series.update!(from_on: @day + 1)
    else
      trash_part(@series)
    end
    trash_rows(Planner::Event.where(series_id: @series.id, occurrence_on: ..@day))
    parts.select { |part| part.starts_on < @series.starts_on }.each { |part| trash_part(part) }
  end

  def remove_all
    parts.each { |part| trash_part(part) }
  end

  # The first date after the occurrence, looking further and further.
  #
  # A rule can give one every few decades.
  def next_date
    [1.year, 10.years, 100.years].each do |span|
      last = [@series.ends_on, @day + span].compact.min
      found = @series.dates((@day + 1)..last, skip: []).first
      return found if found
      break if @series.ends_on && last >= @series.ends_on
    end
    nil
  end

  def parts = @series.chain.reject { |part| part.trashed? || part.id == @series.id }.then { |others| (@scope == "all") ? [@series, *others] : others }

  def trash_part(part)
    Planner::Series.where(id: part.id).update_all(deleted_at: @moment)
    trash_rows(Planner::Event.where(series_id: part.id))
  end

  def trash_rows(rows) = Core::Entity.where(id: rows.select(:id), deleted_at: nil).update_all(deleted_at: @moment)
end
```

`this` is the simple one. It records the date in `planner_series_exclusions` and trashes the row, if the date has one. Because the date is in the exclusions, its unsaved occurrence is not drawn again, not even after the row is purged. Asking twice records it once.

`following` and `past` cut the series, with `ends_on` and `from_on`, and trash the rows made from the cut part; they also take, whole, the parts of the chain beyond the cut. A cut is not undone from the trash: it stays when the series is restored. If a cut would leave the series with no date at all, the series is trashed instead of being left empty. `next_date` looks for the next date of the rule a year ahead, then ten years, then a hundred, so that a rule that gives one every few decades is not taken for an empty one.

`all` trashes every part.

Everything one action trashes shares one `@moment`. That is how the trash will group what went in together, and how a restore will find it. What had been trashed earlier keeps its own moment and its place.

The events controller. After `update`, in `app/controllers/planner/events_controller.rb`:

```ruby
# app/controllers/planner/events_controller.rb (after update)
# Removes an occurrence of a series: this one, or more of them, as the scope
# says (Planner::Recurrence::Delete).
def destroy
  return super unless @item.occurrence?

  choice = Planner::Recurrence::ScopeChoice.of(params.dig(:apply, :scope),
    allowed: Planner::Recurrence::ScopeChoice::DELETE)
  if Planner::Recurrence::Delete.new(series: occurrence_series, item: @item, scope: choice.scope).call
    notice = (choice.scope == "this") ? kind_t("deleted") : t("planner.series.deleted.#{choice.scope}")
    return dialog_done(notice) if in_dialog?

    redirect_to back_path_or_default(@item), notice:, status: :see_other
  else
    render :edit, status: :unprocessable_content
  end
end
```

What part of a series we want do delete is asked in the confirmation modal.

In `app/views/planner/items/edit.html.erb`, in the form of the modal, before the submit button:

```erb
<%# app/views/planner/items/edit.html.erb (in the form of the confirmation, after the hidden field) %>
<%# What an event of a series asks before it goes: which of the series' events %>
<%= render "planner/series/scope_fields", scopes: Planner::Recurrence::ScopeChoice::DELETE, choice: Planner::Recurrence::ScopeChoice.new, kind: "delete", id: "delete-scope", namespace: "delete" if @item.occurrence? %>
```

The page has two groups of radio buttons, one in the form and one in the confirmation, with the same `apply[scope]` name. `namespace: "delete"` and the other `id` keep their element ids apart, so a label points at the right radio button.

The texts, in `config/locales/planner/en.yml`, under `planner`:

```yaml
# config/locales/planner/en.yml (merge into planner)
series:
  deleted:
    all: The series moved to the trash.
    following: This and the following events were removed.
    past: This and the earlier events were removed.
  scope:
    hints:
      delete:
        all: Every event of the series, before and after this one.
        following: This event and every later one. Earlier events are not changed.
        past: This event and every earlier one. Later events are not changed.
        this: Only this one. The others are not changed.
    past: This and past events
```

Copy the Italian twin and normalize.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Open an occurrence, press **Edit event**, then **Delete event**: the confirmation lists the four scopes with "This event" chosen.

Delete this event: it is gone from the calendar, and it does not come back on reload.

Delete "This and following events" on another: the series stops the day before.

Look in the trash page: the events that had a row are there. An unsaved occurrence has nothing to trash, so its deleted date is only skipped.

Commit: `Delete this, following, past or all events of a series`.

## 13. Series in the trash

A series that was trashed has to be one row in the trash, regardless of how many parts and events went with it, and to come back as one.

This step makes the trash, the restore and the purge know about series.

Start with the tests.

Copy [`test/models/planner/series_trashing_test.rb`](../files/12-recurrence/test/models/planner/series_trashing_test.rb).

It checks the groups, newest first and for the user only: what went to the trash together is one group, the parts of a chain trashed by one action are one, and parts trashed apart are two; the restore, which brings back the parts and the events trashed with them but not what was trashed before; and the purge, which removes the trashed events, makes the live ones plain events, and then the series and its exclusions, keeps a chain together when its first part goes, takes only what is past its time, and is done by the purge job through the manifest.

In [`test/models/planner/trash_test.rb`](../files/12-recurrence/test/models/planner/trash_test.rb), [`trashes_controller_test.rb`](../files/12-recurrence/test/controllers/planner/trashes_controller_test.rb) and [`restorations_controller_test.rb`](../files/12-recurrence/test/controllers/planner/restorations_controller_test.rb), a block each, from the copies.

A series counts as one event in the counts and in the total of the sidebar; it is listed once, above the events and on the first page, with its rule in words; the events that went with it are not listed on their own, but one trashed before is; emptying the trash empties the series too; and restoring it from the trash brings back the events that went with it.

In `test/system/planner/recurrence_test.rb`, put back the last block, `describe "the trash"`: a series is one row that restores with a click and comes back to the agenda, with accessibility in both themes and at 320 pixels.

Run the tests of the step. They fail.

The series knows its groups. In `app/models/planner/series.rb`, after `table_name`:

```ruby
# app/models/planner/series.rb (after table_name)
  # What one action sent to the trash, shown as one row of the trash page.
  #
  # It is the parts of a chain that share one `deleted_at`, the earliest first.
  TrashGroup = Data.define(:segments) do
    def first = segments.first

    def deleted_at = first.deleted_at

    # The id of the first part of the group.
    #
    # It stands for the whole group in the restore address and in the id of its
    # row: `restore_group` finds the other parts from it.
    def id = first.id
  end
```

```ruby
# app/models/planner/series.rb (after TrashGroup)
  # The trashed series of the user as groups, newest first.
  def self.trash_groups(user)
    trashed.owned_by(user).order(:starts_on, :id).to_a
      .group_by { |part| [part.chain_key, part.deleted_at] }.values
      .map { |segments| TrashGroup.new(segments) }
      .sort_by { |group| -group.deleted_at.to_f }
  end
```

A group is what one action trashed: the parts of a chain with the same `deleted_at`. The first part stands for the group with its id, which is enough to restore it.

The purge and the restore:

```ruby
# app/models/planner/series.rb (after trash_groups)
  # Takes the series away for good.
  #
  # Its events that are in the trash are deleted. The others stay as events of
  # their own, no longer part of the series. Then the series is deleted, and its
  # skipped dates with it.
  def self.purge(series)
    ids = series.pluck(:id)
    return if ids.empty?

    transaction { purge_ids(ids) }
  end

  # When the first part of a chain goes, the next remaining part becomes the
  # first: it gets no `chain_id`, and the others point to it.
  def self.purge_ids(ids)
    where(id: ids, chain_id: nil).pluck(:id).each do |root|
      head, *rest = where(chain_id: root).where.not(id: ids).order(:starts_on, :id).to_a
      next unless head

      where(id: head.id).update_all(chain_id: nil)
      where(id: rest.map(&:id)).update_all(chain_id: head.id) if rest.any?
    end
    Core::Entity.where(id: Planner::Item.where(series_id: ids).select(:id)).where.not(deleted_at: nil).delete_all
    Planner::Item.where(series_id: ids).update_all(series_id: nil, occurrence_on: nil)
    where(id: ids).delete_all
  end

  # Purges the series that sat in the trash past their time.
  def self.purge_expired(now = Time.current) = purge(purgeable(now))
```

The order of the purge matters. First the events that are in the trash go, with their entities, then the live ones leave the series and stay as events of their own, and then the series is deleted and its exclusions with it. When the first part of a chain goes, the next one takes its place as the first. It runs in a transaction.

```ruby
# app/models/planner/series.rb (after rule=)
  # Takes the whole group out of the trash: the parts of the chain that were
  # trashed by the same action, and the events trashed at that moment. An event
  # trashed earlier stays in the trash.
  def restore_group
    group = self.class.where(user_id:, deleted_at:).where("id = :key OR chain_id = :key", key: chain_key)
    self.class.transaction do
      Core::Entity.where(id: Planner::Item.where(series_id: group.select(:id)).select(:id), deleted_at:)
        .update_all(deleted_at: nil)
      group.update_all(deleted_at: nil)
    end
  end
```

Restoring brings back the parts that were trashed by the same action, and the events trashed at that moment. An event trashed earlier stays in the trash.

The purge reaches the series through the manifest: a module that keeps something in the trash outside the entities says how to purge it. In `app/models/core/module_manifest.rb`:

```ruby
# app/models/core/module_manifest.rb
# What a module tells Core about itself, so Core never edits to add a module.
Core::ModuleManifest = Data.define(:name, :navigation, :setup_steps, :trash, :linkable_kinds, :purge) do
  # trash: a Core::TrashSource, when the module keeps things in a trash.
  # linkable_kinds: Core::LinkableKind entries, one for each kind of record
  # the module lets a person link.
  # purge: a callable that takes the moment, for what the module keeps in the
  # trash outside the entities. It runs before the entities are purged.
  def initialize(name:, navigation: [], setup_steps: [], trash: nil, linkable_kinds: [], purge: nil) = super
end
```

In `app/models/core/modules.rb`, before `trash_total`:

```ruby
# app/models/core/modules.rb (before trash_total)
# What a module keeps in the trash besides the entities goes first: it may
# need the entities it takes along.
def purge_expired(now = Time.current) = all.filter_map(&:purge).each { |hook| hook.call(now) }
```

In `app/models/planner/manifest.rb`, before `trash:`:

```ruby
# app/models/planner/manifest.rb (before trash:)
purge: ->(now) { Planner::Series.purge_expired(now) },
```

And the job runs them first. `app/jobs/core/purge_trash_job.rb`:

```ruby
# app/jobs/core/purge_trash_job.rb
# Purges the trash.
#
# Hard-deletes what has sat in the trash past its time. First what a module
# keeps in the trash besides entities (the manifests' `purge` hooks), then the
# entities, and the database cascade takes the records of every module with
# them. It runs often, so a computer that sleeps at night still purges.
class Core::PurgeTrashJob < ApplicationJob
  queue_as :background

  def perform
    Core::Modules.purge_expired
    Core::Entity.purge_expired
  end
end
```

The trash page shows the series. `Planner::Trash` counts a series as one event, hides the events that went with it and lists the series above the events. The class:

```ruby
# app/models/planner/trash.rb
# What a person has in the trash.
#
# The counts for each kind, the list (all kinds or one), and emptying it.
#
# A series that was trashed is one entry of the events, whatever it holds. The
# events that went to the trash with it are not listed on their own.
class Planner::Trash
  KINDS = %w[event task todo].freeze

  # The kind a request asked for, or nil for all.
  #
  # An unknown word is not an error, just everything.
  def self.kind(value) = value.to_s.presence_in(KINDS)

  attr_reader :type

  def initialize(user, type: nil)
    @user = user
    @type = self.class.kind(type)
  end

  # How many are in the trash for each kind, zeros included.
  #
  # For example {"event" => 2, "task" => 0, "todo" => 1}.
  def counts
    @counts ||= begin
      by_type = scope.group(:type).count
      counts = KINDS.index_with { |kind| by_type.fetch(sti_name(kind), 0) }
      counts.merge("event" => counts.fetch("event") + all_series_groups.size)
    end
  end

  # How many items are in the trash, all kinds.
  #
  # Its own query on purpose: it is the sidebar's number, asked on every page,
  # so it is a plain count (joined with the entity) with no grouping. The
  # grouped count above is only for the trash pages.
  def total = @total ||= scope.count + all_series_groups.size

  # The trashed items, newest first.
  #
  # The entity comes along, so the day it was trashed needs no query for each
  # row.
  def items
    items = scope.eager_load(:entity)
      .order("core_entities.deleted_at DESC, planner_items.id DESC")
    @type ? items.where(type: sti_name(@type)) : items
  end

  # The trashed series, newest first, for the kinds that hold events.
  def series_groups = (@type.nil? || @type == "event") ? all_series_groups : []

  # Empties the trash, whichever kind is being looked at.
  #
  # Returns how many were deleted.
  def empty!
    groups = all_series_groups.size
    Planner::Series.transaction do
      Planner::Series.purge(Planner::Series.owned_by(@user).trashed)
      Core::Entity.where(id: scope.select(:id)).delete_all + groups
    end
  end

  private

  # The trashed items of the user, but not the events that went with a series
  # (trashed at its moment): the series stands for them. An event trashed on its
  # own before that is listed, and can be restored on its own.
  def scope
    Planner::Item.owned_by(@user).trashed.where(<<~SQL.squish)
      planner_items.series_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM planner_series
        WHERE planner_series.id = planner_items.series_id
        AND planner_series.deleted_at = core_entities.deleted_at)
    SQL
  end

  def all_series_groups = @all_series_groups ||= Planner::Series.trash_groups(@user)

  def sti_name(kind) = Planner::Item.sti_class_for("Planner::#{kind.camelize}").sti_name
end
```

`scope` is the trashed items without the events trashed at the moment their series was: the series stands for them. An event trashed on its own before that is listed and can be restored on its own. A series is not a row of `planner_items`, so it cannot be paginated with the events in SQL; the trash is small and the series are shown above the events, on the first page.

The helpers and the page. In `app/helpers/planner/trash_helper.rb`, before `trashed_row`:

```ruby
# app/helpers/planner/trash_helper.rb (before trashed_row)
  # A trashed series is one row, however many parts and events it holds.
  def trashed_series_row(group, type:)
    {
      id: "trashed_series_#{group.id}",
      detail: safe_join([
        t("planner.trash.kinds.series", count: 1),
        t("planner.trashes.show.trashed_on_html", date: format_date(group.deleted_at.in_time_zone.to_date))
      ], " · "),
      actions: restore_series_button(group, type:)
    }
  end

  # "Series: Gym (every 2 weeks on Mon)"
  def trashed_series_title(group)
    t("planner.trashes.show.series_title", title: group.first.title, rule: group.first.rule.summary.downcase_first)
  end

  def restore_series_button(group, type:)
    form_with(url: planner_series_restoration_path(group.id), method: :patch) do
      safe_join([
        (hidden_field_tag(:type, type, id: nil) if type),
        render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary, size: :sm)) do
          safe_join([t("planner.trashes.show.restore"), tag.span(" #{group.first.title}", class: "sr-only")])
        end
      ].compact)
    end
  end
```

In `app/views/planner/trashes/show.html.erb`, in the list, before the loop of the items:

```erb
<%# app/views/planner/trashes/show.html.erb (in the list, before @items.each) %>
<% @trash.series_groups.each do |group| %>
  <% list.with_row(**trashed_series_row(group, type: @trash.type)) { trashed_series_title(group) } %>
<% end if @pagy.page == 1 %>
```

The restoration. In `config/routes.rb`, the series get their own:

```ruby
# config/routes.rb (in resources :series, after resources :occurrences)
resource :restoration, only: :update
```

And the controller serves both addresses:

```ruby
# app/controllers/planner/restorations_controller.rb
# Takes an item, or a whole series, out of the trash.
#
# What comes out is exactly as it was.
class Planner::RestorationsController < ApplicationController
  def update
    title = request.path_parameters.key?(:series_id) ? restore_series : restore_item
    redirect_to planner_trash_path(type: Planner::Trash.kind(params[:type])),
      notice: t(".restored", title:),
      status: :see_other
  end

  private

  def restore_item
    item = Planner::Item.owned_by(Current.user).trashed.includes(:entity)
      .find(request.path_parameters[:item_id])
    item.restore
    item.title
  end

  # With what went to the trash together with it.
  def restore_series
    series = Planner::Series.owned_by(Current.user).trashed.find(request.path_parameters[:series_id])
    series.restore_group
    series.title
  end
end
```

The texts, in `config/locales/planner/en.yml`:

```yaml
# config/locales/planner/en.yml (merge into planner.trash.kinds)
series:
  one: Series
  other: Series
```

```yaml
# config/locales/planner/en.yml (merge into planner.trashes.show)
series_title: "Series: %{title} (%{rule})"
```

Copy the Italian twins and normalize.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Delete a whole series ("All events").

The sidebar's count of the trash goes up by one, and the trash page has one row, "Series: Piano practice (every day)", with "Restore". Press it: the series is back in the calendar and the agenda with its events as they were, and the row is gone.

Delete it again and press "Empty trash": nothing of it remains.

Commit: `Series in the trash`.

## 14. Demo recurring events

From here on there is a lot to try by hand, and making a series for each case takes time and gets confusing: which one was split, which one was deleted?

This step gives the demo user a few series that are always the same, so you can try an edit or a delete on one and start again with `bin/rails db:seed`.

The seeds already delete the demo user's items and make them again on every run. Series are not items, so they need their own line. In `db/seeds.rb`, right after the line that deletes the items:

```ruby
# db/seeds.rb (after Planner::Item.owned_by(demo_user).destroy_all)
# Series are not items. Their events are already gone, so this only removes the series.
Planner::Series.purge(Planner::Series.owned_by(demo_user))
```

`Planner::Series.purge` is the one of step 13. It also removes the skipped dates of the series.

At the end of the file, add the series:

```ruby
# db/seeds.rb (at the end)
# Events that repeat, one of each kind of rule. The first days are relative to today, like the events above.
zone = Core::EffectivePreferences.new(user: demo_user).time_zone
today = Date.current
monday = today.beginning_of_week
rule = Planner::Recurrence::Rule

# The second Tuesday of last month, the day the book club rule starts from.
last_month = today.prev_month.beginning_of_month
second_tuesday = last_month + ((2 - last_month.wday) % 7) + 7

[
  {title: "Piano practice", starts_on: today - 7, rule: rule.new(frequency: "daily"), times: ["20:00", 30], tracks_done: true},
  {title: "Team standup", starts_on: monday - 14, rule: rule.new(frequency: "weekly", weekdays: %w[MO WE FR]), times: ["09:00", 15]},
  {title: "Language course", starts_on: monday - 13, rule: rule.new(frequency: "weekly", weekdays: %w[TU], count: 8), times: ["18:30", 90]},
  {title: "Book club", starts_on: second_tuesday, rule: rule.new(frequency: "monthly", nth_weekday: "2TU"), times: ["19:00", 120]},
  {title: "Monthly report", starts_on: Date.new(today.year - 1, 12, 31), rule: rule.new(frequency: "monthly", month_day: 31)},
  {title: "Mom's birthday", starts_on: (today + 20).prev_year, rule: rule.for_anchor((today + 20).prev_year, frequency: "yearly")},
  {title: "Spanish lessons", starts_on: monday - 4, rule: rule.new(frequency: "weekly", weekdays: %w[TH]), times: ["17:00", 60], trashed: 2.days}
].each do |attrs|
  series = Planner::Series.create!(user: demo_user, time_zone: zone, title: attrs[:title], starts_on: attrs[:starts_on],
    rule: attrs[:rule], tracks_done: attrs.fetch(:tracks_done, 0)) do |record|
    record.start_time, record.duration_minutes = attrs[:times] if attrs[:times]
  end
  next unless attrs[:trashed]

  Planner::Recurrence::Delete.new(series:, item: series.occurrence(series.starts_on), scope: "all").call
  series.reload.update_columns(deleted_at: Time.current - attrs[:trashed])
end

# The states worth trying, all on the practice: one occurrence done, one with notes of its own, one skipped.
piano = Planner::Series.owned_by(demo_user).find_by!(title: "Piano practice")
yesterday = piano.materialize(today - 1)
yesterday.mark_done(true)
yesterday.save!
piano.materialize(today + 1).update!(notes: "Scales first.")
Planner::Recurrence::Delete.new(series: piano, item: piano.occurrence(today + 2), scope: "this").call
```

What each series is for:

- **Piano practice** repeats every day and tracks done. Yesterday's is a saved event and done, tomorrow's is a saved event with notes of its own, and the day after tomorrow is skipped. Edit the title with "this and following" from today: tomorrow's event gets the new title and keeps its notes, because an edit changes a saved event only for what the form changed. Delete "all" on it and you have the series in the trash.
- **Team standup** repeats every week on Monday, Wednesday and Friday. Good for "this and following" with a new time, and for "all" with a new rule.
- **Language course** ends after eight times. Split it with "this and following" and the count is shared out between the two parts.
- **Book club** is the second Tuesday of each month, and **Monthly report** is the 31st, which the months without a 31st skip.
- **Mom's birthday** repeats every year, and its date is in the next twenty days.
- **Spanish lessons** is already in the trash, since two days ago, to try the restore without deleting anything first.

The series is created, and then trashed through the same `Delete` the delete confirmation uses: that way the seeds cannot drift from what the app does. `update_columns` makes it older, as the trashed items of chapter 9 are. It runs on the series reloaded: `Delete` changes the row of the series, `lock_version` included, and `update_columns` updates only the row whose `lock_version` matches the one in memory. Without the reload it would update nothing and raise no error.

Tests. In `test/seeds_test.rb`, the example "creates demo events for the demo user only, one set however often it runs" counts the events of the demo user. The piano practice has two saved events now, which are not demo events of the list. Change the line that counts them:

```ruby
# test/seeds_test.rb (in "creates demo events for the demo user only, one set however often it runs")
_(Planner::Event.owned_by(demo).kept.where(series_id: nil).count).must_equal 8
```

And add the example for the series, after it:

```ruby
# test/seeds_test.rb (after "creates demo events for the demo user only, one set however often it runs")
it "gives the demo user events that repeat, in the states worth trying, one set however often it runs" do
  load_seed_as_development
  load_seed_as_development
  demo = User.find_by!(email_address: "demo-user@example.com")
  series = Planner::Series.owned_by(demo)
  _(series.kept.count).must_equal 6
  _(series.trashed.map(&:title)).must_equal ["Spanish lessons"]
  piano = series.kept.find_by!(title: "Piano practice")
  _(piano.events.order(:occurrence_on).map(&:occurrence_on)).must_equal [Date.current - 1, Date.current + 1]
  _(piano.events.find_by!(occurrence_on: Date.current - 1)).must_be :done?
  _(Planner::SeriesExclusion.where(series_id: piano.id).pluck(:excluded_on)).must_equal [Date.current + 2]
end
```

Run `bin/rails test test/seeds_test.rb`. Then run `bin/rails db:seed` twice. The second run leaves the same series, with their dates around the day it ran.

Open the agenda for the month and find the series: the practice every day but the skipped one, the standup on its three days, and so on. Open the trash: "Series: Spanish lessons (every week on Thu)" is there with its "Restore" button. Restore it, delete it with "All events" and restore it again, to see the whole round trip.

Optionally, run `bin/ci`.

Commit: `Add demo events that repeat to the seeds`.

## 15. Final checks

Run `bin/ci`, then do what the tests cannot.

The checks use the series of step 14: run `bin/rails db:seed`, sign in as `demo-user@example.com` and, whenever the data is a mess, run it again. Only the first group makes new series, from the form. The checks go from making a series to seeing it, using it, changing it, deleting it and bringing it back, so do them in this order.

**Making a series**

- Open the form of a new event. Under "Repeat" choose each frequency in turn: the fields change with it and only the ones in use show. The sentence under them says the rule in words, and changes as you type.
- Choose "Weekly" and change the **Day** to a Thursday: only Thursday is ticked. Tick another weekday by hand and change the Day again: your ticks stay.
- Make a weekly event with two weekdays and an end "After a number of times", then another with an end date. Both are in the calendar, on the days the rule says, and stop where it says.
- Make a monthly event on the 31st: the months with no 31st have no event. Make another on "the same weekday of the month", such as the 2nd Tuesday.
- Tick "Show a done checkbox", choose "Daily" and set the **Day** two years back: the error summary lists the day, linked to its field.

**Seeing a series**

- Look at the month, the week and the day of the calendar, and at the agenda. Each occurrence of the new series and of the seeded ones is there, with the "Repeats" icon. "Team standup" is on Mondays, Wednesdays and Fridays, and "Piano practice" is on every day but the day after tomorrow, which was skipped.
- Look at the entries at their narrowest, with a title of 255 characters: nothing makes the page scroll sideways.

**Using an occurrence**

- Open an occurrence in the dialog: the details, and the Links heading with the sentence and "Add link". On a series you just made, `Planner::Event.where(series_id: Planner::Series.last.id).count` in the console is 0 until you press a button.
- Tick an occurrence of "Piano practice" that has not been touched, in the agenda: the event is saved and done, and the other days are not saved.
- Abandon another from its dialog. Link a third: the page shows the Links section and the pin appears on its entry in the agenda.

**Changing a series**

- Open an occurrence of "Team standup" and press **Edit event**. "Apply to" has "This event" chosen and the repeat fields are switched off. Change the **Day** to the next day and the times to 19:30 to 20:00, and save: only that event moved, and the weekdays and the rule of the series are as they were.
- Edit another occurrence of the standup, choose "This and following events" and change the time. Earlier occurrences keep the old time.
- Edit one more, choose "This and following events" and change its **Day** to the next day. The ticked weekdays do not change. Save: the moved event stays on its new day, and the series goes on from there on its own days.
- On an occurrence of "Language course" (it is on Tuesdays), choose "This and following events", untick Tuesday and tick Wednesday. Save: the course stays on Tuesdays up to the occurrence before, and from this one on it is on Wednesdays.
- Choose "All events": the **Day** is switched off. Set "Ends" to "On a date", with a date before this occurrence and after the first day of the course. It saves, and this occurrence stays as an event of its own. With "This and following events" the same date is refused, and the message says to choose "All events".
- Open the occurrence of "Piano practice" for tomorrow (it has notes) and change the title with "This and following events". Tomorrow's event has the new title and keeps its notes, and the days before keep the old title.
- Open an earlier occurrence of the practice, choose "All events" and change the interval of the rule: the two parts become one series again, with the title of the occurrence you edited.

**Deleting from a series**

Run `bin/rails db:seed` again first. Press **Edit event** and then **Delete event** on an occurrence, choose the scope and look at the calendar after each one.

- "This event" on an occurrence of "Piano practice" that was not touched: it is gone, and it does not come back after a reload.
- "This and following events" on an occurrence of "Team standup" two weeks ahead: the standup stops the day before, and nothing is left from then on.
- "This and past events" on an occurrence of "Language course": the course starts the day after, and the earlier days are gone.
- "All events" on any occurrence of "Piano practice": the series is gone from the calendar and the agenda.

**The trash**

- Open the trash. "Piano practice" is one row, "Series: Piano practice (every day)", however many events went with it, with "Spanish lessons" next to it. An event that had been saved and was trashed by one of the other deletes is a row of its own.
- Restore "Piano practice": its events are back as they were, the done one of yesterday included. Delete it again with "All events" and empty the trash: nothing of the series is left.

**Keyboard, size and tools**

- Use only the keyboard on the new event form and on the edit form of an occurrence: the select, the fields that show and hide, the weekdays, the scopes. Every stop has a visible outline.
- Look at the repeat fields at 320 pixels in both themes, and with the text enlarged to 200% in the browser: nothing is cut off.
- Open Lookbook: the entry (`repeating`, `repeating_compact`, `all_statuses`), the entry strip (`widths`, `options`), the choice (`radio_group`, `check_boxes`), the links placeholder (`unsaved_occurrence`).
- Open the browser's console on the new event form, the agenda and the trash: no Content Security Policy errors.

What these tests and this list cannot say is how a screen reader announces the sentence under the repeat fields as it changes, the groups of scopes and the "Repeats" chip. Try it with one if you can. Touch devices and browsers other than the one the system tests use are also still to be tried.

## Checkpoint

Where you are: [`files/12-recurrence/`](../files/12-recurrence/) holds the 82 files of this chapter.

`bin/ci` passes.

An event can repeat daily, weekly, monthly or yearly, with an interval and an end.

Its occurrences are in the calendar and the agenda without being stored, with a loop icon in the status strip, and each is saved only when a user ticks, abandons, edits or links it.

An edit or a delete says which occurrences it is about, and a series goes to the trash, comes back and is purged as one.

Next: [Chapter 13](13-extra-views.md) adds the extra views.
