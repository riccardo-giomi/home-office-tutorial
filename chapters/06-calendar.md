# 6 - Calendar

This chapter turns the list of events into a calendar.

A signed-in user sees their events as a month, a week or a day, and as an agenda: the same events as plain lists. They move between periods with links, open an event in a dialog on top of the page they are looking at, and tick the done checkbox in place.

The chapter builds the calendar from small, generic parts first: a time period, a way to place overlapping entries side by side, and the components that draw them. Then it builds the two pages that use them, which replace the table of chapter 5.

At the end, "Calendar" and "Agenda" are in the sidebar under a "Planner" title, and "Events" is gone.

## What you will have at the end

- `Planner::Calendar::Period`: a view (month, week or day) and a date, turned into the dates they cover. A hand-edited address never raises an error.
- `Core::ColumnPacking`: puts entries that overlap in time into side-by-side columns.
- Generic components in `Core::UI`: `EntryComponent`, `PeriodNavComponent`, `MonthGridComponent`, `TimeGridComponent`, `AgendaListComponent` and `FrameDialogComponent`. None of them knows what an event is.
- `Planner::BackLocation`: remembers which calendar or agenda page a visit began on, and accepts nothing else.
- `/planner/calendar` and `/planner/agenda`, each with a month, a week and a day, a done checkbox that saves in place, and a line that marks the current time.
- Event pages (show, new, edit) that open in a dialog over the calendar or the agenda, and still work as full pages.
- Demo events that overlap today, to try the week.
- Tests for all of it, including accessibility checks in both themes and a check at 320 pixels.

## The files for this chapter

Every file this chapter adds or changes is in [`files/06-calendar/`](../files/06-calendar/), at the same path it has in the application: 82 files. The text shows the parts that teach something and links the locale files and most tests. When in doubt, compare your file with the copy there.

Several files grow over two or three steps, such as the event views, the controllers and the calendar helper. The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter.

One file is deleted: `app/views/planner/events/index.html.erb`, in step 9. The directory lists it in [`REMOVED.md`](../files/06-calendar/REMOVED.md).

---

## 1. The time period

The calendar page shows a month, a week or a day around a date. Both come from the address, `?view=week&date=2026-10-07`, and an address can say anything. Something has to turn that into dates, once, in one place.

That is `Planner::Calendar::Period`: a plain Ruby object, with no Active Record behind it, built from the view, the date, the user's first day of the week and today's date. It answers the questions the page and its navigation ask: which dates does the period cover, which period comes before and after it, and what are the parameters of a link to it.

Start with the tests. Copy [`test/models/planner/calendar/period_test.rb`](../files/06-calendar/test/models/planner/calendar/period_test.rb). A few of the examples:

```ruby
# test/models/planner/calendar/period_test.rb (some of the examples)
it "falls back to today and the month for junk or out-of-bounds input" do
  ["junk", "0000-01-01", "2300-01-01", "2026-02-30", ""].each do |date|
    _(period(date:).date).must_equal today
  end
  _(period(view: "banana").view).must_equal :month
  _(period(date: "2026-03-15").date).must_equal Date.new(2026, 3, 15)
end

it "draws the month in whole weeks starting on the first weekday" do
  _(period(first_weekday: 0).grid_range).must_equal Date.new(2026, 9, 27)..Date.new(2026, 10, 31)
  _(period(first_weekday: 1).grid_range).must_equal Date.new(2026, 9, 28)..Date.new(2026, 11, 1)
end

it "needs only four rows for a February of 28 days starting on the first weekday" do
  feb = period(date: "2027-02-10", first_weekday: 1)
  _(feb.grid_range.count).must_equal 28
end
```

The first example is a promise: nothing in the address makes the page fail. The other two are the cases a calendar gets wrong: a month drawn in whole weeks, which starts on a Sunday for one user and on a Monday for another, and a February that fits exactly in four rows.

The file also covers the weeks for three first days of the week, the day view, moving across a year and onto a shorter month (January 31 plus one month is February 28), and the round trip through `to_params`.

Run it with `bin/rails test test/models/planner/calendar/period_test.rb`. It fails: `uninitialized constant Planner::Calendar`.

Create the class:

```ruby
# app/models/planner/calendar/period.rb
# What the calendar page shows: a view and a date, turned into the dates it covers.
# Anything unreadable falls back to today and the month, so a hand-edited URL never errors.
class Planner::Calendar::Period
  VIEWS = %i[month week day].freeze
  WEEKDAYS = %i[sunday monday tuesday wednesday thursday friday saturday].freeze
  BOUNDS = Date.new(1900, 1, 1)..Date.new(2200, 12, 31)

  attr_reader :view, :date, :first_weekday

  def initialize(view:, date:, first_weekday:, today:)
    @view = VIEWS.find { |candidate| candidate.to_s == view.to_s } || :month
    @date = parse(date) || today
    @first_weekday = first_weekday
    freeze
  end

  def range
    case view
    when :week then week_range
    when :day then date..date
    else date.beginning_of_month..date.end_of_month
    end
  end

  # The month grid is drawn in whole weeks; the other views cover exactly their range
  def grid_range
    return range unless view == :month

    range.first.beginning_of_week(weekday)..range.last.end_of_week(weekday)
  end

  def days_of_week = week_range.to_a

  def previous = shifted(-1)

  def next = shifted(1)

  def with_view(new_view) = self.class.new(view: new_view, date:, first_weekday:, today: date)

  def to_params = {view: view.to_s, date: date.iso8601}

  private

  def weekday = WEEKDAYS.fetch(first_weekday)

  def week_range = date.beginning_of_week(weekday)..date.end_of_week(weekday)

  def shifted(step)
    moved = case view
    when :week then date + (7 * step)
    when :day then date + step
    else date.advance(months: step)
    end
    self.class.new(view:, date: moved, first_weekday:, today: date)
  end

  def parse(value)
    parsed = Date.iso8601(value.to_s)
    parsed if BOUNDS.cover?(parsed)
  rescue Date::Error
    nil
  end
end
```

- `view` may be a string, a symbol, `nil` or even an array from `?view[]=x`: `to_s` and a lookup in `VIEWS` turn all of them into a known view, or into the month.
- `parse` accepts only ISO dates between 1900 and 2200. `Date.iso8601` raises `Date::Error` for `"junk"` and for `"2026-02-30"`, and the bounds keep a year `0000` or `9999` away from the grids. Both end in today's date.
- `range` is what the period is about. `grid_range` is what the month grid draws: the whole weeks that contain the month, starting on the user's first day of the week. The week and the day draw exactly their range.
- `first_weekday` is a number, 0 for Sunday, as the preferences of chapter 4 store it. `WEEKDAYS` turns it into the symbol that `beginning_of_week` wants.
- `previous` and `next` return another `Period` of the same view: a month, a week or a day earlier or later. `advance(months:)` stays inside the target month.
- The object freezes itself, so a period can be shared safely by the page, the navigation and the grids.

Run the test again. It passes.

Optionally, run `bin/ci`. It passes.

Commit: `Add the calendar period`.

## 2. Column packing

Two events at the same time cannot be drawn on top of each other. A week view puts them side by side, each one in a column of the day. Deciding which column is the job of a small algorithm, and it does not depend on events at all: it only needs to know when each entry starts and ends. For that reason it lives in `Core`, next to the generic components that use it, and not in the planner.

The rules:

- An entry covers the span from its start to its end, in minutes from midnight. An entry shorter than 30 minutes is drawn 30 minutes tall, so it stays readable and clickable, and it is packed as drawn.
- Two entries that overlap in time need different columns. Two that only touch (one ends at 10:00 as the next starts) do not overlap and can share a column.
- A _cluster_ is a run of entries that overlap one another in a chain. All entries of a cluster share the same number of columns, so they are equally wide.
- A day has room for four columns. An entry that would need a fifth does not fit: it comes back separately, as _overflow_, for the page to link to.

This is a classic problem with a name, _interval graph coloring_: each entry is an interval, two intervals that overlap cannot have the same color, and a column is a color. Sorting by start and taking the first free color, as the code below does, is known to use as few colors as possible.

Tests first. Copy [`test/models/core/column_packing_test.rb`](../files/06-calendar/test/models/core/column_packing_test.rb). The first example is the one to read:

```ruby
# test/models/core/column_packing_test.rb (the first example)
it "shares columns inside a cluster and reuses freed ones" do
  result = pack([:a, 540, 600], [:b, 570, 630], [:c, 600, 660], [:d, 700, 720], [:e, 540, 545])
  # e is drawn 30 minutes (540-570), so b (570) can reuse its column
  _(layout(result)).must_equal [[:a, 0, 2], [:e, 1, 2], [:b, 1, 2], [:c, 0, 2], [:d, 0, 1]]
end
```

Each triple in the result is the entry, its column (counted from 0) and the number of columns of its cluster. The entry `d` is alone in its cluster, so it has one column and fills the day.

The other examples check three simultaneous entries, entries that only touch, the 30-minute minimum, ties (the longer entry starts first, then the input order), the fifth entry, and no entries at all.

Run it. It fails with `uninitialized constant Core::ColumnPacking`.

```ruby
# app/models/core/column_packing.rb
# Puts overlapping entries side by side: sorted by start, each entry takes the first column
# that is free (the greedy answer to interval graph coloring). A cluster is a run of entries that
# overlap one another in a chain, and shares one column count. Entries are drawn at least
# MIN_MINUTES tall, and packed as drawn.
module Core::ColumnPacking
  MIN_MINUTES = 30
  MAX_COLUMNS = 4

  Placement = Struct.new(:entry, :from, :to, :column, :columns, :cluster)
  Result = Struct.new(:placements, :overflow)
  Cluster = Struct.new(:members, :latest_end)

  def self.call(entries)
    placements = entries.each_with_index
      .map { |entry, index| [Placement.new(entry, entry.from, [entry.to, entry.from + MIN_MINUTES].max), index] }
      .sort_by { |placement, index| [placement.from, -placement.to, index] }
      .map(&:first)

    overflow = []
    placed = clusters(placements).flat_map.with_index { |cluster, number| place(cluster, number, overflow) }
    Result.new(placed, overflow.sort_by { |entry| [entry.from, entry.to] })
  end

  def self.clusters(placements)
    placements.each_with_object([]) do |placement, clusters|
      if clusters.any? && placement.from < clusters.last.latest_end
        clusters.last.members << placement
        clusters.last.latest_end = [clusters.last.latest_end, placement.to].max
      else
        clusters << Cluster.new([placement], placement.to)
      end
    end.map(&:members)
  end

  def self.place(cluster, number, overflow)
    ends = []
    kept = cluster.filter_map do |placement|
      column = ends.index { |ended| ended <= placement.from } || ends.size
      if column >= MAX_COLUMNS
        overflow << placement.entry
        next
      end
      ends[column] = placement.to
      placement.column = column
      placement.cluster = number
      placement
    end
    kept.each { |placement| placement.columns = ends.size }
  end

  private_class_method :clusters, :place
end
```

- `call` takes any objects that answer `from` and `to`, and returns a `Result`: the `placements` in order of start, and the `overflow` entries.
- The sort puts earlier starts first, and at the same start the longer entry first, so a long entry takes the first column and the short ones stack beside it. The index is the last key, so equal entries keep the order they came in.
- `clusters` walks the sorted entries. An entry whose start is before the latest end of the current cluster joins it (`from < latest_end`: an entry that starts exactly when another ends does not). Otherwise it starts a new cluster.
- `place` assigns the columns. For each entry it looks for the first column whose previous entry has ended (`ends` holds the end of the last entry of each column), or opens the next one. Past `MAX_COLUMNS` it sets the entry aside. At the end every placed entry of the cluster learns how many columns the cluster has.
- The module is not an Active Record model, although it lives in `app/models`: that directory is where Rails autoloads classes that are not controllers, helpers or views. `clusters` and `place` are private class methods, because the module is used only through `call`.

Run the test. It passes.

Optionally, run `bin/ci`. It passes.

Commit: `Add column packing for overlapping entries`.

## 3. The entry

An _entry_ is one line of the calendar: an optional checkbox, the time range and the title as a link. The month, the week and the agenda all draw entries, so the entry is a component of its own.

The component does not take an event. It takes the plain values an entry needs, so a task can use it in chapter 7 with no change. The pages will build one hash of values per event, and the grids will pass it to the component.

Start with the tests. Copy [`test/components/core/ui/entry_component_test.rb`](../files/06-calendar/test/components/core/ui/entry_component_test.rb). It checks that:

- a timed entry shows its range in its own zone, next to the title link,
- an entry without times says "All day",
- a done entry is struck through, with a hidden "Done", and an open one is not marked,
- the check slot is drawn before the title,
- a compact entry puts the title before the time,
- a long unbroken title wraps instead of overflowing.

Then the helper. The component formats times with `format_time` from chapter 4. A component preview is rendered by Lookbook outside of any request, and has no `effective_preferences`, but the helper already falls back to the locale's defaults (step 7 of chapter 4), so there is nothing to change.

The helper test of chapter 4 gets two examples: one for a time in a given zone, and one that formats a date as plain text. Copy [`test/helpers/core/date_time_helper_test.rb`](../files/06-calendar/test/helpers/core/date_time_helper_test.rb) over yours, and delete the example `formats a date as plain text, for titles, in the user's date format`: the helper it tests is added in step 9.

Run the component test: it fails, because the component does not exist.

```ruby
# app/components/core/ui/entry_component.rb
# One dated entry (an event or a task): optional check, time range, title link.
# The done look is a struck-through title plus a hidden "Done", never color alone.
class Core::UI::EntryComponent < ApplicationComponent
  renders_one :check

  def initialize(title:, href:, starts_at: nil, ends_at: nil, time_zone: nil, done: false, compact: false, link_data: {})
    @title = title
    @href = href
    @starts_at = starts_at
    @ends_at = ends_at
    @time_zone = time_zone
    @done = done
    @compact = compact
    @link_data = link_data
  end

  def call
    # The text block wants at least 4rem (basis-16). When the card is too narrow for the checkbox and 4rem of
    # text side by side, the text moves to the line below the checkbox instead of being squeezed
    tag.div(class: "flex flex-wrap items-start gap-x-2 min-w-0") do
      safe_join([check, tag.div(time_and_title, class: "min-w-0 grow basis-16")].compact)
    end
  end

  private

  def time_and_title
    time = tag.span(time_text, class: ["block text-base-content/80", (@compact ? "text-xs" : "text-sm")])
    # Compact: inside a short card the title matters more than the time, so the time is what gets clipped
    safe_join(@compact ? [title_link, time] : [time, title_link])
  end

  def time_text
    return t("core.ui.entry.all_day") unless @starts_at

    safe_join([helpers.format_time(@starts_at, zone: @time_zone), "–", helpers.format_time(@ends_at, zone: @time_zone)])
  end

  def title_link
    label = @done ? safe_join([tag.s(@title), tag.span(" #{t("core.ui.entry.done")}", class: "sr-only")]) : @title
    link_to(label, @href, class: ["link inline-flex items-center min-h-6 wrap-anywhere", ("opacity-70" if @done)], data: @link_data)
  end
end
```

- `renders_one :check` is a ViewComponent _slot_: the page puts the checkbox form in it, and the component draws it before the text. The component knows nothing about forms.
- The time is shown in the zone of the entry (`zone: @time_zone`), as in chapter 5: the viewer may live elsewhere.
- A done entry shows its title struck through (`<s>`), a little paler, and a word "Done" for screen readers. The state is never shown by color alone.
- The strike-through is the HTML element `<s>` (`tag.s` in Rails, which makes any element by name), not the CSS `line-through`. `<s>` means that the text is no longer relevant, so the meaning is in the markup and not only in how it looks. Most screen readers do not announce it, which is why the hidden word "Done" is there as well.
- The wrapper is `flex-wrap` and the text asks for at least 4rem (`basis-16`). In a card too narrow for the checkbox and the text side by side, the text drops below the checkbox and keeps a usable width, instead of being squeezed into a few pixels.
- `compact` is for cards that are short: in the week, and in any view for an entry under 45 minutes (the time grid decides, in step 6). There the title comes first and the time is what gets clipped.
- `link_data` adds data attributes to the title link. The dialog of step 10 uses it.

The texts. Merge these keys into `config/locales/core/en.yml`, inside `core: ui:`:

```yaml
entry:
  all_day: All day
  done: Done
```

Copy the Italian twins from [`config/locales/core/it.yml`](../files/06-calendar/config/locales/core/it.yml) into your own, and run `bundle exec i18n-tasks normalize`. The same goes for the keys of steps 4, 5 and 6: this chapter's `core/en.yml` and `core/it.yml` have them all.

Now the preview, which Lookbook shows and the browser tests check in both themes. Copy [`test/components/previews/core/ui/entry_component_preview.rb`](../files/06-calendar/test/components/previews/core/ui/entry_component_preview.rb). It has five examples: timed, all day, done, with a checkbox, and a very long title.

Run `bin/rails test` and `bin/rails test:system`. Then start the server, open Lookbook at `/lookbook` and look at each example, in the light and the dark theme.

Optionally, run `bin/ci`. It passes.

Commit: `Add the entry component`.

## 4. The time period navigation

A calendar page needs a way to move: to the previous time period, to today, to the next time period, and to switch between month, week and day views. `Core::UI::PeriodNavComponent` draws them and knows nothing about calendars: it gets labels and addresses.

Tests first. Copy [`test/components/core/ui/period_nav_component_test.rb`](../files/06-calendar/test/components/core/ui/period_nav_component_test.rb). Some of what it checks:

- It is a `nav` with a label, and "previous", "today" and "next" links.
- It does not print the period, because the page title already says it.
- Exactly one view is marked current, with a check as well as `aria-current`.
- The current view is the one solid button, and the views are separate buttons, not a joined group.

The navigation uses two icons that the icon component does not have yet.

Add them to `PATHS` in `app/components/core/ui/icon_component.rb`, above its last entry. Every line of `PATHS` but the last ends with a comma, and so do the icon lines of this chapter, so they always go above the last entry:

```ruby
# app/components/core/ui/icon_component.rb (inside PATHS)
chevron_left: "M15.75 19.5 8.25 12l7.5-7.5",
chevron_right: "m8.25 4.5 7.5 7.5-7.5 7.5",
```

The icon gallery of chapter 2 lists `PATHS`, so the new icons show up on the Theme page without touching it.

Run the component test. It fails: the component does not exist.

```ruby
# app/components/core/ui/period_nav_component.rb
# Previous / today / next and a view switch (tabs) for anything laid out in periods: the calendar, the
# agenda, the schedule. It does not name the period: the sticky header's page title does.
class Core::UI::PeriodNavComponent < ApplicationComponent
  # The steps look like the tabs: separate soft buttons
  BUTTON = Core::UI::TabsComponent::BUTTON

  # previous_link and next_link are [label, href] pairs; views is [[label, href, current?], ...]
  def initialize(label:, previous_link:, next_link:, today_href:, views:)
    @label = label
    @previous = previous_link
    @next = next_link
    @today_href = today_href
    @views = views
  end

  # Two lines. First the choices about what is shown: the views.
  # Then the way through time: previous, today and next, starting at the left edge.
  def call
    tag.nav(class: "mb-4 flex flex-col gap-2", "aria-label": @label) do
      safe_join([tag.div(view_switch, class: "flex flex-wrap items-center justify-between gap-2"),
        steps])
    end
  end

  private

  def steps
    tag.div(class: "flex gap-2") do
      safe_join([step(@previous, :chevron_left), link_to(t("core.ui.period_nav.today"), @today_href, class: BUTTON), step(@next, :chevron_right)])
    end
  end

  def step((text, href), icon)
    link_to(href, class: BUTTON) do
      safe_join([render(Core::UI::IconComponent.new(name: icon)), tag.span(text, class: "sr-only sm:not-sr-only")])
    end
  end

  # Hidden below sm: a phone shows the day only, so there is nothing to choose
  def view_switch = tag.div(render(Core::UI::TabsComponent.new(items: @views)), class: "hidden sm:block")
end
```

- The view switch is the `TabsComponent` of chapter 2: a list of links, each with its own address, so the back button and bookmarks work. It marks the current one with `aria-current="true"` and a check icon.
- The labels of the previous and next links come from the page, and say what they move by: "Previous month", "Next week". From the `sm` breakpoint (640 px) they show next to the arrow; on a phone only the arrow shows, and the text is for screen readers (`sr-only`).
- Below `sm` the whole view switch is hidden. A phone shows the day only (step 9), so there is nothing to choose.
- `BUTTON` is borrowed from the tabs, so the steps and the tabs are the same kind of soft gray button, with the same hover color.

Add the text of "Today" to `core: ui:` in `core/en.yml`, and its twin in `core/it.yml`:

```yaml
period_nav:
  today: Today
```

Copy the preview, [`period_nav_component_preview.rb`](../files/06-calendar/test/components/previews/core/ui/period_nav_component_preview.rb), with the [template](../files/06-calendar/test/components/previews/core/ui/period_nav_component_preview/light_and_dark.html.erb) of its third example. That one draws the navigation on a light and a dark background at once, to compare the resting and the hover colors in both themes.

Run `bundle exec i18n-tasks normalize`, `bin/rails test` and `bin/rails test:system`. Look at the three examples in Lookbook, and shrink the window to 320 pixels: the steps fit.

Optionally, run `bin/ci`. It passes.

Commit: `Add the period navigation`.

## 5. The month grid

The month is a table: a row per week, a column per weekday. A table is the right markup, because the data is two-dimensional and a screen reader can announce a cell as "Wednesday, October 7".

`Core::UI::MonthGridComponent` draws the weeks it is given. It does not decide which weeks: the period does that. On a wide screen each day lists its first entries. On a narrow one titles do not fit seven columns, so a day shows only its number and how many entries it has, in words.

Tests first. Copy [`test/components/core/ui/month_grid_component_test.rb`](../files/06-calendar/test/components/core/ui/month_grid_component_test.rb). It checks that:

- the table has a caption and a header per weekday, in the order of the first row,
- the grid draws as many rows as it gets weeks, so a February of four weeks has four,
- each day number links to the day, with its full date for screen readers, and today is marked once,
- a day lists up to three entries and links the rest ("+2 more"),
- a day with entries has a count in words for narrow screens, and a day without has none,
- a done entry and a check from the entry hash are drawn.

Run it: the component does not exist.

```ruby
# app/components/core/ui/month_grid_component.rb
# A month in whole weeks. From md up a day lists its first entries; on a narrow screen it shows only
# the day number and how many entries it has, because titles do not fit seven columns at 320 px.
class Core::UI::MonthGridComponent < ApplicationComponent
  MAX_ENTRIES = 3

  # weeks: rows of seven dates; entries_by_day: {Date => [{title:, href:, starts_at:, ends_at:, time_zone:, done:, check:}]};
  # day_href: ->(date) { path of the day view of that date }
  def initialize(weeks:, month:, today:, caption:, day_href:, entries_by_day:)
    @weeks = weeks
    @month = month
    @today = today
    @caption = caption
    @day_href = day_href
    @entries_by_day = entries_by_day
  end

  private

  def weekday_headers = @weeks.first.map { |date| [I18n.t("date.day_names")[date.wday], I18n.t("date.abbr_day_names")[date.wday]] }

  def entries(date) = @entries_by_day.fetch(date, [])

  def outside_month?(date) = date.month != @month.month || date.year != @month.year

  def render_entry(attributes)
    render(Core::UI::EntryComponent.new(**attributes.except(:check, :from, :to))) do |entry|
      entry.with_check { attributes[:check] } if attributes[:check]
    end
  end
end
```

- `entries_by_day` is a hash from a date to the entries of that day, each one the hash of values the entry component takes, plus `check:` (HTML for the slot). The grid passes them on and ignores `from` and `to`, which only the time grid uses.
- The weekday names come from the locale (`date.day_names`, from the `rails-i18n` gem), in the order of the first row, so the grid follows the user's first day of the week without knowing it.

The markup is long and the details matter. Copy [`month_grid_component.html.erb`](../files/06-calendar/app/components/core/ui/month_grid_component.html.erb). Read it with these in mind:

```erb
<%# app/components/core/ui/month_grid_component.html.erb (a day) %>
<td class="<%= ["h-16 md:h-28 border border-base-300 p-1 align-top", ("bg-base-200" if outside_month?(date))].compact.join(" ") %>">
  <%= link_to @day_href.call(date), class: "mb-1 inline-flex min-h-6 min-w-6 items-center justify-center rounded-full px-1 font-semibold #{"bg-primary text-primary-content" if date == @today}", "aria-current": ("date" if date == @today) do %>
    <span aria-hidden="true"><%= date.day %></span><span class="sr-only"><%= I18n.l(date, format: :long) %></span>
  <% end %>
  <% if entries(date).any? %>
    <p class="md:hidden text-xs"><%= t("core.ui.month_grid.events", count: entries(date).size) %></p>
    <ul class="hidden md:block space-y-1">
      <% entries(date).first(MAX_ENTRIES).each do |attributes| %>
        <li class="text-sm"><%= render_entry(attributes) %></li>
      <% end %>
    </ul>
    <% if entries(date).size > MAX_ENTRIES %>
      <%= link_to t("core.ui.month_grid.more", count: entries(date).size - MAX_ENTRIES), @day_href.call(date), class: "hidden md:inline-flex min-h-6 items-center text-sm link" %>
    <% end %>
  <% end %>
</td>
```

- The day number is a link to the day view. A screen reader hears the full date ("October 14, 2026") and not just "14".
- Today has `aria-current="date"` and a filled circle. The circle is not the only mark: `aria-current` is, for assistive technology.
- Days outside the month are dimmed with a different background, and keep their number and their entries.
- The count ("3 events") is text, not a colored dot. It shows below the `md` breakpoint (768 px), and the list of entries from `md` up. The "+2 more" link goes to the day.
- `min-h-6` is 24 pixels, the minimum size of a touch target in WCAG 2.2 (criterion 2.5.8).

The texts, in `core: ui:` of `core/en.yml`:

```yaml
month_grid:
  events:
    one: 1 event
    other: "%{count} events"
  more:
    one: "+%{count} more"
    other: "+%{count} more"
```

Copy the Italian twins. Copy the preview, [`month_grid_component_preview.rb`](../files/06-calendar/test/components/previews/core/ui/month_grid_component_preview.rb): October with entries, a day crowded with a very long title, and a February in four rows. A grid is a whole page's worth of content, so the preview says `page_level?` is true, which keeps it off the Theme page, as it does for the other big components.

Run `bundle exec i18n-tasks normalize`, `bin/rails test` and `bin/rails test:system`. Look at the three examples in Lookbook, at the default width and at 320 pixels: the cells show counts, and nothing overflows.

Optionally, run `bin/ci`. It passes.

Commit: `Add the month grid`.

## 6. The time grid

The week and the day are drawn on a time grid: a column per day, the hours down the side, and each timed entry as a card from its start to its end. It is the most involved component of the chapter, and the one where the browser does most of the work.

The design, before the code:

- The grid is one CSS grid with a fixed row for every 15 minutes of the day: 96 rows, each 1.25rem tall, so an hour is 5rem. Above them are two rows: the day's heading, and a strip for the entries that have no time.
- Every day is a `section` that spans all those rows with a _subgrid_ (`grid-rows-subgrid`): it shares the rows of the page grid instead of making its own, so the same row numbers mean the same time in every column.
- Entries that overlap are packed into columns by `Core::ColumnPacking` (step 2). Each cluster of overlapping entries is again a subgrid, spanning its rows and with as many columns as the cluster needs, so a cluster of three has three equal columns and a lone entry next to it fills the day.
- The same markup serves seven days or one. A single day is one wide column with larger text, and it is what a phone shows.

Placing an entry on this grid takes classes such as `row-start-37 row-span-4 col-start-2`. The numbers come from the data, at run time. Tailwind finds class names by scanning the source for complete words, so a class built as `"row-start-#{n}"` is missing from the stylesheet. The content security policy of chapter 4 rules out the alternative, an inline `style="grid-row: 37"`. The solution is a _safelist_: tell Tailwind to generate every class the grid can need. Add this to the end of `app/assets/tailwind/application.css`:

```css
/* app/assets/tailwind/application.css (the end of the file) */

/* Grid placement for the week's time grid is computed per entry, and the CSP forbids inline styles */
@source inline("row-start-{1..97} row-span-{1..98} col-start-{1..8} grid-cols-{1..8}");
```

The braces are a range: `row-start-1` to `row-start-97`, and the same for the others. It adds a few kilobytes to the stylesheet.

Tests first. Copy [`test/components/core/ui/time_grid_component_test.rb`](../files/06-calendar/test/components/core/ui/time_grid_component_test.rb). A few of the examples:

```ruby
# test/components/core/ui/time_grid_component_test.rb (some of the examples)
it "places a lone 09:00-10:00 entry on rows 37 to 40, in a cluster of one column" do
  render_inline(grid({tuesday => [entry("Dentist", 540, 600)]}))
  assert_selector "li.row-start-37.row-span-4.grid-cols-1"
  assert_selector "li.row-start-1.row-span-4.col-start-1", text: "Dentist"
end

it "puts three simultaneous entries in three columns of one cluster" do
  render_inline(grid({tuesday => [entry("A", 540, 600), entry("B", 540, 600), entry("C", 540, 600)]}))
  assert_selector "li.grid-cols-3", count: 1
  %w[A B C].each_with_index { |title, index| assert_selector "li.col-start-#{index + 1}", text: title }
end

it "shows four overlapping entries and links the fifth to the agenda of its day" do
  entries = (1..5).map { |i| entry("E#{i}", 540, 600) }
  render_inline(grid({tuesday => entries}))
  assert_selector "li[class*='col-start-']", count: 4
  assert_no_text "E5"
  assert_selector "a[href='/agenda/2026-10-06']", text: I18n.t("core.ui.time_grid.more", count: 1)
end
```

The first one shows the arithmetic: 09:00 is minute 540, which is slot 36 of the day (540 divided by 15), which is row line 37 of the grid. The cluster starts there and spans four rows. Inside the cluster, the entry is the first row (`row-start-1`) of its own subgrid.

The file also covers the heading of every day, today's mark, all-day entries before the timed ones, a 5-minute entry drawn two rows tall, entries off the 15-minute rows, the last quarter of the day, the order of the entries, the gutter of hour labels, the line for the current time and when the page scrolls to it. Run it. It fails: the component does not exist.

The component takes between one and seven days, each with its entries:

```ruby
# app/components/core/ui/time_grid_component.rb (the start)
# One to seven days side by side on a 15-minute row grid, at every width (a phone shows one day; the
# calendar page decides). Overlaps are packed into columns by Core::ColumnPacking; each cluster of
# overlapping entries is its own subgrid. Placement is done with safelisted utility classes (see
# application.css), never an inline style.
class Core::UI::TimeGridComponent < ApplicationComponent
  SLOT_MINUTES = 15
  SLOTS = 24 * 60 / SLOT_MINUTES

  Slotted = Data.define(:attributes, :from, :to)
  Cluster = Data.define(:first_row, :rows, :columns, :placements)
  DayView = Data.define(:date, :column, :entries, :all_day, :result, :clusters, :now_minutes)

  # days: 1 to 7 of [{date:, entries: [{title:, href:, from:, to:, starts_at:, ends_at:, time_zone:, done:, check:}]}];
  # from/to are minutes from midnight in the entry's own zone, nil for an all-day entry
  # now: the current time in the viewer's zone; today's column then gets a line that a script moves along
  # scroll: whether the grid scrolls by itself when the page opens. The caller turns it off for a page asked for by date, so that moving between periods leaves the page at the top, with the navigation
  def initialize(days:, today:, agenda_href:, now: nil, scroll: true)
    @days = days
    @today = today
    @now = now
    @scroll = scroll
    @agenda_href = agenda_href
  end
```

`from` and `to` are minutes from midnight on the wall clock of the entry's own zone, which the page works out (step 9). The grid never converts time zones: a day is 24 hours of rows, always.

The private methods do the placement:

```ruby
# app/components/core/ui/time_grid_component.rb (placement)
  private

  def day_views
    @days.each_with_index.map do |day, index|
      timed = day[:entries].select { |entry| entry[:from] }.map { |entry| Slotted.new(entry, *snapped(entry[:from], entry[:to])) }
      result = Core::ColumnPacking.call(timed)
      DayView.new(date: day[:date], column: index + 2, entries: day[:entries], all_day: day[:entries].reject { |entry| entry[:from] },
        result:, clusters: clusters(result), now_minutes: (@now.hour * 60 + @now.min if @now && day[:date] == @today))
    end
  end

  # Entries are expanded vertically to fill whole slots of SLOT_MINUTES, so this
  # returns the interval as it is drawn, which is what the packing must work on.
  #
  # 09:00-10:10 covers five slots (09:00-09:15 to 10:00-10:15), so an entry
  # starting at 10:14 visually overlaps it and must share its cluster.
  def snapped(from, to) = [from / SLOT_MINUTES * SLOT_MINUTES, [(to + SLOT_MINUTES - 1) / SLOT_MINUTES * SLOT_MINUTES, SLOTS * SLOT_MINUTES].min]

  def clusters(result)
    result.placements.group_by(&:cluster).map do |_, placements|
      first = placements.map { |placement| slot_from(placement) }.min
      last = placements.map { |placement| slot_to(placement) }.max
      Cluster.new(first_row: first + 1, rows: [last - first, 1].max, columns: placements.first.columns, placements:)
    end
  end

  def slot_from(placement) = [placement.from / SLOT_MINUTES, SLOTS - 1].min

  def slot_to(placement) = [(placement.to + SLOT_MINUTES - 1) / SLOT_MINUTES, SLOTS].min

  # Seven narrow columns need small text and little padding for a word to fit; one wide column does not
  def entry_classes(cluster, placement)
    rows = [slot_to(placement) - slot_from(placement), 1].max
    ["rounded border border-base-300 bg-base-100 overflow-hidden", (single_day? ? "p-1 text-sm" : "p-0.5 text-xs"),
      "row-start-#{slot_from(placement) - cluster.first_row + 2} row-span-#{rows} col-start-#{placement.column + 1}"].join(" ")
  end

  # Under 45 minutes (fewer than three rows) a card has no room for the time above the title: the title comes
  # first and the time is what gets clipped. A seven-day grid is always compact.
  def compact?(placement) = !single_day? || slot_to(placement) - slot_from(placement) < 3
```

- `snapped` rounds the start down and the end up to the 15-minute rows before packing. A card covers whole rows, so packing the real minutes could put two cards on the same row without noticing. Packing what is drawn cannot.
- The all-day entries (no `from`) do not go through the packing. They are listed in the strip above the grid.
- `clusters` turns the packed placements into one `Cluster` per group: the first row it covers, how many rows it spans, and how many columns it has.
- `entry_classes` builds the placement classes of one card. The row is relative to the cluster, because the cluster is a subgrid: its first line is the parent's `first_row`. All of the numbers are within the ranges of the safelist.
- `compact?` decides how a card is drawn. A card is 20 px for every 15 minutes, and the shortest is two rows (30 minutes, 40 px): in one wide column that is not enough for the time line and the title line, so the title would be cut. Putting the title first keeps it whole and clips the time, which the card's place on the grid already says.

The template calls four more small methods of the component. Add them next to the others:

```ruby
# app/components/core/ui/time_grid_component.rb (the methods of the template)
  def single_day? = @days.size == 1

  def rendered_at_ms = (@now.to_f * 1000).round

  def render_entry(attributes, compact: !single_day?)
    render(Core::UI::EntryComponent.new(**attributes.except(:check, :from, :to), compact:)) do |entry|
      entry.with_check { attributes[:check] } if attributes[:check]
    end
  end

  def hour_label(hour) = helpers.format_time(Time.utc(2000, 1, 1, hour), zone: "UTC")
```

The template, [`time_grid_component.html.erb`](../files/06-calendar/app/components/core/ui/time_grid_component.html.erb), is the longest of the chapter. Copy it, and read the part that draws a cluster:

```erb
<%# app/components/core/ui/time_grid_component.html.erb (the packed entries of one day) %>
<ul class="relative grid grid-rows-subgrid grid-cols-1 row-start-3 row-span-96 bg-[repeating-linear-gradient(to_bottom,transparent_0,transparent_4.9rem,var(--color-base-300)_4.9rem,var(--color-base-300)_5rem)]">
  <% view.clusters.each do |cluster| %>
    <li class="grid grid-rows-subgrid gap-x-0.5 row-start-<%= cluster.first_row %> row-span-<%= cluster.rows %> grid-cols-<%= cluster.columns %>">
      <ul class="contents">
        <% cluster.placements.each do |placement| %>
          <li class="<%= entry_classes(cluster, placement) %>"><%= render_entry(placement.entry.attributes, compact: compact?(placement)) %></li>
        <% end %>
      </ul>
    </li>
  <% end %>
</ul>
```

- The outer `ul` is the day's 96 rows, and its background is a repeating gradient that draws a line at every hour.
- A cluster is a `li` that is a subgrid of the day's rows, with its own columns. The inner `ul` has `display: contents`, so its entries are laid out by the cluster directly.
- Every day also has a heading (today's is a filled circle with `aria-current="date"`; on seven days it shows the short weekday and number, with the full date for screen readers), a list above the grid for the all-day entries, which also holds the overflow link, and a hidden "No events." for an empty day.
- The hour labels in the first column are `aria-hidden`: every entry carries its own time as text, and reading 24 labels aloud adds nothing.

The line for the current time is the work of a script, and so is the first position of the page. Both are Stimulus controllers. The marker first:

```javascript
// app/javascript/controllers/now_marker_controller.js
import { Controller } from "@hotwired/stimulus"

// The current time, drawn in a view.
//
// The server says which minute of the day it was when the page was drawn; the
// script follows real time from there (no clock of the browser's own zone is
// needed, so the user's chosen time zone is respected).
//
// Subclasses decide how a minute shows (`move`): a line in a day column, a
// divider in a list.
//
// Past midnight the day is no longer today: reload the page.
export default class extends Controller {
  static values = { minutes: Number, renderedAt: Number }

  connect() {
    this.place()
    this.timer = setInterval(() => this.place(), 15000)
    this.onVisible = () => {
      if (!document.hidden) this.place()
    }
    document.addEventListener("visibilitychange", this.onVisible)
    // A refresh in place (morph) gives the element back the server's state,
    // and does not connect it again
    this.onRender = (event) => {
      if (event.detail?.renderMethod === "morph") this.draw()
    }
    document.addEventListener("turbo:render", this.onRender)
  }

  disconnect() {
    clearInterval(this.timer)
    document.removeEventListener("visibilitychange", this.onVisible)
    document.removeEventListener("turbo:render", this.onRender)
  }

  place() {
    if (this.minutesNow() >= 1440) {
      clearInterval(this.timer)
      Turbo.visit(location.href, { action: "replace" })
      return
    }
    this.draw()
  }

  // Also after a refresh in place, which gives the element the server's state
  // again (invisible, no position)
  draw() {
    this.move(this.minutesNow())
    this.element.classList.remove("invisible")
  }

  minutesNow() {
    return this.minutesValue + (Date.now() - this.renderedAtValue) / 60000
  }

  // A line at that height of the day column (the column is as tall as the day).
  //
  // The CSP disallows setting a position with `style` in the markup but
  // allows changing `element.style.top` from a script.
  move(minutes) {
    this.element.style.top = `${(minutes / 1440) * 100}%`
  }
}
```

- The server knows the user's zone and the browser may not agree with it, so the server says what minute of the day it is (`data-now-marker-minutes-value`) and when it said so (`rendered-at`). The script only adds the time that has passed since.
- The line is `invisible` until the script places it. Its `style.top` is set from JavaScript, which the content security policy allows: it forbids style attributes in the HTML, not changes to the DOM.
- Every 15 seconds, when the tab becomes visible again and after a refresh in place, the line moves. At midnight the page reloads, because "today" has changed.
- `move` is separate on purpose: step 7 reuses the controller to place a divider in a list.

The second controller scrolls the grid when the page opens:

```javascript
// app/javascript/controllers/grid_scroll_controller.js
import { Controller } from "@hotwired/stimulus"

// When the page is shown (a visit, not a refresh of the same page: its elements, and this controller, stay) in the "now" mode, it scrolls to the current time, centered. In any other mode it stays where the browser puts it.
export default class extends Controller {
  static values = { mode: String }

  connect() {
    // After this render's other work: the marker places itself in its own connect, the page focuses its heading
    requestAnimationFrame(() => this.scroll())
  }

  scroll() {
    if (this.modeValue !== "now") return

    this.element
      .querySelector("[data-controller~=now-marker]")
      ?.scrollIntoView({ block: "center" })
  }
}
```

The component sets the mode:

```ruby
# app/components/core/ui/time_grid_component.rb (scroll_mode)
# What the grid does by itself when the page opens: scroll so that the current time is centered, if scrolling is allowed and today is shown. Otherwise nothing, and the page stays at the top
def scroll_mode = (@scroll && @now && @days.any? { |day| day[:date] == @today }) ? "now" : "none"
```

A refresh of the same page (ticking a checkbox) keeps the elements, so the controller connects only once and the page does not jump again.

The page decides whether scrolling is allowed (step 9), with one rule: the page scrolls to the current time only when the address has no date. That is a first arrival (a bookmark, the sidebar) or the "Today" link. Every other link carries a date, so a person who steps from week to week finds the page at the top, on the navigation, and not wherever the current time happens to be.

The texts, in `core: ui:` of `core/en.yml`:

```yaml
time_grid:
  empty: No events.
  more:
    one: "+1 more"
    other: "+%{count} more"
```

Copy the Italian twins.

The preview, [`time_grid_component_preview.rb`](../files/06-calendar/test/components/previews/core/ui/time_grid_component_preview.rb), has a busy week, the real current week with the line for the current time, an empty week, a single day, five entries at once, and two examples of the worst case for space: `short_cards` and `short_cards_in_a_week` draw the shortest cards (drawn 30 minutes tall) with a check, a long title and a neighbor. Anything added to the card of an event later is tried there first.
Copy it.

It says one more thing:

```ruby
# test/components/previews/core/ui/time_grid_component_preview.rb (the top)
# One grid per page: the Theme page leaves it out
def self.page_level? = true

# The calendar shows the grid from 640 px up; a phone gets the day view
def self.wide_only? = true
```

A week of seven columns does not fit 320 pixels, and the calendar never shows it there: the page of step 9 sends a phone to the day. The preview test that checks every preview at 320 pixels has to skip it. Edit `test/system/component_previews_test.rb`:

```ruby
# test/system/component_previews_test.rb (the helper and the last example)
# wide_only: the app shows that component from 640 px up only (a phone gets the day view), so it is
# not asked to fit 320 px
def examples(small_screen: false)
  previews = ViewComponent::Preview.all.reject { |preview| small_screen && preview.try(:wide_only?) }
  previews.flat_map { |preview| preview.examples.map { |example| "/rails/view_components/#{preview.preview_name}/#{example}" } }
end
```

and call `examples(small_screen: true)` in the example that resizes the window to 320 pixels, `fits a 320 px screen in every preview`. The axe examples keep calling `examples`.

Run `bundle exec i18n-tasks normalize`, `bin/rails test` and `bin/rails test:system`. Then look at the seven examples in Lookbook. The busy week has three overlapping entries side by side; the five-at-once example shows four and a "+1 more" link; the single day is one wide column.

Optionally, run `bin/ci`. It passes.

Commit: `Add the time grid`.

## 7. The agenda list

The agenda is the calendar as plain reading: it shows only the days that have something, each with a heading and a vertical list.

It is the place for a month or a week on a phone, where a grid does not fit.

Tests first. Copy [`test/components/core/ui/agenda_list_component_test.rb`](../files/06-calendar/test/components/core/ui/agenda_list_component_test.rb).

It checks that days without entries are left out, that each day has a level-two heading, that the empty text appears when nothing is left, that today is marked, and that the done look and the checkbox come through.

It also checks the two things this step adds besides the list:

- a divider for the current time in today's list, between the entries that have started and those still to come,
- the day the page opens on.

Run it: the component does not exist.

```ruby
# app/components/core/ui/agenda_list_component.rb
# The calendar as plain reading: only the days that have something, one vertical list per day
class Core::UI::AgendaListComponent < ApplicationComponent
  # days: [{date:, entries: [{title:, href:, starts_at:, ends_at:, time_zone:, done:, check:}]}]
  # now: the current time in the viewer's zone; today's list then gets a divider that a script moves along
  # scroll: whether the page scrolls by itself to today's list when it opens
  def initialize(days:, today:, empty_text:, now: nil, scroll: true)
    @days = days.select { |day| day[:entries].any? }
    @today = today
    @now = now
    @scroll = scroll
    @empty_text = empty_text
  end

  private

  # Where today's divider goes: before the first entry that has not started yet, else after the last
  def divider_before(day)
    return unless @now && day[:date] == @today

    minutes = @now.hour * 60 + @now.min
    day[:entries].index { |entry| entry[:from] && entry[:from] > minutes } || day[:entries].size
  end

  def render_divider
    tag.li("", "aria-hidden": "true", class: "relative my-1 border-t-2 border-primary before:absolute before:-top-[5px] before:-start-1 before:size-2 before:rounded-full before:bg-primary",
      data: {controller: "now-divider", now_divider_minutes_value: minutes_now, now_divider_rendered_at_value: rendered_at_ms})
  end

  def minutes_now = @now.hour * 60 + @now.min

  def rendered_at_ms = (@now.to_f * 1000).round

  def render_entry(attributes)
    render(Core::UI::EntryComponent.new(**attributes.except(:check, :from, :to))) do |entry|
      entry.with_check { attributes[:check] } if attributes[:check]
    end
  end
end
```

- The component keeps only the days with entries. The page passes every date of the period, and the empty ones disappear.
- `divider_before` finds where the line for the current time goes in today's list: before the first entry that starts later than now. All-day entries have no `from`, so they stay above the line. If every entry has started, the line goes last.
- The divider is the same line and dot as the grid's, drawn as a list item and hidden from screen readers.

The template, [`agenda_list_component.html.erb`](../files/06-calendar/app/components/core/ui/agenda_list_component.html.erb), draws a `section` per day with a heading and a `ul`.
Copy it.

Each day sits in a container that is halfway between the page color and the color of the cards (`bg-base-100/50`), so the day and its entries read as two levels in both themes.

When the period includes today, today's container carries `data-today`, and the list carries a controller:

```javascript
// app/javascript/controllers/agenda_scroll_controller.js
import { Controller } from "@hotwired/stimulus"

// A list that includes today opens on the start of today's container, so its title (the day being looked at)
// is in view whatever it holds. Once per page shown: a refresh of the same page keeps this element, so a tick
// or a change made in the dialog does not move the page.
export default class extends Controller {
  connect() {
    requestAnimationFrame(() =>
      this.element
        .querySelector("[data-today]")
        ?.scrollIntoView({ block: "start" })
    )
  }
}
```

And the divider's controller extends the marker of step 6, replacing only how a minute is shown:

```javascript
// app/javascript/controllers/now_divider_controller.js
import NowMarker from "controllers/now_marker_controller"

// The current time in a list of entries of one day: a divider between the entries that have started and
// those still to come. Entries carry `data-start-minutes`; all-day ones have none and stay above it.
export default class extends NowMarker {
  static values = { minutes: Number, renderedAt: Number }

  move(minutes) {
    const timed = [
      ...this.element.parentElement.querySelectorAll(
        ":scope > [data-start-minutes]"
      )
    ]
    const next = timed.find(
      (entry) => Number(entry.dataset.startMinutes) > minutes
    )
    if (next) {
      if (this.element.nextElementSibling !== next) next.before(this.element)
    } else if (this.element.parentElement.lastElementChild !== this.element) {
      this.element.parentElement.append(this.element)
    }
  }
}
```

The importmap of chapter 1 pins everything under `app/javascript/controllers`, so `controllers/now_marker_controller` is importable by that name.

The subclass has an identifier of its own, `now-divider`, so its values are read from `data-now-divider-*` attributes.

Copy the preview, [`agenda_list_component_preview.rb`](../files/06-calendar/test/components/previews/core/ui/agenda_list_component_preview.rb): several days, and an empty list.

Run `bin/rails test` and `bin/rails test:system`. Look at the preview in Lookbook.

Optionally, run `bin/ci`. It passes.

Commit: `Add the agenda list`.

## 8. The way back

An event opens from the calendar or the agenda, and the user can edit or delete it. When they are done, they expect to be where they were: the agenda, on the week they were reading, not a default page.

The page they came from travels in a `back` parameter: `/planner/events/7?back=%2Fplanner%2Fagenda%3Fview%3Dweek`.

A parameter that holds an address is dangerous. If the application redirected to whatever `back` says, anyone could build a link on this site that sends a visitor to another one (an _open redirect_).

So the application never redirects to the text it receives. It accepts only a narrow shape and uses the text only if it fits.

Tests first. Copy [`test/models/planner/back_location_test.rb`](../files/06-calendar/test/models/planner/back_location_test.rb). The last example is the one that matters:

```ruby
# test/models/planner/back_location_test.rb (the last example)
it "accepts nothing else: other pages, other sites, tricks" do
  ["https://evil.example/", "//evil.example", "/admin/users", "/planner/calendar/../../session", "javascript:alert(1)",
    "/planner/calendar?x=<b>", "/planner/calendarx", "/planner/calendar?view=week\nSet-Cookie: x=1", "", nil, ["/planner/calendar"], {a: 1}, "http://localhost/planner/calendar"].each do |value|
    assert_nil Planner::BackLocation.parse(value), value.inspect
  end
end
```

Run it. It fails: `uninitialized constant Planner::BackLocation`.

```ruby
# app/models/planner/back_location.rb
# Where a visit to an event began: the calendar or the agenda, with its view and date. The event pages
# carry it in a `back` parameter and return to it. Only those two pages (and a plain query string) are
# accepted, so the parameter can never send anyone to another page or site.
class Planner::BackLocation
  ALLOWED = %r{\A/planner/(?<page>calendar|agenda)(?:\?[A-Za-z0-9_=&%.:-]*)?\z}

  attr_reader :path, :page

  def self.parse(value)
    match = ALLOWED.match(value) if value.is_a?(String)
    new(value, match[:page].to_sym) if match
  end

  def initialize(path, page)
    @path = path
    @page = page
    freeze
  end
end
```

- The pattern is anchored at both ends (`\A` and `\z`, not `^` and `$`, which match at every line break and would let a newline through). The path is exactly `/planner/calendar` or `/planner/agenda`, and after it only a query string made of letters, digits and the characters `_ = & % . : -`. There is no `/` after the page name, no `<`, no space, and the address cannot start with a host.
- A value that is not a string (an array from `back[]=`, a hash) is refused before the pattern sees it.
- `parse` returns `nil` for anything else, and the pages then use their default. It never raises.
- The object also says which page it was (`:calendar` or `:agenda`), to name the way back: "Back to agenda".

Run the test. It passes.

Optionally, run `bin/ci`. It passes.

Commit: `Add the way back`.

## 9. The calendar and the agenda pages

Now everything comes together. The events list of chapter 5 gives way to two pages, the calendar and the agenda, which show the same events in different shapes. We will implement the following rules:

- `/planner/calendar?view=month|week|day&date=YYYY-MM-DD` shows the month, the week or the day, as grids. The agenda, `/planner/agenda`, takes the same parameters and shows lists. Without parameters, both show the month of today.
- Under 640 pixels the calendar shows the day only. The month and the week need room; the agenda is the place for them on a phone.
- Both pages read the events of the period in one query, through the index of chapter 5, and only the signed-in user's.
- An event is always placed on its own `day` and at the clock time of its own zone, whatever zone the viewer is in.
- Creating, editing and deleting an event return to the calendar or agenda page the visit began on, or else to the calendar around the event's day.
- "Events" in the sidebar is replaced by "Calendar" and "Agenda", under a "Planner" title.

Tests first. Copy these over yours, or into your project:

- [`test/controllers/planner/calendars_controller_test.rb`](../files/06-calendar/test/controllers/planner/calendars_controller_test.rb), without its `describe "the dialog"` block, which step 10 adds,
- [`test/controllers/planner/agendas_controller_test.rb`](../files/06-calendar/test/controllers/planner/agendas_controller_test.rb), without the example `has the dialog, and the entries and New event open their pages in it`,
- [`test/controllers/planner/events_controller_test.rb`](../files/06-calendar/test/controllers/planner/events_controller_test.rb), without the whole `describe "in the dialog of the calendar and the agenda"` block and the first example of `describe "ticking done"` (the one that starts `in the dialog`),
- [`test/system/planner/calendar_test.rb`](../files/06-calendar/test/system/planner/calendar_test.rb) and [`test/system/planner/events_test.rb`](../files/06-calendar/test/system/planner/events_test.rb).

Two existing tests change because the sidebar changes.

In [`test/integration/sidebar_navigation_test.rb`](../files/06-calendar/test/integration/sidebar_navigation_test.rb) the member's links become `["Home", "Calendar", "Agenda", "Preferences"]`, the administrator's `["Home", "Calendar", "Agenda", "Users", "Theme", "Preferences"]`, and the titles of the administrator's sidebar `["Planner", "Admin"]`.

In [`test/models/core/modules_test.rb`](../files/06-calendar/test/models/core/modules_test.rb) the routes become `%i[root_path planner_calendar_path planner_agenda_path]` for a plain user and `%i[root_path planner_calendar_path planner_agenda_path admin_users_path admin_theme_path]` for an administrator.

Compare with the files if in doubt.

Some of the examples:

```ruby
# test/controllers/planner/calendars_controller_test.rb (some of the examples)
it "falls back to today and the month, never an error" do
  [{date: "junk"}, {date: "0000-01-01"}, {date: "9999-12-31"}, {view: "banana"}, {view: "agenda"}, {view: ["x"], date: ["y"]}, {date: "2026-02-30"}].each do |params|
    get planner_calendar_path(params)
    assert_response :success, params.inspect
    assert_select "title", "Calendar: October 2026 | Home Office"
  end
end

it "puts an event at its wall-clock time on a day the clocks change" do
  admin.update!(time_zone: "Europe/Rome")
  Planner::Event.create!(user: admin, title: "Small hours", day: Date.new(2026, 10, 25), start_time: "02:30", end_time: "03:00")
  get planner_calendar_path(view: "week", date: "2026-10-25")
  assert_select "li.row-start-11", text: /Small hours/
end

it "reads a month of 200 events with one query on planner_items" do
  sign_in_as admin
  200.times { |i| Planner::Event.create!(user: admin, title: "Bulk #{i}", day: Date.new(2026, 10, 1 + (i % 28))) }
  selects = planner_item_selects { get planner_calendar_path }
  assert_response :success
  assert_equal 1, selects.size, selects.inspect
end

it "walks the day index in order, without a temporary b-tree" do
  plan = Planner::Event.owned_by(admin).on_days(Date.new(2026, 9, 27)..Date.new(2026, 10, 31)).explain.inspect
  assert_includes plan, "index_planner_items_on_day"
  assert_not_includes plan, "TEMP B-TREE"
end
```

The first one is the promise of step 1. The second is the 2026 change from summer to winter time in Rome: the event at 02:30 sits at 02:30 (row line 11), because the grid is always 24 hours of wall clock and never does time zone arithmetic. The last two make the performance a test: one `SELECT` on `planner_items` for a month with 200 events (the check boxes and entries cost no queries), and a query plan that uses the index of chapter 5 for the owner, the type and the day, in order.

Run `bin/rails test`. Many tests fail, because the routes are not there.

The routes. Edit the planner's block in `config/routes.rb`:

```ruby
# config/routes.rb (the planner block)
namespace :planner do
  resource :calendar, only: :show
  resource :agenda, only: :show
  resources :events, except: :index do
    resource :completion, only: :update
  end
end
```

`resource` is singular because there is one calendar per user, found without an id. The events lose their `index`: `GET /planner/events` is now a plain 404.

The query. Add a scope to `Planner::Item`, after `owned_by`:

```ruby
# app/models/planner/item.rb (after owned_by)
# Walks index_planner_items_on_day in order (user_id, type, day, starts_at); every view places an item on its own local day
scope :on_days, ->(days) { where(day: days).order(:day, :starts_at) }
```

This is the one query of both pages. It selects on the local `day` column of chapter 5, not on instants, so an event shows on its own day whatever zone the viewer is in, and the rows come out already in order.

The titles of the pages say the period, such as "Calendar: October 2026". Dates in titles are plain text, not a `<time>` element, so the date helper gets a second method, which `format_date` now uses too. Edit `app/helpers/core/date_time_helper.rb`:

```ruby
# app/helpers/core/date_time_helper.rb (the start)
module Core::DateTimeHelper
  def format_date(date)
    tag.time(format_date_text(date), datetime: date.iso8601)
  end

  # Plain text, for page titles and labels where a <time> element does not belong
  def format_date_text(date) = date.strftime(date_pattern)
```

Add the example you left out in step 3, in the first class of `test/helpers/core/date_time_helper_test.rb`, after the example for `format_date`:

```ruby
# test/helpers/core/date_time_helper_test.rb (a new example)
it "formats a date as plain text, for titles, in the user's date format" do
  with_preferences(date_format: "ymd") do
    assert_equal "2026-12-31", format_date_text(Date.new(2026, 12, 31))
  end
end
```

The controllers are small, because the period and the scope do the work:

```ruby
# app/controllers/planner/calendars_controller.rb
class Planner::CalendarsController < ApplicationController
  def show
    @period = Planner::Calendar::Period.new(view: params[:view], date: params[:date],
      first_weekday: effective_preferences.first_weekday, today: Date.current)
    @events_by_day = Planner::Event.owned_by(Current.user).on_days(@period.grid_range).group_by(&:day)
  end
end
```

```ruby
# app/controllers/planner/agendas_controller.rb
# The same events as the calendar, read as lists: a month, a week or a day at a time
class Planner::AgendasController < ApplicationController
  def show
    @period = Planner::Calendar::Period.new(view: params[:view], date: params[:date],
      first_weekday: effective_preferences.first_weekday, today: Date.current)
    @events_by_day = Planner::Event.owned_by(Current.user).on_days(@period.range).group_by(&:day)
  end
end
```

- Both start from `owned_by(Current.user)`, like every controller of the planner. Another user's events are not in the result, so they cannot be on the page.
- The calendar reads the `grid_range`, because the month grid also draws the days of the neighboring months. The agenda reads the `range`.
- `effective_preferences.first_weekday` is the one answer of chapter 4 to "which day does this user's week start on?".

Turning events into what the components take is the job of two helpers. One builds the entries, and every page that lists items will use it. The other draws the title and the navigation of a period.

```ruby
# app/helpers/planner/entries_helper.rb
# Turns events into the plain hashes the Core::UI entry components draw, for every page that lists them
module Planner::EntriesHelper
  # Built once per request: the views ask for it in more than one place. Sorted by the wall clock of each
  # event's own zone (the query orders by instant, which differs when two events were made in two zones).
  def calendar_entries_by_day(events_by_day)
    @calendar_entries_by_day ||= events_by_day.transform_values { |events| events.map { |event| entry_attributes(event) }.each_with_index.sort_by { |entry, index| [entry[:from] || -1, entry[:to] || -1, index] }.map(&:first) }
  end

  def entry_attributes(event)
    {
      title: event.title, href: planner_event_path(event, back: request.fullpath), done: event.done?,
      starts_at: event.starts_at, ends_at: event.ends_at, time_zone: event.time_zone,
      from: clock_minutes(event.start_time), to: clock_minutes(event.end_time),
      check: (completion_check(event) if event.tracks_done?)
    }
  end

  def completion_check(event)
    form_with url: planner_event_completion_path(event), method: :patch, data: {controller: "auto-submit"} do
      render Core::UI::CheckboxComponent.new(name: "done", checked: event.done?, label: t("planner.calendars.show.done_label", title: event.title),
        id: "done_event_#{event.id}", data: {action: "auto-submit#submit"})
    end
  end

  private

  def clock_minutes(clock) = clock && (clock[0, 2].to_i * 60) + clock[3, 2].to_i
end
```

- `entry_attributes` is the hash that every component of this chapter takes. `from` and `to` are the minutes of the day of the event's own wall clock, worked out from the `"09:30"` strings that `Planner::Event#start_time` and `end_time` give (chapter 5), which is why the grid never converts zones. Both are `nil` for an all-day event.
- The link to the event carries `back: request.fullpath`, the address of the page it is drawn on, with its view and date. Step 8 made sure that only a calendar or agenda address survives.
- The query orders by instant, but two events made in two zones on the same day should be listed by the clock on the wall. The helper sorts again, stably, with all-day entries first.
- `completion_check` is the form of chapter 5 with its checkbox, now a helper, because the calendar, the agenda and the event page all draw it. Its label comes from the calendar's texts: `Done: Pay the rent`.

```ruby
# app/helpers/planner/calendar_helper.rb
# The title of a period and its navigation, for the pages that show one
module Planner::CalendarHelper
  def calendar_title(period)
    case period.view
    when :week then t("planner.periods.week_of", date: format_date_text(period.range.first))
    when :day then "#{t("date.day_names")[period.date.wday]} #{format_date_text(period.date)}"
    else l(period.date, format: "%B %Y")
    end
  end

  # The navigation both pages share: path is the page's own path helper, so the same period nav serves
  # the calendar and the agenda; the labels follow the view (month, week or day)
  def period_nav(period, label:, path:)
    view = period.view
    Core::UI::PeriodNavComponent.new(
      label:, today_href: path.call(view:),
      previous_link: [t("planner.periods.previous.#{view}"), path.call(**period.previous.to_params)],
      next_link: [t("planner.periods.next.#{view}"), path.call(**period.next.to_params)],
      views: Planner::Calendar::Period::VIEWS.map { |candidate| [t("planner.periods.views.#{candidate}"), path.call(**period.with_view(candidate).to_params), view == candidate] }
    )
  end
end
```

- `period_nav` builds the navigation both pages share. The page gives it a lambda for its own path helper, and the navigation links stay on the calendar or on the agenda.

The calendar page:

```erb
<%# app/views/planner/calendars/show.html.erb %>
<% content_for :title, t(".title_with_period", period: calendar_title(@period)) %>
<%# A tick saves and redirects back here: morphing keeps focus on the checkbox %>
<% turbo_refreshes_with method: :morph, scroll: :preserve %>
<%# Under 640 px only the day is shown; the month and the week are for wider screens (and the agenda page) %>
<div class="w-full" <%= tag.attributes(data: {controller: ("narrow-day" unless @period.view == :day), narrow_day_href_value: planner_calendar_path(**@period.with_view(:day).to_params)}) %>>
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
  <%= render(Core::UI::PageToolbarComponent.new) do |toolbar| %>
    <% toolbar.with_leading do %>
      <%= render(Core::UI::ButtonComponent.new(href: new_planner_event_path(back: request.fullpath))) { t(".new") } %>
    <% end %>
    <% toolbar.with_trailing do %>
      <%= render(Core::UI::ButtonComponent.new(variant: :secondary, href: planner_agenda_path(**@period.to_params))) { t(".in_agenda") } %>
    <% end %>
  <% end %>
  <%= render period_nav(@period, label: t(".nav"), path: ->(**params) { planner_calendar_path(**params) }) %>
  <% case @period.view %>
  <% when :month %>
    <%= render Core::UI::MonthGridComponent.new(
          weeks: @period.grid_range.each_slice(7).to_a, month: @period.date, today: Date.current, caption: calendar_title(@period),
          day_href: ->(date) { planner_calendar_path(view: "day", date: date.iso8601) }, entries_by_day: calendar_entries_by_day(@events_by_day)
        ) %>
  <% else %>
    <%= render Core::UI::TimeGridComponent.new(
          days: ((@period.view == :week) ? @period.days_of_week : [@period.date]).map { |date| {date:, entries: calendar_entries_by_day(@events_by_day).fetch(date, [])} }, today: Date.current,
          agenda_href: ->(date) { planner_agenda_path(view: "day", date: date.iso8601) }, now: Time.current, scroll: params[:date].blank?
        ) %>
  <% end %>
</div>
```

- The page title says the period: `Calendar: October 2026 | Home Office`. The heading says `Calendar`.
- `turbo_refreshes_with method: :morph, scroll: :preserve` is the trick of chapter 5: a tick saves and redirects back here, Turbo morphs the new page into the old one, and the focus stays on the checkbox.
- "New event" is a link drawn as a button: it keeps its address (middle click, a new tab) and carries `back`. "Show in Agenda" goes to the same view and date on the other page.
- The month passes a lambda for the link of each day number to the day view. The week and the day use the same time grid, with seven dates or one.
- The `narrow-day` controller is on the page for the month and the week, not for the day.

```javascript
// app/javascript/controllers/narrow_day_controller.js
import { Controller } from "@hotwired/stimulus"

// Switches to a different page when the width becomes less than 640 px (a phone).
//
// JavaScript is required anyway, so this moves the visitor over.
export default class extends Controller {
  static values = { href: String }

  connect() {
    this.narrow = matchMedia("(width < 40rem)")
    this.onChange = () => this.check()
    this.narrow.addEventListener("change", this.onChange)
    this.check()
  }

  disconnect() {
    this.narrow.removeEventListener("change", this.onChange)
  }

  check() {
    if (this.narrow.matches) Turbo.visit(this.hrefValue, { action: "replace" })
  }
}
```

It also listens for the window to change width: a wide window that is narrowed moves to the day, and a phone that is rotated to a wide screen stays where it is. The application needs JavaScript anyway (chapter 4), so moving the visitor from the browser is acceptable here.

The agenda page has the same shape.

Copy [`agendas/show.html.erb`](../files/06-calendar/app/views/planner/agendas/show.html.erb).

The copy has two lines that belong to step 10, which adds the dialog. Leave them out for now: the `data: {turbo_frame: ...}` of the "New event" button, and the last line, which renders `Core::UI::FrameDialogComponent`.

It differs in four things: its title and texts, the link that leads back to "Show in calendar", the navigation (its own path helper), and the list in place of the grids:

```erb
<%# app/views/planner/agendas/show.html.erb (the list) %>
<%= render Core::UI::AgendaListComponent.new(
      days: @period.range.map { |date| {date:, entries: calendar_entries_by_day(@events_by_day).fetch(date, [])} },
      today: Date.current, now: (Time.current if @period.range.cover?(Date.current)), scroll: params[:date].blank?, empty_text: t(".empty.#{@period.view}")
    ) %>
```

The agenda gets `now:` only when the period includes today. That is what puts the line for the current time in today's list. `scroll:` is the rule of step 6: the page opens on today's container only when the address has no date, so another period, or any step from period to period, opens at the top.

The sidebar. Add the `list` icon to `PATHS` in `app/components/core/ui/icon_component.rb`, above its last entry:

```ruby
# app/components/core/ui/icon_component.rb (inside PATHS)
list: "M8.25 6.75h12M8.25 12h12m-12 5.25h12M3.75 6.75h.007v.008H3.75V6.75Zm.375 0a.375.375 0 1 1-.75 0 .375.375 0 0 1 .75 0ZM3.75 12h.007v.008H3.75V12Zm.375 0a.375.375 0 1 1-.75 0 .375.375 0 0 1 .75 0Zm-.375 5.25h.007v.008H3.75v-.008Zm.375 0a.375.375 0 1 1-.75 0 .375.375 0 0 1 .75 0Z",
```

and replace the planner's manifest:

```ruby
# app/models/planner/manifest.rb
# Previews and setup steps arrive with the features that build them
Planner::Manifest = Core::ModuleManifest.new(
  name: "planner",
  navigation: [
    Core::NavItem.new(label_key: "planner.nav.calendar", route: :planner_calendar_path, icon: :calendar, group_key: "planner.nav.groups.planner"),
    Core::NavItem.new(label_key: "planner.nav.agenda", route: :planner_agenda_path, icon: :list, group_key: "planner.nav.groups.planner")
  ]
)
```

The `group_key` is what puts the title "Planner" over the two entries: the sidebar of chapter 4 starts a new group, with a title, whenever the key changes.

Now the event pages, which until now went back to the list. They go back to where the visit began, with the help of the object of step 8. The pieces that the controllers share go into a concern:

```ruby
# app/controllers/concerns/planner/event_pages.rb
# What the event pages and the completion route share: where a visit that began on the calendar or the
# agenda should return to.
module Planner::EventPages
  extend ActiveSupport::Concern

  included do
    helper_method :back_location, :back_param
  end

  private

  # The calendar or agenda page a full-page visit began on, when it says so and the address is one of ours
  def back_location = @back_location ||= Planner::BackLocation.parse(params[:back])

  # What to put in links and forms so the next page knows too: nothing when there is nothing to carry
  def back_param = back_location&.path
end
```

`helper_method` makes the two methods callable from views. The events controller loses the list, and its redirects change:

```ruby
# app/controllers/planner/events_controller.rb
class Planner::EventsController < ApplicationController
  include Planner::EventPages

  before_action :set_event, only: %i[show edit update destroy]

  def show
  end

  def new
    @event = Planner::Event.new(day: Date.current)
  end

  def create
    @event = Planner::Event.new(event_params.merge(user: Current.user))
    if @event.save
      redirect_to back_path_or_day(@event), notice: t(".created")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @event.update(event_params)
      redirect_to planner_event_path(@event, back: back_param), notice: t(".updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  # Permanent until the trash exists
  def destroy
    @event.destroy!
    redirect_to back_path_or_day(@event), notice: t(".deleted"), status: :see_other
  end

  private

  def events = Planner::Event.owned_by(Current.user)

  def set_event
    @event = events.find(params[:id])
  end

  # Never user_id, state, time_zone or done_at: those are not the form's to set
  def event_params
    params.expect(planner_event: [:title, :notes, :day, :start_time, :end_time, :tracks_done])
  end

  def back_path_or_day(event) = back_location&.path || planner_calendar_path(date: event.day&.iso8601)
end
```

- The `Pagy::Method`, `PAGE_SIZE`, `index` and `listing` are gone. The `pagy` gem and the pagination component stay in the application, with no page that uses them for now: the trash of chapter 9 does.
- After creating or deleting, the user returns to the page the visit began on, or else to the calendar on the event's day (the month around it). After updating, they see the event again, still carrying the way back.
- `back_location&.path` is either an address that passed the pattern of step 8, or `nil`.

The completion goes back to the calendar by default. Edit `app/controllers/planner/completions_controller.rb`: the last line of `update` becomes

```ruby
# app/controllers/planner/completions_controller.rb (the last line of update)
redirect_back_or_to planner_calendar_path, status: :see_other
```

`redirect_back_or_to` returns to the page the tick came from, which keeps the period, or to the calendar if there isn't a referer.

The events helper changes completely. Replace `event_views`, the tabs of step 6 of chapter 5, with the way back:

```ruby
# app/helpers/planner/events_helper.rb
module Planner::EventsHelper
  # Where "Back" goes: the calendar or agenda page the visit began on, else the calendar around the event
  def event_back_href(event) = back_param || planner_calendar_path(date: event.day&.iso8601)

  def event_back_label = t("planner.events.back.#{back_location&.page || :calendar}")
end
```

Now the views.

The form carries the way back through a rejected submit, as a hidden field.

Edit `app/views/planner/events/_form.html.erb`, adding a line just under `form_with`:

```erb
<%# app/views/planner/events/_form.html.erb (the second line of the form) %>
<%= hidden_field_tag :back, back_param if back_param %>
```

`new.html.erb` takes its back link from the helpers:

```erb
<%# app/views/planner/events/new.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full max-w-md">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title"), back_href: event_back_href(@event), back_label: event_back_label) %>
  <%= render "form", event: @event %>
  <%= render(Core::UI::FormActionsComponent.new) do |actions| %>
    <% actions.with_primary do %>
      <%= render(Core::UI::ButtonComponent.new(type: :submit, form: "event-form")) { t("planner.events.form.submit") } %>
    <% end %>
  <% end %>
</div>
```

In `edit.html.erb`, the back link goes to the event, carrying the way back, and the delete form carries it too:

```erb
<%# app/views/planner/events/edit.html.erb (the heading and the delete form) %>
<%= render Core::UI::PageHeaderComponent.new(title: t(".title", title: @event.title_was), back_href: planner_event_path(@event, back: back_param), back_label: t("planner.events.back.event")) %>
...
<%= form_with url: planner_event_path(@event), method: :delete do %>
  <%= hidden_field_tag :back, back_param if back_param %>
  <%= render(Core::UI::ButtonComponent.new(type: :submit, variant: :danger)) { t(".delete_confirm") } %>
<% end %>
```

The page that shows an event changes the most. Its title says what it is, the back link and the edit button carry the way back, and the checkbox is the helper's:

```erb
<%# app/views/planner/events/show.html.erb %>
<% content_for :title, t(".title", title: @event.title) %>
<%# A tick saves and redirects back here: morphing keeps focus on the checkbox %>
<% turbo_refreshes_with method: :morph, scroll: :preserve %>
<div class="w-full max-w-2xl">
  <%= render Core::UI::PageHeaderComponent.new(title: @event.title, back_href: event_back_href(@event), back_label: event_back_label) %>
  <dl class="grid gap-x-6 gap-y-4 sm:grid-cols-[8rem_1fr]">
    <dt class="font-semibold"><%= t(".when") %></dt>
    <dd>
      <%= format_date(@event.day) %>
      <% if @event.starts_at %>
        <br><%= format_time(@event.starts_at, zone: @event.time_zone) %>&ndash;<%= format_time(@event.ends_at, zone: @event.time_zone) %>
      <% else %>
        <br><%= t("core.ui.entry.all_day") %>
      <% end %>
    </dd>
    <% if @event.tracks_done? %>
      <dt class="font-semibold"><%= t(".done") %></dt>
      <dd class="flex items-center gap-2">
        <%= completion_check(@event) %>
        <% if @event.done? %><span><%= t(".done_at_html", time: format_datetime(@event.done_at)) %></span><% end %>
      </dd>
    <% end %>
    <% if @event.notes.present? %>
      <dt class="font-semibold"><%= t(".notes") %></dt>
      <dd class="whitespace-pre-line wrap-anywhere"><%= @event.notes %></dd>
    <% end %>
  </dl>
  <div class="mt-8">
    <%= render(Core::UI::ButtonComponent.new(href: edit_planner_event_path(@event, back: back_param))) { t(".edit") } %>
  </div>
</div>
```

Delete `app/views/planner/events/index.html.erb`.

The texts. Merge these keys into `config/locales/planner/en.yml`, inside `planner:`:

```yaml
agendas:
  show:
    empty:
      day: No events this day.
      month: No events this month.
      week: No events this week.
    in_calendar: Show in calendar
    nav: Agenda navigation
    new: New event
    title: Agenda
    title_with_period: "Agenda: %{period}"
calendars:
  show:
    done_label: "Done: %{title}"
    in_agenda: Show in Agenda
    nav: Calendar navigation
    new: New event
    title: Calendar
    title_with_period: "Calendar: %{period}"
events:
  back:
    agenda: Back to agenda
    calendar: Back to calendar
    event: Back to event
  show:
    done_at_html: Done on %{time}
    title: "Event: %{title}"
nav:
  agenda: Agenda
  calendar: Calendar
  groups:
    planner: Planner
periods:
  next:
    day: Next day
    month: Next month
    week: Next week
  previous:
    day: Previous day
    month: Previous month
    week: Previous week
  views:
    day: Day
    month: Month
    week: Week
  week_of: Week of %{date}
```

Remove the keys that the pages no longer use: the whole `events.index` block, `events.back_to_event`, the old string `events.back` that the new `back:` replaces, and `nav.events`, the label of the entry that the manifest no longer has.

Change `done_at_html` from "Done at" to "Done on": the time is a date and a time of day.

Copy the Italian twins from [`it.yml`](../files/06-calendar/config/locales/planner/it.yml) and run `bundle exec i18n-tasks normalize`. `planner.periods.*` and `events.back.*` are looked up with a variable (`t("planner.periods.previous.#{view}")`), which `i18n-tasks` follows when it looks for unused keys.

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

Start the server, sign in as `demo-user@example.com` and open Calendar: the month with the demo events. Go to the week and the day, open an event, edit it and save: you return to the event, and its back link says where you came from. Open Agenda, and from the "Show in calendar" link to the same view.

Optionally, run `bin/ci`. It passes.

Commit: `Make the calendar the events page and add the agenda`.

## 10. Events in a dialog

Opening an event takes the user away from the calendar: the page they were looking at, scrolled to the week they chose, is replaced by the event's page, and coming back redraws it from the top.

A dialog avoids that. The event opens over the calendar, which stays exactly as it was, and closing the dialog puts the user back in the same place.

The event pages (show, new and edit) already exist as full pages. The dialog reuses them: a link whose `data-turbo-frame` names the frame inside the dialog loads the page there.

The full pages keep working for a direct visit, a new tab, or a link shared with someone.

We will implement the following rules:

- The dialog is a native `<dialog>` opened with `showModal()`. The browser traps the focus, closes on Escape and gives the focus back to the link that opened it.
- The page loaded into the dialog is the same page. It tells itself apart by the `Turbo-Frame` header of the request: a request from the dialog gets the page inside a frame and no way back (the dialog closes); a request for a full page gets no frame at all.
- A change made in the dialog (create, update, delete) answers with Turbo Streams: refresh the page behind, close the dialog, and show the notice after the refresh. Ticking done refreshes the page behind and redraws the details, and the dialog stays open.
- Errors show in the dialog, with what the user typed.

Tests first. Copy:

- [`test/components/core/ui/frame_dialog_component_test.rb`](../files/06-calendar/test/components/core/ui/frame_dialog_component_test.rb) and its preview, [`frame_dialog_component_preview.rb`](../files/06-calendar/test/components/previews/core/ui/frame_dialog_component_preview.rb),
- the three controller tests of step 9 again, complete this time: [`calendars_controller_test.rb`](../files/06-calendar/test/controllers/planner/calendars_controller_test.rb), [`agendas_controller_test.rb`](../files/06-calendar/test/controllers/planner/agendas_controller_test.rb) and [`events_controller_test.rb`](../files/06-calendar/test/controllers/planner/events_controller_test.rb), with the blocks you left out,
- the browser tests, [`test/system/planner/event_dialog_test.rb`](../files/06-calendar/test/system/planner/event_dialog_test.rb).

Two examples from the events controller test show the answers:

```ruby
# test/controllers/planner/events_controller_test.rb (some of the examples)
let(:frame) { {"Turbo-Frame" => "event-dialog-frame"} }

it "answers a frame request with just the page, in the frame the dialog holds, without the way back" do
  get planner_event_path(planner_items(:dentist), back: planner_agenda_path), headers: frame
  assert_response :success
  assert_select "turbo-frame#event-dialog-frame h1#dialog-title", "Dentist"
  assert_select "nav#sidebar", count: 0
  assert_select "a", text: "Back to agenda", count: 0
  assert_select "a", text: "Edit event"
end

it "answers a successful change by refreshing the page behind and closing the dialog, and says so after the refresh" do
  post planner_events_path, headers: frame, params: {planner_event: {title: "Standup", day: "2026-10-09", start_time: "", end_time: "", notes: "", tracks_done: "0"}}
  assert_response :success
  assert_equal "text/vnd.turbo-stream.html", response.media_type
  assert_select "turbo-stream[action=refresh]:not([request-id])", 1
  assert_select "turbo-stream[action=close_dialog][target=event-dialog]", 1
  assert_equal "Event created.", flash[:notice]
  assert Planner::Event.exists?(title: "Standup")
end
```

The system tests drive the real dialog: it opens over the page keeping the address and the scroll, Escape returns the focus to the link, the close button and the backdrop close it, the keyboard stays inside, another event opens clean after the first closed, edits and new events save and close it, errors keep it open with the focus on the summary, delete works, ticking keeps it open, it fills a phone, and axe finds nothing with an event, its form and the new form open, in both themes.

Browser tests fail only now and then, mostly on a busy machine, so a test that passed ten times can still fail the eleventh. Two small helpers prevent the two failures that the dialog tests meet. Copy them, and read the comments in them for the details:

- [`test/support/browser_clock.rb`](../files/06-calendar/test/support/browser_clock.rb) gives the browser the clock of the server. `travel_to` moves the clock of the server only, so the page of step 6, which marks the current time, would see a day that was over and load itself again, and the new page load would close an open dialog. A test calls `use_server_time_in_browser` right after `travel_to`, as `event_dialog_test.rb` does.
- [`test/support/axe_assertions.rb`](../files/06-calendar/test/support/axe_assertions.rb) waits for the CSS transitions to end before `assert_accessible` scans. A dialog fades in, and a scan during the fade measures half-faded colors and reports a contrast error that is not there.

Include the clock in the base class, next to the other helpers, with one new line (`include BrowserClock`): [`test/application_system_test_case.rb`](../files/06-calendar/test/application_system_test_case.rb).

Run `bin/rails test`. The new examples fail.

The dialog and the frame have fixed names, shared by the server and the page.

Create them in one place:

```ruby
# app/models/planner/event_dialog.rb
# The dialog of the calendar and the agenda, in which event pages (show, new, edit) open
module Planner::EventDialog
  ID = "event-dialog"
  FRAME_ID = "event-dialog-frame"
end
```

The component:

```ruby
# app/components/core/ui/frame_dialog_component.rb
# A native <dialog> that shows pages loaded into a Turbo Frame: a link with data-turbo-frame="<frame_id>"
# opens the page it points to over the current one, which stays exactly as it was (scroll, view, date).
# The browser provides the focus trap, Escape and the return of focus to the link that was used.
# The page loaded in must hold a frame with the same id and a heading with id="dialog-title".
class Core::UI::FrameDialogComponent < ApplicationComponent
  # open: only for previews (it draws the dialog open without the browser's modal behavior)
  def initialize(id:, frame_id:, open: false)
    @id = id
    @frame_id = frame_id
    @open = open
  end
end
```

```erb
<%# app/components/core/ui/frame_dialog_component.html.erb %>
<%# turbo:before-cache closes it, so a cached page never comes back with the dialog open but not modal; permanent, so a
    refresh of the page behind (after a change made in the dialog) neither closes it nor empties its frame %>
<div id="<%= @id %>-host" data-turbo-permanent data-controller="frame-dialog" data-action="turbo:before-cache@document->frame-dialog#close">
  <dialog id="<%= @id %>" class="modal" aria-labelledby="dialog-title" <%= "open" if @open %>
    data-frame-dialog-target="dialog" data-action="close->frame-dialog#emptied click->frame-dialog#backdrop">
    <%# Fills a phone; a box of its own from sm up %>
    <div class="modal-box relative h-full [&_h1]:pe-10 max-h-none w-full max-w-none rounded-none sm:h-auto sm:max-h-[90vh] sm:max-w-2xl sm:rounded-box">
      <turbo-frame id="<%= @frame_id %>" data-frame-dialog-target="frame" data-action="turbo:frame-load->frame-dialog#open"><%= content %></turbo-frame>
      <%# After the frame in the order, so the first field of the page gets the focus; drawn at the corner %>
      <form method="dialog" class="absolute end-2 top-2">
        <button class="btn btn-ghost btn-sm btn-circle" aria-label="<%= t("core.ui.modal.close") %>"><%= render Core::UI::IconComponent.new(name: :x_mark) %></button>
      </form>
    </div>
  </dialog>
</div>
```

- The dialog is named by `aria-labelledby="dialog-title"`: the heading of the page that arrives in the frame carries that id. Until a page has arrived, the dialog is closed and empty.
- `showModal()` focuses the first focusable element inside. The close button comes last in the markup on purpose, so the focus goes to the first field of a form and not to the close button.
- On a phone the box fills the screen (`h-full`, `max-w-none`); from `sm` it is a box of its own, up to 90% of the height.
- `data-turbo-permanent` tells Turbo to keep this element as it is when the page behind refreshes, so a refresh can neither close the dialog nor empty its frame.
- `turbo:before-cache` closes it before Turbo takes a snapshot of the page, so going back never shows a snapshot with an open dialog.

The script:

```javascript
// app/javascript/controllers/frame_dialog_controller.js
import { Controller } from "@hotwired/stimulus"

// A dialog that shows what a link loads into its Turbo Frame. It opens once the frame has loaded something,
// empties the frame when it closes (so the next visit starts clean, with nothing stale flashing by), and
// closes on a click on the backdrop. The browser handles the focus trap, Escape and returning focus.
export default class extends Controller {
  static targets = ["dialog", "frame"]

  open() {
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
  }

  close() {
    if (this.dialogTarget.open) this.dialogTarget.close()
  }

  emptied() {
    this.frameTarget.removeAttribute("src")
    this.frameTarget.removeAttribute("complete")
    this.frameTarget.innerHTML = ""
  }

  // daisyUI's .modal fills the viewport, so a click on the dialog itself is a click on the backdrop
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }
}
```

- `open` runs when the frame has finished loading (`turbo:frame-load`), not on the click, so the dialog never opens empty.
- `emptied` runs on the dialog's `close` event, however it was closed, and empties the frame, so the next event does not flash the previous one.
- daisyUI's `.modal` covers the whole viewport and the box sits inside it, so a click that lands on the dialog element itself is a click outside the box.

A response can ask the browser to close the dialog by a custom Turbo Stream action. Create `app/javascript/stream_actions.js`:

```javascript
// app/javascript/stream_actions.js
import { Turbo } from "@hotwired/turbo-rails"

// <turbo-stream action="close_dialog" target="dialog-id">: the server closes a dialog once a change has been made in it
Turbo.StreamActions.close_dialog = function () {
  this.targetElements.forEach((dialog) => {
    if (dialog.open) dialog.close()
  })
}
```

Pin the file and load it. Add one line to `config/importmap.rb`, after `pin "application"`:

```ruby
# config/importmap.rb (after pin "application")
pin "stream_actions"
```

And one to `app/javascript/application.js`, after the Turbo import:

```javascript
// app/javascript/application.js
import "@hotwired/turbo-rails"
import "stream_actions"
import "controllers"
```

Now the server side. The concern learns to tell a dialog request from a full page, and to answer a change made in the dialog. Edit `app/controllers/concerns/planner/event_pages.rb`:

```ruby
# app/controllers/concerns/planner/event_pages.rb
# What the event pages and the completion route share: whether they were asked from the dialog of the calendar
# and the agenda, and where a visit that began on one of those pages should return to.
module Planner::EventPages
  extend ActiveSupport::Concern

  included do
    helper_method :in_dialog?, :back_location, :back_param
  end

  private

  # A frame request from the dialog: the page is shown over the calendar, which stays as it was
  def in_dialog? = turbo_frame_request_id == Planner::EventDialog::FRAME_ID

  # The calendar or agenda page a full-page visit began on, when it says so and the address is one of ours
  def back_location = @back_location ||= Planner::BackLocation.parse(params[:back])

  # What to put in links and forms so the next page knows too: nothing when there is nothing to carry
  def back_param = back_location&.path

  # A change made in the dialog: the page behind refreshes (by morphing, so its scroll and view stay), the
  # dialog closes, and the notice shows after the refresh
  def dialog_done(notice)
    flash[:notice] = notice
    render turbo_stream: [turbo_stream.refresh(request_id: nil), turbo_stream.action(:close_dialog, Planner::EventDialog::ID)]
  end
end
```

- `turbo_frame_request_id` is the value of the `Turbo-Frame` header, which Turbo adds to requests from inside the frame and to those of links aimed at it.
- `refresh(request_id: nil)` tells every page to refresh. Turbo ignores a refresh that carries the id of the request that caused it, to avoid refreshing twice. Here that request is the dialog's own, so the id is dropped and the page behind refreshes.
- The notice goes to the `flash`, which the refresh of the page behind reads, so the message appears on the page and not inside the closing dialog.

The events controller answers the dialog.

In `create`, `update` and `destroy`, after the success check, add a line that returns early:

```ruby
# app/controllers/planner/events_controller.rb (create, update and destroy)
def create
  @event = Planner::Event.new(event_params.merge(user: Current.user))
  if @event.save
    return dialog_done(t(".created")) if in_dialog?

    redirect_to back_path_or_day(@event), notice: t(".created")
  else
    render :new, status: :unprocessable_content
  end
end

def update
  if @event.update(event_params)
    return dialog_done(t(".updated")) if in_dialog?

    redirect_to planner_event_path(@event, back: back_param), notice: t(".updated")
  else
    render :edit, status: :unprocessable_content
  end
end

# Permanent until the trash exists
def destroy
  @event.destroy!
  return dialog_done(t(".deleted")) if in_dialog?

  redirect_to back_path_or_day(@event), notice: t(".deleted"), status: :see_other
end
```

A failed save renders the page as before, now inside the frame, with status 422: Turbo puts the response in the frame, and the error summary takes focus there.

The completion has two answers:

```ruby
# app/controllers/planner/completions_controller.rb
class Planner::CompletionsController < ApplicationController
  include Planner::EventPages

  def update
    event = Planner::Event.owned_by(Current.user).find(params[:event_id])
    if event.tracks_done?
      event.mark_done(params[:done] == "1")
      event.save!
      flash[:notice] = event.done? ? t(".done", title: event.title) : t(".not_done", title: event.title)
    end
    return redraw_dialog(event) if in_dialog?

    redirect_back_or_to planner_calendar_path, status: :see_other
  end

  private

  # Ticked in the dialog: the page behind refreshes, the details in the dialog are redrawn (morphed, so the
  # focus stays on the checkbox) and the dialog stays open
  def redraw_dialog(event)
    render turbo_stream: [
      turbo_stream.refresh(request_id: nil),
      turbo_stream.update(Planner::EventDialog::FRAME_ID, partial: "planner/events/show_content", locals: {event:}, method: :morph)
    ]
  end
end
```

`turbo_stream.update ... method: :morph` replaces the frame's content by morphing it into place, as the page refreshes do, so the checkbox that has the focus is the same element before and after.

The redraw needs the details of an event as a partial of their own. In the views, the frame is only drawn for a request from the dialog. A full page must not have one, or its forms and links would be captured by it. A helper decides:

```ruby
# app/helpers/planner/events_helper.rb (add at the top)
# In the dialog the page lives in the frame the dialog holds; a full page needs no frame (its own forms and
# links must not be captured by one)
def event_frame(&block) = in_dialog? ? turbo_frame_tag(Planner::EventDialog::FRAME_ID, &block) : capture(&block)
```

Now the views. Every page that can open in the dialog gets the frame, and a heading with the id that names the dialog. `show.html.erb` becomes a frame around a partial:

```erb
<%# app/views/planner/events/show.html.erb %>
<% content_for :title, t(".title", title: @event.title) %>
<%# A tick saves and redirects back here: morphing keeps focus on the checkbox %>
<% turbo_refreshes_with method: :morph, scroll: :preserve %>
<%= event_frame do %>
  <%= render "show_content", event: @event %>
<% end %>
```

And the body of step 9 moves into the partial, the part that a tick redraws:

```erb
<%# app/views/planner/events/_show_content.html.erb %>
<%# The details of an event: a full page, or the content of the dialog. In the dialog there is no way back to
    draw (the dialog closes), and a tick redraws this part %>
<div class="w-full max-w-2xl">
  <%= render Core::UI::PageHeaderComponent.new(id: "dialog-title", title: event.title, back_href: (event_back_href(event) unless in_dialog?), back_label: event_back_label) %>
  <dl class="grid gap-x-6 gap-y-4 sm:grid-cols-[8rem_1fr]">
    <dt class="font-semibold"><%= t("planner.events.show.when") %></dt>
    <dd>
      <%= format_date(event.day) %>
      <% if event.starts_at %>
        <br><%= format_time(event.starts_at, zone: event.time_zone) %>&ndash;<%= format_time(event.ends_at, zone: event.time_zone) %>
      <% else %>
        <br><%= t("core.ui.entry.all_day") %>
      <% end %>
    </dd>
    <% if event.tracks_done? %>
      <dt class="font-semibold"><%= t("planner.events.show.done") %></dt>
      <dd class="flex items-center gap-2">
        <%= completion_check(event) %>
        <% if event.done? %><span><%= t("planner.events.show.done_at_html", time: format_datetime(event.done_at)) %></span><% end %>
      </dd>
    <% end %>
    <% if event.notes.present? %>
      <dt class="font-semibold"><%= t("planner.events.show.notes") %></dt>
      <dd class="whitespace-pre-line wrap-anywhere"><%= event.notes %></dd>
    <% end %>
  </dl>
  <div class="mt-8">
    <%= render(Core::UI::ButtonComponent.new(href: edit_planner_event_path(event, back: back_param))) { t("planner.events.show.edit") } %>
  </div>
</div>
```

The partial cannot use the relative keys of a view (`t(".when")`), so they are written in full. The heading has `id: "dialog-title"`, and the way back is left out in the dialog.

`new.html.erb` and `edit.html.erb` get the same treatment: the `event_frame` around everything, and the heading's id. The new page also leaves the back link out inside the dialog:

```erb
<%# app/views/planner/events/new.html.erb %>
<% content_for :title, t(".title") %>
<%= event_frame do %>
  <div class="w-full max-w-md">
    <%= render Core::UI::PageHeaderComponent.new(id: "dialog-title", title: t(".title"), back_href: (event_back_href(@event) unless in_dialog?), back_label: event_back_label) %>
    <%= render "form", event: @event %>
    <%= render(Core::UI::FormActionsComponent.new) do |actions| %>
      <% actions.with_primary do %>
        <%= render(Core::UI::ButtonComponent.new(type: :submit, form: "event-form")) { t("planner.events.form.submit") } %>
      <% end %>
    <% end %>
  </div>
<% end %>
```

In `edit.html.erb`, wrap the existing content in `<%= event_frame do %> ... <% end %>`, indent it, and add `id: "dialog-title"` to the `PageHeaderComponent`.

The edit page keeps its back link in the dialog: it goes to the event, and the dialog follows it, because the link is inside the frame. Copy [`edit.html.erb`](../files/06-calendar/app/views/planner/events/edit.html.erb) if you prefer.

Only one thing is left: the links. The entries of the calendar and the agenda, and the "New event" button, must be aimed at the frame.

Edit `entry_attributes` in `app/helpers/planner/entries_helper.rb`, adding `link_data` to the first line of the hash:

```ruby
# app/helpers/planner/entries_helper.rb (the first line of entry_attributes's hash)
title: event.title, href: planner_event_path(event, back: request.fullpath), done: event.done?, link_data: {turbo_frame: Planner::EventDialog::FRAME_ID},
```

In both pages, `calendars/show.html.erb` and `agendas/show.html.erb`, make two changes. The "New event" button gets the data attribute:

```erb
<%# app/views/planner/calendars/show.html.erb and agendas/show.html.erb (the New event button) %>
<%= render(Core::UI::ButtonComponent.new(href: new_planner_event_path(back: request.fullpath), data: {turbo_frame: Planner::EventDialog::FRAME_ID})) { t(".new") } %>
```

And the dialog is rendered once, as the last element inside the page's `div`:

```erb
<%# app/views/planner/calendars/show.html.erb and agendas/show.html.erb (the end of the page) %>
  <%= render Core::UI::FrameDialogComponent.new(id: Planner::EventDialog::ID, frame_id: Planner::EventDialog::FRAME_ID) %>
</div>
```

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

Start the server and open Calendar.

Click an event: it opens in a dialog and the calendar stays where it was.
Press Escape: the dialog closes and the focus is on the event again.
Open an event with a done checkbox and tick it with the space bar: the dialog stays open, the details are redrawn, and the page behind shows the change.
Edit an event, save, and see the notice on the page behind.
Press New event, set a start time after the end time and save: the error summary takes focus inside the dialog.

Note that an empty title error is caught in-browser by the `required="required"` attribute, and the summary never appears.

Look at the preview of the dialog in Lookbook too, and at the dialog on a phone: it fills the screen.

Optionally, run `bin/ci`. It passes.

Commit: `Open the events in a dialog over the calendar`.

## 11. More demo events

The week view has most to show when events overlap, and the month has most to show on a day with more than three events. Add four events for the demo user today to the list in `db/seeds.rb`, after "Team lunch": three overlapping, and one in the evening:

```ruby
# db/seeds.rb (in the list of events)
{title: "Planning", days: 0, times: %w[10:00 11:30], tracks_done: true},
{title: "Code review", days: 0, times: %w[10:30 11:00], tracks_done: true},
{title: "Call with the client", days: 0, times: %w[11:00 12:00], tracks_done: true},
{title: "Gym", days: 0, times: %w[18:00 19:00], tracks_done: true},
```

"Planning" overlaps both of the others, and "Code review" and "Call with the client" only touch, so the three make a cluster of two columns: "Planning" in the first, the other two one above the other in the second. "Gym" is alone, but it makes four events today: the month shows three of them and a "+1 more" link.

The seeds delete and recreate the demo user's events on every run (chapter 5), so there is nothing else to change. The seed test does: copy [`test/seeds_test.rb`](../files/06-calendar/test/seeds_test.rb). It has a new example that checks the overlap, and the count of the demo user's events is eight.

```ruby
# test/seeds_test.rb (the new example)
it "gives the demo user three overlapping events today, to try the week view" do
  load_seed_as_development
  demo = User.find_by!(email_address: "demo-user@example.com")
  today = Planner::Event.owned_by(demo).where(day: Date.current).where.not(starts_at: nil).order(:starts_at).to_a
  _(today.size).must_be :>=, 3
  _(today.count { |event| event.starts_at < today.first.ends_at }).must_be :>=, 3
end
```

Run `bin/rails test`, then `bin/rails db:seed` and open the week as `demo-user@example.com`: "Planning" is in the left half of today's column, the other two in the right half.

Optionally, run `bin/ci`. It passes.

Commit: `Seed overlapping demo events`.

## 12. The shape of the other pages

Chapter 2 gave the record pages a shape: the way back under the heading, away from the buttons; the main action in the toolbar under the heading; Save in an actions row at the end of the page, outside the `form` element and tied to it by the `form` attribute.

The event pages follow it, and so do the pages of chapters 3 and 4. Two tests turn the shape of those older pages into a rule.

Copy [`test/controllers/admin/users_controller_test.rb`](../files/06-calendar/test/controllers/admin/users_controller_test.rb) and [`test/controllers/preferences_controller_test.rb`](../files/06-calendar/test/controllers/preferences_controller_test.rb). Each one gains a block, `describe "the shape of the pages"`. For instance:

```ruby
# test/controllers/preferences_controller_test.rb (the new block)
describe "the shape of the page" do
  before { sign_in_as member }

  it "puts the way back right under the heading, before the introduction and the form" do
    get edit_preferences_path
    assert_select "h1 + p a[href='#{root_path}']", text: "Back to home"
    html = response.body
    assert_operator html.index("Back to home"), :<, html.index('id="preferences-form"')
  end

  it "keeps Save outside the form element, in the actions row at the end of the page" do
    get edit_preferences_path
    assert_select "form#preferences-form button[type=submit]", count: 0
    assert_select "div.sm\\:justify-between > button.btn-primary[type=submit][form=preferences-form]", 1
  end
end
```

Run `bin/rails test`. The new examples pass at once: the pages already have the shape, and from now on a change that breaks it fails a test.

Optionally, run `bin/ci`. It passes.

Commit: `Test the shape of the user and preference pages`.

## 13. Final checks

Run `bin/ci`, then do what the tests cannot:

- Run `bin/rails db:seed`, sign in as `demo-user@example.com` and open Calendar. The month shows the demo events, today is marked and, with four events, shows three of them and "+1 more".
- Open the week. The three overlapping events of today are side by side. A line with a dot marks the current time, and the page opened centered on it, or as close as it could get. Press "Next week": the page opens at the top, with the navigation, and there is no line. Press "Today": the page goes back to the week and centers the line again.
- Open the agenda from the sidebar: the same period, as lists. Today's container is at the top of the window, and a line sits between the events that have started and those to come.
- Narrow the window under 640 pixels: the calendar moves to the day, the view switch is gone, and nothing scrolls sideways. Open the agenda month: it fits.
- Change your first day of the week in Preferences: the month starts on Monday, or Sunday.
- Use only the keyboard. Tab through the navigation, the day numbers and the entries; each has a visible focus ring, in the order you read them. Open an event with Enter, press Tab several times: the focus stays inside the dialog. Press Escape: the focus goes back to the entry.
- Tick a done checkbox with the space bar on the calendar, on the agenda and in the dialog. Each time the focus stays on the box and the page does not jump.
- Edit an event in the dialog, save, and read the notice on the page behind. Delete an event from the dialog after the confirmation.
- Open an event page directly, by its address, with `?back=https://example.com` added: the way back is the calendar, not that address.
- Copy the address of an event and open it as another user: you get a not-found page.
- Change the time zone in Preferences to a distant one: an event still shows on its own day, at the time it was created with.
- Switch to the dark theme and look at the month, the week and the dialog.
- Zoom the page to 200% in a window 640 pixels wide, which leaves 320 CSS pixels: nothing is cut off.
- Open the browser's console on every page: no Content Security Policy errors.

## Checkpoint

Where you are: [`files/06-calendar/`](../files/06-calendar/) holds the 82 files of this chapter.

`bin/ci` passes.

A user sees their events as a month, a week and a day, and as an agenda, in their own language, formats and zone.

Overlapping events sit side by side, the current time is marked, events open in a dialog that leaves the page behind alone, and the way back always leads to where the visit began.

Next: [Chapter 7](07-tasks-and-schedule.md) adds tasks and a schedule that draws them with the grids of this chapter.
