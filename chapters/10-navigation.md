# 10 - Navigation

The week and day views of the calendar, and the schedule, draw all 24 hours. A person whose waking hours are between 7:00 and 22:00 scrolls past nine hours they do not use to reach the ones they do, and the page has to guess where to start.

This chapter makes the grids show the hours of a person's day, and report anything they leave out. Each user chooses the first and the last hour of their day on the preferences page. The calendar and the schedule draw those hours by default. A switch in the navigation shows the hours around them, or all of them, and an entry that falls outside the hours on screen is counted in words, with a link to where it is.

Two smaller changes come with it. The preferences page gets groups, because it grows from six settings to eight, and they can be logically separated. And a "Back to top" button joins the sticky header, because a grid of a full week is a long page.

## What you will have at the end

- Two columns on users, `day_start_hour` and `day_end_hour`, with defaults of 7 and 21, checked by the model and by the database.
- A preferences page in three groups, Localization, Day hours and Theme, built with a new `Core::UI::FieldsetComponent`.
- `Core::DaySlice`, which turns the two hours and the `hours` option into the stretches of the day to draw, and an `hours` attribute on `Planner::Calendar::Period` that every link of the period keeps.
- A `Core::UI::TimeGridComponent` that draws only the stretches it is given: entries cut at the edge, a break band between two stretches, a notice in words for the entries that are not drawn, and a line for the current time that follows the clock through the stretches.
- A switch for the hours, "Day hours", "Other hours" and "All hours", in the period navigation of the calendar and the schedule.
- `Core::UI::BackToTopComponent` in the header, which shows when the page heading has scrolled out of sight.
- Tests for all of it, including accessibility checks in both themes and checks at 320 pixels.

## The files for this chapter

Every file this chapter adds or changes is in [`files/10-navigation/`](../files/10-navigation/), at the same path it has in the application: 49 files. The text shows the parts that teach something and links the locale files and most tests. When in doubt, compare your file with the copy there.

The migration file name in the directory carries the timestamp of the original application. Yours will have the timestamp of the day you generate it.

Several files grow over two or more steps: the locale files, the time grid component and its test, the calendar helper and the two system tests of the grid pages. The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter.

The Italian texts: the first time a step adds texts, copy their Italian twins from [`core/it.yml`](../files/10-navigation/config/locales/core/it.yml) (or [`planner/it.yml`](../files/10-navigation/config/locales/planner/it.yml), where the step says so) into your own file, and run `bundle exec i18n-tasks normalize`.

The twins have the same names as the English keys.

## Decisions of this chapter

- The day hours are whole hours, from 0 to 23, and the last hour is shown whole: 7 and 21 show 07:00 to 22:00. The preferences page labels each hour by when it starts, and its hint says so. Both are `NOT NULL`, with defaults of 7 and 21, and the database refuses a start after the end.
- The hours are not a preference of the page but of the address: `?hours=rest` or `?hours=all`. A link keeps them, and anything else is read as the day hours, so a hand-edited address never fails. The default is not written in the address.
- `Core::DaySlice` knows the user's hours and the option, and answers in minutes. The time grid knows nothing about it: it receives stretches, which are plain ranges of minutes, and draws them. The same component serves any caller that wants a part of the day.
- The grid thinks in visible minutes, counted from its first row. The packing of overlapping entries, the rows and the line for the current time work on those, so they did not have to learn about stretches.
- An entry that crosses the edge of a stretch is cut at it and keeps its real times in the text. An entry wholly outside is not drawn and is counted, once, in the strip under the day's heading: "2 entries before 7:00 AM". An entry that ends exactly when the stretch starts, or starts exactly when it ends, is outside. An entry with no length takes one minute, so it can be seen.
- When the hours on screen are the hours around the day hours, they are two stretches in one grid, set apart by a break band exactly one hour tall. The band is decoration, so it is hidden from assistive technology; the switch and the notices carry the meaning. An entry that spans the hidden middle covers the band.
- The page opens on the line for the current time only when the address has no date (the rule of chapter 6) and the line is drawn. Otherwise the grid opens at the top, where the navigation is. "All hours" is no exception: it opens at the top too.
- The switch is a second tab list at the far end of the line of the views, inside the one navigation, with a label of its own. It is absent in the month, and for a person whose day hours are the whole day, since all three choices would look the same.
- The month and the agenda lists are not affected: they have no hours.
- "Back to top" appears when the page heading has gone under the sticky header, which is when the controls below it are leaving the screen too. A page without a heading counts after 200 pixels of scrolling. It is invisible, not hidden, so the header does not move when it shows, and it is out of the tab order and of the accessibility tree meanwhile. The jump is instant, and focus lands on the page heading, as after a visit.

---

## 1. Day hours on users

A user has two numbers: the first hour of their day, and the last. Everything else in this chapter reads them.

Start with the tests.

Copy [`test/models/user_preferences_test.rb`](../files/10-navigation/test/models/user_preferences_test.rb). It is the file of chapter 4, with a new block at the end:

```ruby
# test/models/user_preferences_test.rb (the new block)
describe "day hours" do
  it "are 7 and 21 until chosen" do
    user = User.new
    _([user.day_start_hour, user.day_end_hour]).must_equal [7, 21]
  end

  {day_start_hour: [24, -1, 7.5, nil], day_end_hour: [24, -1, 7.5, nil]}.each do |attribute, values|
    values.each do |value|
      it "reject #{attribute} = #{value.inspect}" do
        user.public_send(:"#{attribute}=", value)
        _(user).wont_be :valid?
        _(user.errors[attribute]).wont_be :empty?
      end
    end
  end

  it "reject an end before the start, on the end" do
    user.assign_attributes(day_start_hour: 12, day_end_hour: 10)
    _(user).wont_be :valid?
    _(user.errors[:day_end_hour]).wont_be :empty?
  end

  it "are refused by the database as well" do
    [{day_start_hour: 24}, {day_end_hour: -1}, {day_start_hour: 12, day_end_hour: 10}].each do |attributes|
      _ { user.update_columns(attributes) }.must_raise ActiveRecord::StatementInvalid
    end
  end
end
```

The file has two more examples: one hour (start equal to end) is valid, and so is the whole day, 0 to 23.

The loop is data again, as in chapter 4: a row for each value, no conditions. The last example skips the model with `update_columns` to prove that the database says no too.

Run it:

```bash
bin/rails test test/models/user_preferences_test.rb
```

The new examples fail: `day_start_hour` does not exist.

Generate the migration:

```bash
bin/rails generate migration AddDaySliceToUsers
```

Replace its contents:

```ruby
# db/migrate/20261009175000_add_day_slice_to_users.rb
class AddDaySliceToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :day_start_hour, :integer, null: false, default: 7
    add_column :users, :day_end_hour, :integer, null: false, default: 21
    add_check_constraint :users, "day_start_hour BETWEEN 0 AND 23", name: "chk_users_day_start_hour"
    add_check_constraint :users, "day_end_hour BETWEEN 0 AND 23", name: "chk_users_day_end_hour"
    add_check_constraint :users, "day_start_hour <= day_end_hour", name: "chk_users_day_hours_order"
  end
end
```

Unlike the preferences of chapter 4, these have no "automatic" value: a grid needs a first and a last hour, so the columns are never empty, and a new user starts with 7 and 21.

Run `bin/rails db:migrate`, then `bin/rails db:rollback` and `bin/rails db:migrate` again. `db/schema.rb` must be the same as after the first migration.

Add the validations to the concern, inside the `included` block, after the last `validates`. A private method goes after the block:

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
    validates :day_start_hour, :day_end_hour, numericality: {only_integer: true, in: 0..23}
    validate :day_hours_in_order
  end

  private

  # The last hour shown cannot come before the first. Only checked when both
  # are whole numbers: otherwise the validation above has already said what is
  # wrong.
  def day_hours_in_order
    return unless day_start_hour.is_a?(Integer) && day_end_hour.is_a?(Integer)

    errors.add(:day_end_hour, :before_start) if day_end_hour < day_start_hour
  end
end
```

The second validation only runs when both are whole numbers. For anything else, the first has already said what is wrong, and a comparison with `nil` would raise.

The error message is new. In `config/locales/core/en.yml`:

```yaml
# config/locales/core/en.yml (merge in)
en:
  activerecord:
    attributes:
      user:
        day_end_hour: Last hour shown
        day_start_hour: First hour shown
    errors:
      models:
        user:
          attributes:
            day_end_hour:
              before_start: cannot be before the first hour shown
```

Copy the Italian twins and normalize.

Run `bin/rails test test/models/user_preferences_test.rb`. It passes.

Optionally, run `bin/ci`.

Commit: `Day hours on users`.

## 2. The preferences page in groups

The preferences page now has eight fields in a row. Group them by what they are about: Localization (five fields), Day hours (the two new ones) and Theme (one).

A group of related fields is a `fieldset` with a `legend`. Assistive technology announces the legend with each field inside it, so a person who tabs into "Last hour shown" hears that it belongs to "Day hours". There is no component for it yet, so this step makes one.

Start with the tests.

Copy [`test/components/core/ui/fieldset_component_test.rb`](../files/10-navigation/test/components/core/ui/fieldset_component_test.rb). It checks that the content is under the legend, that a hint is linked to the group by `aria-describedby`, and that a group without a hint has no description.

Copy [`test/controllers/preferences_controller_test.rb`](../files/10-navigation/test/controllers/preferences_controller_test.rb). It gains four examples: the page has the three groups, and 24 options in each hour field; the options hold plain text and no markup; the day hours are stored; an end before the start answers 422 with the error summary, and stores nothing.

Copy [`test/system/preferences_test.rb`](../files/10-navigation/test/system/preferences_test.rb). It gains one example: the three groups are on the page in English with the light theme and in Italian with the dark one, and the page has no accessibility violations in either.

The hour options need a plain-text version of the time helper.

Copy [`test/helpers/core/date_time_helper_test.rb`](../files/10-navigation/test/helpers/core/date_time_helper_test.rb), which gains one example for `format_time_text`.

Run the four files:

```bash
bin/rails test test/components/core/ui/fieldset_component_test.rb test/controllers/preferences_controller_test.rb test/helpers/core/date_time_helper_test.rb
bin/rails test test/system/preferences_test.rb
```

They fail.

Create the component:

```ruby
# app/components/core/ui/fieldset_component.rb
# A titled set of related fields. It is a native fieldset, so assistive
# technology announces the legend with each field inside it.
#
# The hint describes the whole group; give the group an id to link it.
class Core::UI::FieldsetComponent < ApplicationComponent
  def initialize(legend:, hint: nil, id: nil)
    @legend = legend
    @hint = hint
    @id = id
  end

  def call
    tag.fieldset(class: "mb-6", id: @id, "aria-describedby": (hint_id if @hint)) do
      safe_join([
        tag.legend(@legend, class: "mb-2 text-lg font-semibold"),
        (tag.p(@hint, id: hint_id, class: "mb-2 text-sm text-base-content/80") if @hint),
        content
      ].compact)
    end
  end

  private

  def hint_id = "#{@id || "fieldset"}_hint"
end
```

The `id` is optional. The group links to its hint by id, so the group's id is the base of the hint's: `day_hours_hint`.

Copy the preview, [`test/components/previews/core/ui/fieldset_component_preview.rb`](../files/10-navigation/test/components/previews/core/ui/fieldset_component_preview.rb), and open it in Lookbook.

The helper that formats a time wraps its result in a `<time>` element. An `<option>` cannot hold one, and a sentence that is translated as a whole, as the notices of step 4 will be, cannot either. Split the plain text out of `format_time`, in `app/helpers/core/date_time_helper.rb`:

```ruby
# app/helpers/core/date_time_helper.rb
def format_time(time, zone: nil)
  local = time.in_time_zone(zone || Time.zone)
  # The text is told the zone again: left alone it would convert to the
  # viewer's.
  tag.time(format_time_text(local, zone: local.time_zone), datetime: local.iso8601)
end

# Plain text, to put a time inside a sentence that is translated as a whole.
def format_time_text(time, zone: nil)
  time.in_time_zone(zone || Time.zone).strftime(time_pattern)
end
```

The hour choices use it, in `app/helpers/preferences_helper.rb`:

```ruby
# app/helpers/preferences_helper.rb (above time_zone_choices)
# The hours of the day, written the way the grids write them. The value is
# the whole hour.
def hour_choices
  (0..23).map { |hour| [format_time_text(Time.utc(2000, 1, 1, hour), zone: "UTC"), hour] }
end
```

The labels follow the user's clock: "7:00 AM" for one person and "07:00" for another.

In `app/controllers/preferences_controller.rb`, let the two new fields through:

```ruby
# app/controllers/preferences_controller.rb (in preferences_params)
params.expect(user: [:locale, :date_format, :first_weekday, :time_format, :time_zone, :theme, :day_start_hour, :day_end_hour])
```

Now the page. Wrap the five fields about language and time in a `Localization` group, add the `Day hours` group after them, and wrap the theme field in a group of its own:

```erb
<%# app/views/preferences/edit.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full max-w-md">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title"), back_href: root_path, back_label: t("preferences.back")) %>
  <p class="mb-6"><%= t(".intro") %></p>
  <%= form_with model: @user, url: preferences_path, method: :patch, id: "preferences-form" do |form| %>
    <%= render Core::UI::ErrorSummaryComponent.new(record: @user) %>
    <%= render(Core::UI::FieldsetComponent.new(legend: t(".groups.localization"))) do %>
      <%= render Core::UI::FieldComponent.new(form:, attribute: :locale, label: User.human_attribute_name(:locale), as: :select, choices: locale_choices) %>
      <%= render Core::UI::FieldComponent.new(form:, attribute: :date_format, label: User.human_attribute_name(:date_format), as: :select, choices: date_format_choices, hint: t(".date_format_hint")) %>
      <%= render Core::UI::FieldComponent.new(form:, attribute: :first_weekday, label: User.human_attribute_name(:first_weekday), as: :select, choices: weekday_choices) %>
      <%= render Core::UI::FieldComponent.new(form:, attribute: :time_format, label: User.human_attribute_name(:time_format), as: :select, choices: time_format_choices) %>
      <%= render Core::UI::FieldComponent.new(form:, attribute: :time_zone, label: User.human_attribute_name(:time_zone), as: :select, choices: time_zone_choices) %>
    <% end %>
    <%= render(Core::UI::FieldsetComponent.new(legend: t(".groups.day_hours"), hint: t(".day_hours_hint"), id: "day_hours")) do %>
      <%= render Core::UI::FieldComponent.new(form:, attribute: :day_start_hour, label: User.human_attribute_name(:day_start_hour), as: :select, choices: hour_choices) %>
      <%= render Core::UI::FieldComponent.new(form:, attribute: :day_end_hour, label: User.human_attribute_name(:day_end_hour), as: :select, choices: hour_choices) %>
    <% end %>
    <%= render(Core::UI::FieldsetComponent.new(legend: t(".groups.theme"))) do %>
      <%= render Core::UI::FieldComponent.new(form:, attribute: :theme, label: User.human_attribute_name(:theme), as: :select, choices: theme_choices) %>
    <% end %>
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

The texts, in `config/locales/core/en.yml`, under `preferences.edit`:

```yaml
# config/locales/core/en.yml (merge in, under preferences.edit)
day_hours_hint: The grids show your day from the start of the first hour to the end of the last hour. Each hour is labeled by when it starts.
groups:
  day_hours: Day hours
  localization: Localization
  theme: Theme
```

Add the Italian twins and normalize.

Run the tests of this step again. They pass. Optionally, run `bin/ci`.

Open the preferences page, with the server running. Three groups, with the hint under "Day hours". Choose 9:00 for the first hour and 12:00 for the last, and save. Choose an end before the start: the error summary appears, the field is marked, and nothing is saved.

Commit: `Preferences in groups, with day hours`.

## 3. The day slice, and the hours in the period

Two small objects before the grid. One answers "which minutes of the day do I draw?", from the user's hours and the `hours` option. The other carries the option through every link of a calendar page.

Start with the tests.

Copy [`test/models/core/day_slice_test.rb`](../files/10-navigation/test/models/core/day_slice_test.rb). It checks that:

- the day hours are the default, with the end hour included: 7 and 21 give minutes 420 to 1320,
- `rest` gives the minutes before and after, two ranges, and drops the one that would be empty,
- with day hours of 0 to 23, `rest` has no minutes and the slice offers no choice,
- `all` gives the whole day,
- one single hour is valid,
- anything unreadable, including a different case, is the day hours,
- `other` points from the day hours to the rest, and from the rest and from all back to the day hours.

Copy [`test/models/planner/calendar/period_test.rb`](../files/10-navigation/test/models/planner/calendar/period_test.rb). It gains a block on `hours`: the day hours are the default, and leave the address as it was; any other value shows in the address, and survives `previous`, `next` and `with_view`; `with_hours` changes it.

Run both files. They fail.

The slice:

```ruby
# app/models/core/day_slice.rb
# Which hours of the day a time grid shows: the user's day hours, the hours
# around them, or all of them.
#
# The end hour is shown whole: 7 and 21 show 07:00 to 22:00. Answers are
# minutes from midnight. Anything unreadable is read as the day hours.
class Core::DaySlice
  MODES = %w[day rest all].freeze
  DAY_MINUTES = 24 * 60

  attr_reader :start_hour, :end_hour, :mode

  def initialize(start_hour:, end_hour:, mode: nil)
    @start_hour = start_hour
    @end_hour = end_hour
    @mode = MODES.include?(mode.to_s) ? mode.to_s : "day"
    freeze
  end

  # Ranges of minutes that end where the next one begins, in order. The hours
  # around the day hours are two ranges, or one, or none when the day hours
  # cover the whole day.
  def segments
    case mode
    when "all" then [0...DAY_MINUTES]
    when "rest" then [0...first_minute, last_minute...DAY_MINUTES].reject { |range| range.size.zero? }
    else [first_minute...last_minute]
    end
  end

  # The switch has nothing to offer when day, rest and all look the same.
  def modes = whole_day? ? [] : MODES

  # Where to look for the entries that are not drawn: in the hours around the
  # day hours, or, when those are what is drawn, in the day hours.
  def other = (mode == "rest") ? "day" : "rest"

  private

  def first_minute = start_hour * 60

  def last_minute = (end_hour + 1) * 60

  def whole_day? = first_minute.zero? && last_minute == DAY_MINUTES
end
```

It answers in minutes, in ranges that exclude their end (`7 * 60...22 * 60`), so that two stretches that touch share an edge without sharing a minute. It does not mention the Planner: it belongs to Core, and another module could use it.

The period carries the option. Three changes in `app/models/planner/calendar/period.rb`:

```ruby
# app/models/planner/calendar/period.rb (the reader and initialize)
attr_reader :view, :views, :date, :first_weekday, :hours

# views: the views this page offers (the schedule has two); default: the one
# used for anything else.
#
# hours: which hours of the day the time grids show (Core::DaySlice::MODES),
# the day hours when it is unreadable.
def initialize(view:, date:, first_weekday:, today:, views: VIEWS, default: :month, hours: nil)
  @views = views
  @default = default
  @view = views.find { |candidate| candidate.to_s == view.to_s } || default
  @date = parse(date) || today
  @first_weekday = first_weekday
  @hours = Core::DaySlice::MODES.include?(hours.to_s) ? hours.to_s : "day"
  freeze
end
```

```ruby
# app/models/planner/calendar/period.rb (the methods that build another period)
def with_view(new_view) = self.class.new(view: new_view, date:, first_weekday:, today: date, views:, default: @default, hours:)

def with_hours(new_hours) = self.class.new(view:, date:, first_weekday:, today: date, views:, default: @default, hours: new_hours)

# The hours are in the address only when they are not the default.
def to_params = {view: view.to_s, date: date.iso8601, hours: (hours unless hours == "day")}.compact
```

And in `shifted`, the last line passes it on:

```ruby
# app/models/planner/calendar/period.rb (the last line of shifted)
self.class.new(view:, date: moved, first_weekday:, today: date, views:, default: @default, hours:)
```

Every link on a calendar page is made from `to_params`, `with_view` and `shifted`, so none needs to know about hours. Dropping the default with `compact` keeps the address as short as before.

Run the two files. They pass. Optionally, run `bin/ci`.

Commit: `Day slice and the hours option`.

## 4. The time grid draws only the hours it is given

This is the largest step of the chapter. The grid learns to draw a part of the day, and says what it left out.

The component takes two new options:

- `segments:` the stretches to draw, as ranges of minutes from midnight. All of the day by default, so every caller that exists keeps working.
- `outside_href:` a lambda from a date to an address, where the hours that are not drawn can be seen. Without it, the notice is plain text.

Everything inside works in visible minutes. With the day hours, 07:00 is visible minute 0. With the hours around them, 22:00 is visible minute 480, since the break takes 60 minutes between the two stretches and the first stretch has 420.

Start with the tests.

Copy [`test/components/core/ui/time_grid_component_test.rb`](../files/10-navigation/test/components/core/ui/time_grid_component_test.rb).

Four examples of the old file change, and a new block, "showing only some hours", is added:

- One new scroll example covers a current time in hidden hours: the page stays at the top.
- The examples about the line for the current time look for `now-line`, which is the name of the new controller.
- The new block checks that:
  - only the hours of the stretch are labeled, and the grid is as tall as they are,
  - an entry that crosses the first or the last edge is cut at it, and its text keeps both real times,
  - an entry wholly outside is not drawn, and is counted in words, once per kind,
  - the notice links to the other hours when it is told where, and is plain text when it is not,
  - the edges are exact: an entry that ends when the stretch starts, or starts when it ends, is outside; a point in time at the start is inside,
  - an all-day entry is never counted as outside,
  - two stretches have a break between them, which an entry spanning the middle covers, and an entry in the middle is counted as "between",
  - one stretch alone has no break, and neither have two that touch,
  - no stretches at all draw the whole day,
  - the line for the current time gets the stretches, so the script can follow the clock through them.

Run it:

```bash
bin/rails test test/components/core/ui/time_grid_component_test.rb
```

Most of the new examples fail.

Now the component. The header comment grows, to say what the new options do, and `initialize` takes them:

```ruby
# app/components/core/ui/time_grid_component.rb (excerpt)
# One to seven days side by side on a 15-minute row grid, at every width (a
# phone shows one day; the calendar page decides).
#
# Overlaps are packed into columns by Core::ColumnPacking; each cluster of
# overlapping entries is its own subgrid.
#
# Placement is done with safelisted utility classes (see application.css),
# never an inline style.
#
# It draws only the stretches of the day it is given (segments, ranges of
# minutes). Two stretches are set apart by a break band one hour tall.
#
# Everything is placed in visible minutes, counted from the first visible row,
# the break included. An entry that crosses the edge of a stretch is clipped to
# it. One that is wholly outside is not drawn but counted, and the strip under
# the day's heading says so in words.
class Core::UI::TimeGridComponent < ApplicationComponent
  SLOT_MINUTES = 15
  DAY_MINUTES = Core::DaySlice::DAY_MINUTES
  BREAK_MINUTES = 60

  Slotted = Data.define(:attributes, :from, :to)
  Cluster = Data.define(:first_row, :rows, :columns, :placements)
  DayView = Data.define(:date, :column, :entries, :all_day, :result, :clusters, :today, :outside)
  Stretch = Data.define(:range, :offset)

  # days: 1 to 7 of [{date:, entries: [{title:, href:, from:, to:, starts_at:, ends_at:, time_zone:, done:, check:}]}];
  # from/to are minutes from midnight in the entry's own zone, nil for an
  # all-day entry;
  #
  # now: the current time in the viewer's zone; today's column then gets a line
  # that a script moves along;
  #
  # scroll: whether the grid scrolls by itself when the page opens. The caller
  # turns it off for a page asked for by date, so that moving between periods
  # leaves the page at the top, with the navigation;
  #
  # segments: the stretches of the day to draw, as ranges of minutes from
  # midnight (all of it by default);
  #
  # outside_href: ->(date) { href }, where the hours that are not drawn can be
  # seen, for the notice of hidden entries
  def initialize(days:, today:, agenda_href:, now: nil, scroll: true, segments: [0...DAY_MINUTES], outside_href: nil)
    @days = days
    @today = today
    @now = now
    @scroll = scroll
    @agenda_href = agenda_href
    @segments = segments.presence || [0...DAY_MINUTES]
    @outside_href = outside_href
  end
```

`DaySlice` is mentioned only for `DAY_MINUTES`, the length of a day. The component works with ranges, and a caller that does not use `DaySlice` can pass any.

Next, the stretches, and how a minute of the day becomes a visible minute:

```ruby
# app/components/core/ui/time_grid_component.rb (excerpt)
  # The stretches, each with where it starts among the visible minutes.
  # A break sits between two that do not touch.
  def stretches
    @stretches ||= begin
      offset = 0
      @segments.each_with_index.map do |range, index|
        offset += BREAK_MINUTES if index > 0 && range.begin > @segments[index - 1].end
        Stretch.new(range:, offset:).tap { offset += range.size }
      end
    end
  end

  def total_minutes = stretches.last.then { |stretch| stretch.offset + stretch.range.size }

  def total_rows = total_minutes / SLOT_MINUTES

  # An entry without an end, or ending when it starts, still takes a minute:
  # it must be seen.
  def entry_end(entry) = [entry[:to] || entry[:from], entry[:from] + 1].max

  def shown?(entry) = @segments.any? { |range| entry[:from] < range.end && entry_end(entry) > range.begin }

  # A minute in a hidden stretch moves to the edge of the next stretch that is
  # drawn (when it starts an entry) or of the last one (when it ends one).
  def visible_from(minute)
    stretch = stretches.find { |candidate| minute < candidate.range.end }
    stretch ? stretch.offset + [minute - stretch.range.begin, 0].max : total_minutes
  end

  def visible_to(minute)
    stretch = stretches.rfind { |candidate| minute > candidate.range.begin }
    stretch ? stretch.offset + [minute, stretch.range.end].min - stretch.range.begin : 0
  end
```

`stretches` gives each range its `offset`, the visible minute where it starts. A break sits between two stretches that do not touch, and adds 60 minutes to the offset of the second. `shown?` says whether any part of an entry is inside a stretch. `visible_from` and `visible_to` turn the start and the end of an entry into visible minutes, and an edge that falls in a hidden stretch moves to the edge of the next one that is drawn, which is what cuts the entry.

Then the day. The entries that are shown are packed as before, in visible minutes; the rest are counted:

```ruby
# app/components/core/ui/time_grid_component.rb (excerpt)
  def day_views
    @days.each_with_index.map do |day, index|
      timed = day[:entries].select { |entry| entry[:from] }
      drawn, hidden = timed.partition { |entry| shown?(entry) }
      slotted = drawn.map { |entry| Slotted.new(entry, *snapped(visible_from(entry[:from]), visible_to(entry_end(entry)))) }
      result = Core::ColumnPacking.call(slotted)
      DayView.new(date: day[:date], column: index + 2, entries: day[:entries], all_day: day[:entries].reject { |entry| entry[:from] },
        result:, clusters: clusters(result), today: day[:date] == @today, outside: outside_notes(day[:date], hidden))
    end
  end
```

The gutter, the break rows and the notices:

```ruby
# app/components/core/ui/time_grid_component.rb (excerpt)
  # What sits in the gutter, top to bottom: an hour label, or the break.
  def gutter
    stretches.each_with_index.flat_map do |stretch, index|
      previous = stretches[index - 1] if index > 0
      lead = (previous && stretch.offset > previous.offset + previous.range.size) ? [:break] : []
      lead + (stretch.range.begin / 60...(stretch.range.end + 59) / 60).to_a
    end
  end

  # The first row (counting from 1, within the hours) of each break.
  def break_rows
    stretches.each_cons(2).filter_map do |before, after|
      (before.offset + before.range.size) / SLOT_MINUTES + 1 if after.offset > before.offset + before.range.size
    end
  end

  # [[:before, 2, href], ...]: the timed entries that are not drawn, grouped by
  # where they are.
  def outside_notes(date, hidden)
    hidden.group_by { |entry| outside_kind(entry) }.map do |kind, entries|
      [kind, entries.size, @outside_href&.call(date)]
    end.sort_by { |kind, _, _| %i[before between after].index(kind) }
  end

  def outside_kind(entry)
    if entry_end(entry) <= @segments.first.begin then :before
    elsif entry[:from] >= @segments.last.end then :after
    else :between
    end
  end

  def outside_note(kind, count, href)
    text = outside_text(kind, count)
    href ? link_to(text, href, class: "link inline-flex min-h-6 items-center") : text
  end

  # The sentence is translated whole, with the times in it.
  def outside_text(kind, count)
    first, last = @segments.first, @segments.last
    times = case kind
    when :before then {time: hour_text(first.begin / 60)}
    when :after then {time: hour_text(last.end / 60)}
    else {from: hour_text(first.end / 60), to: hour_text(@segments.second.begin / 60)}
    end
    t("core.ui.time_grid.outside.#{kind}", count:, **times)
  end
```

`outside_text` builds the whole sentence in the translation, with the times in it, because "before 7:00 AM" cannot be assembled from words in every language. That is why the times come from `format_time_text`, plain text, and not from `format_time`.

The last part decides where the page opens, and gives the line the stretches:

```ruby
# app/components/core/ui/time_grid_component.rb (excerpt)
  # What the grid does by itself when the page opens: scroll so that the
  # current time is centered, if scrolling is allowed, today is shown and the
  # time is in one of the stretches. Otherwise nothing, and the page stays at
  # the top.
  #
  # The line hides itself while the clock is in a hidden stretch and shows when
  # it moves into one.
  def scroll_mode
    (@scroll && @now && @days.any? { |day| day[:date] == @today } && now_visible?) ? "now" : "none"
  end

  def now_visible? = @segments.any? { |range| range.cover?(now_minutes) }

  def now_minutes = @now.hour * 60 + @now.min

  # [[from, to, offset], ...]: for the script that places the line.
  def now_segments = stretches.map { |stretch| [stretch.range.begin, stretch.range.end, stretch.offset] }

  def rendered_at_ms = (@now.to_f * 1000).round
```

The rest of the file (`snapped`, `clusters`, `slot_from`, `slot_to`, and the helpers of the cards) is the file you have, with `SLOTS`, the constant for 96 rows, replaced by `total_rows`. Copy the whole file from [`files/10-navigation/app/components/core/ui/time_grid_component.rb`](../files/10-navigation/app/components/core/ui/time_grid_component.rb) to be sure of it.

The template changes in five places. The grid has no fixed number of rows any more: the rows are created as entries need them, 1.5 rem each, and the gutter, the days and the columns span `total_rows`:

```erb
<%# app/components/core/ui/time_grid_component.html.erb %> (excerpt)
<div data-controller="grid-scroll" data-grid-scroll-mode-value="<%= scroll_mode %>"
  class="grid <%= single_day? ? "grid-cols-[3.5rem_minmax(0,1fr)]" : "grid-cols-[3.5rem_repeat(7,minmax(0,1fr))]" %> grid-rows-[auto_auto] auto-rows-[1.5rem] gap-x-0.5">
  <div aria-hidden="true" class="grid grid-rows-subgrid col-start-1 row-start-3 row-span-<%= total_rows %> text-xs text-base-content/80">
    <% gutter.each do |item| %>
      <% if item == :break %>
        <div class="row-span-4 text-center" data-break>…</div>
      <% else %>
        <div class="row-span-4 scroll-mt-20" data-hour="<%= item %>"><%= hour_label(item) %></div>
      <% end %>
    <% end %>
  </div>
```

The notices go in the strip under the day's heading, with the all-day entries and the "+N more" link:

```erb
<%# app/components/core/ui/time_grid_component.html.erb %> (excerpt)
          <% view.outside.each do |kind, count, href| %>
            <li class="text-xs text-base-content/80" data-outside="<%= kind %>"><%= outside_note(kind, count, href) %></li>
          <% end %>
```

The break band, and the line for the current time, which gets the stretches and the total:

```erb
<%# app/components/core/ui/time_grid_component.html.erb %> (excerpt)
      <ul class="relative grid grid-rows-subgrid grid-cols-1 row-start-3 row-span-<%= total_rows %> bg-[repeating-linear-gradient(to_bottom,transparent_0,transparent_5.9rem,var(--color-base-300)_5.9rem,var(--color-base-300)_6rem)]">
        <% break_rows.each do |row| %>
          <li aria-hidden="true" class="row-start-<%= row %> row-span-4 border-y border-dashed border-base-content/40 bg-base-200" data-break></li>
        <% end %>
        <% if view.today && @now %>
          <%# Placed by the script (an inline style would be refused by the CSP); invisible until then %>
          <li aria-hidden="true" class="pointer-events-none invisible absolute inset-x-0 z-10 border-t-2 border-primary before:absolute before:-top-[5px] before:-start-1 before:size-2 before:rounded-full before:bg-primary"
            data-controller="now-line" data-now-line-minutes-value="<%= now_minutes %>" data-now-line-rendered-at-value="<%= rendered_at_ms %>"
            data-now-line-segments-value="<%= now_segments.to_json %>" data-now-line-total-value="<%= total_minutes %>"></li>
        <% end %>
```

The rest of the template is the one you have, with `row-span-96` and `row-span-98` replaced by `<%= total_rows %>` and `<%= total_rows + 2 %>`.

Copy the whole file from [`files/10-navigation/app/components/core/ui/time_grid_component.html.erb`](../files/10-navigation/app/components/core/ui/time_grid_component.html.erb).

The classes of the rows come from the list in `app/assets/tailwind/application.css`, which already has `row-start-1` to `row-start-97` and `row-span-1` to `row-span-98`. The largest grid, the hours around the day hours with an hour of break, is 96 rows at most.

Two JavaScript controllers. The line for the current time moves along the day column by a percentage. In a grid that draws only some hours, that percentage is different, so it gets a controller of its own, a subclass of the one you have:

```javascript
// app/javascript/controllers/now_line_controller.js
import NowMarker from "controllers/now_marker_controller"

// The current time in a grid that draws only some hours of the day.
//
// The minute is mapped to its place among the visible stretches, and the line
// is hidden while the clock is in a hidden one. `segments` holds
// [from, to, offset] in minutes: where a stretch is in the day and where it
// starts among the visible minutes.
export default class extends NowMarker {
  static values = {
    minutes: Number,
    renderedAt: Number,
    segments: Array,
    total: Number
  }

  move(minutes) {
    const stretch = this.segmentsValue.find(
      ([from, to]) => minutes >= from && minutes < to
    )
    this.element.hidden = !stretch
    if (!stretch) return

    const [from, , offset] = stretch
    this.element.style.top = `${((offset + minutes - from) / this.totalValue) * 100}%`
  }
}
```

`move` is the method that the base class lets subclasses replace. The server still sends the real minute of the day, and the line finds in which stretch it is. In a hidden stretch the line hides itself, and it shows again when the clock moves on.

The scroll controller is simpler, since there is one thing to do, and does it only in the `now` mode. It also waits for the line, up to a second, because the line places itself when its own controller connects, and that can happen after this one:

```javascript
// app/javascript/controllers/grid_scroll_controller.js
import { Controller } from "@hotwired/stimulus"

// When the page is shown (a visit, not a refresh) in the "now" mode, it
// scrolls to the current time, centered. In any other mode it stays where the
// browser puts it.
export default class extends Controller {
  static values = { mode: String }

  connect() {
    requestAnimationFrame(() => this.scroll())
  }

  // The line places itself when its own controller connects, which can be
  // after this one (modules load one by one). Until then it is invisible and
  // not where it will be, so wait for it, for a second at most.
  scroll(attempt = 0) {
    if (this.modeValue !== "now") return

    const line = this.element.querySelector("[data-controller~=now-line]")
    if (line?.classList.contains("invisible") && attempt < 60) {
      requestAnimationFrame(() => this.scroll(attempt + 1))
      return
    }
    line?.scrollIntoView({ block: "center" })
  }
}
```

The pages' system tests look for the old controller. In `test/system/planner/calendar_test.rb` and `test/system/planner/schedule_test.rb`, replace `now-marker` with `now-line` everywhere (eight lines in the first, two lines in the second).

The texts of the notices, in `config/locales/core/en.yml`, under `core.ui.time_grid`:

```yaml
# config/locales/core/en.yml (under core.ui.time_grid)
outside:
  after:
    one: 1 entry after %{time}
    other: "%{count} entries after %{time}"
  before:
    one: 1 entry before %{time}
    other: "%{count} entries before %{time}"
  between:
    one: 1 entry between %{from} and %{to}
    other: "%{count} entries between %{from} and %{to}"
```

Add the Italian twins and normalize.

The component builds the key inside `t()` from the kind (`before`, `between`, `after`), one interpolated part that `i18n-tasks` follows.

The previews: copy [`test/components/previews/core/ui/time_grid_component_preview.rb`](../files/10-navigation/test/components/previews/core/ui/time_grid_component_preview.rb). It gains `day_hours`, `other_hours` and `day_hours_single_day`, with entries before, across and after the edges.

Run the tests of the component. They pass. Optionally, run `bin/ci`.

Open Lookbook and look at the three new previews, and at `short_cards` again.

In `day_hours`, "Early run" (6:30 to 7:30) begins at the top of the grid and is two rows tall instead of four, with its real times in the text, and "Night deploy" (21:30 to 23:00) is cut at the bottom the same way. "Alarm" and "Call with Tokyo" are not drawn, and the strip under their day says so.

In `other_hours`, the break band is visible between the hours before 7:00 and the hours after 22:00. "Early run" and "Night deploy" end and begin at the band. "Standup" and "Dentist", which are in the hidden middle, are counted and not drawn.

Commit: `Time grid draws only the hours it is given`.

## 5. A place for a second choice in the period navigation

The hours switch goes in the navigation you already have: the views at the start of the first line, the hours at the far end of it, and the steps on the second line. The navigation gets a slot for it.

Start with the tests.

Copy [`test/components/core/ui/period_nav_component_test.rb`](../files/10-navigation/test/components/core/ui/period_nav_component_test.rb).

It gains two examples in its layout block: with an aside, it sits on the first line, after the views and before the steps; without one, the first line has one list only.

Run it. The first new example fails.

Edit `app/components/core/ui/period_nav_component.rb`:

```ruby
# app/components/core/ui/period_nav_component.rb (the top of the class)
# The aside, when there is one, is a second choice about what is shown (the
# hours of the day, on the pages with a time grid). It sits at the other end of
# the line of the views.
class Core::UI::PeriodNavComponent < ApplicationComponent
  renders_one :aside
```

```ruby
# app/components/core/ui/period_nav_component.rb (call)
# Two lines. First the choices about what is shown: the views, and the aside
# at the other end. Then the way through time: previous, today, next.
def call
  tag.nav(class: "mb-4 flex flex-col gap-2", "aria-label": @label) do
    safe_join([tag.div(safe_join([view_switch, aside].compact), class: "flex flex-wrap items-center justify-between gap-2"),
      steps])
  end
end
```

`renders_one` declares a slot, a place that the caller fills. `justify-between` puts the views and the aside at the two ends of the line; with only one of them, it stays at the start, as it was.

Run the test. It passes. Optionally, run `bin/ci`.

Commit: `An aside in the period navigation`.

## 6. The calendar and the schedule show the day hours

Now the pages use all of it. The controllers hand the `hours` option to the period, the helper turns the user's hours and the option into what the grid needs, and the navigation shows the switch.

Start with the tests.

Copy [`test/support/day_slice_examples.rb`](../files/10-navigation/test/support/day_slice_examples.rb).

It is a module with the examples that the calendar's week and day views and the schedule share, since the two pages behave the same. The file starts with a comment that says what a test that includes it has to define: `visit_grid(view, **params)` and `make_timed(title, from, to)`.

The examples check that:

- the day hours are the default, in the week and in the day view,
- `hours=rest` draws the hours around them with a break, and `hours=all` draws all 24,
- the switch marks the current choice with `aria-current`, and the links keep the date,
- the links of the period (next, a view, today) keep `hours=rest`,
- an unknown value shows the day hours,
- there is no switch when the day hours are the whole day,
- an entry outside has a notice, with a link that opens `hours=rest` on the same date and shows it,
- the hours follow the user's setting,
- the line for the current time is shown only while the clock is in the hours on screen, is placed among the stretches, and survives a refresh in place,
- all three choices have no accessibility violations in both themes, and fit 320 pixels.

Copy the two system tests: [`calendar_test.rb`](../files/10-navigation/test/system/planner/calendar_test.rb) and [`schedule_test.rb`](../files/10-navigation/test/system/planner/schedule_test.rb). Each includes the module and defines the two methods. In the calendar test, the examples that count on a grid of 24 hours (where the page opens, the line for the current time) now ask for `hours: "all"`: they are about the clock and the scroll position, not about the choice of hours.

Copy the two controller tests: [`calendars_controller_test.rb`](../files/10-navigation/test/controllers/planner/calendars_controller_test.rb) and [`schedules_controller_test.rb`](../files/10-navigation/test/controllers/planner/schedules_controller_test.rb).

The examples about zones and clock changes ask for `hours: "all"` for the same reason: "Night shift", "Small hours" and "Night call" are outside 7:00 to 22:00.

Run them:

```bash
bin/rails test test/controllers/planner
bin/rails test test/system/planner/calendar_test.rb test/system/planner/schedule_test.rb
```

The system tests fail. The controller tests pass already: until the controllers read the option, the grid draws the whole day, which is what `hours: "all"` asks for.

The controllers pass the option to the period. In `app/controllers/planner/calendars_controller.rb`:

```ruby
# app/controllers/planner/calendars_controller.rb (in show)
@period = Planner::Calendar::Period.new(view: params[:view], date: params[:date],
  first_weekday: effective_preferences.first_weekday, today: Date.current, hours: params[:hours])
```

And in `app/controllers/planner/schedules_controller.rb`:

```ruby
# app/controllers/planner/schedules_controller.rb (in show)
@period = Planner::Calendar::Period.new(view: params[:view], date: params[:date], first_weekday: effective_preferences.first_weekday,
  today: Date.current, views: %i[day week], default: :day, hours: params[:hours])
```

The agenda does not pass it: a list has no hours.

The helper. In `app/helpers/planner/calendar_helper.rb`, `period_nav` learns about the switch, and two new methods answer for the slice:

```ruby
# app/helpers/planner/calendar_helper.rb (excerpt)
  # The navigation both pages share: path is the page's own path helper, so the
  # same period nav serves the calendar and the agenda; the labels follow the
  # view (month, week or day).
  #
  # hours: true adds the switch between the hours of the day, for the pages
  # that draw a time grid.
  def period_nav(period, label:, path:, hours: false)
    view = period.view
    nav = Core::UI::PeriodNavComponent.new(
      label:,
      today_href: path.call(**period.to_params.except(:date)),
      previous_link: [t("planner.periods.previous.#{view}"), path.call(**period.previous.to_params)],
      next_link: [t("planner.periods.next.#{view}"), path.call(**period.next.to_params)],
      views: period.views.map do |candidate|
        [t("planner.periods.views.#{candidate}"), path.call(**period.with_view(candidate).to_params), view == candidate]
      end
    )
    switch = hours_switch(period, path:) if hours
    nav.with_aside { switch } if switch
    nav
  end

  # The hours the time grids show: the user's day hours, the hours around them
  # or all of them (?hours=).
  def day_slice(period)
    Core::DaySlice.new(start_hour: Current.user.day_start_hour, end_hour: Current.user.day_end_hour, mode: period.hours)
  end

  # What the time grid is told about the slice. The notices of the entries it
  # does not draw lead to the other slice.
  def time_grid_options(period, path:)
    slice = day_slice(period)
    {
      segments: slice.segments,
      outside_href: ->(_date) { path.call(**period.with_hours(slice.other).to_params) }
    }
  end

  private

  # The switch between the slices. None where there is only one: the month, or
  # day hours that are the whole day.
  def hours_switch(period, path:)
    slice = day_slice(period)
    return if period.view == :month || slice.modes.empty?

    items = slice.modes.map do |mode|
      [t("planner.hours.#{mode}"), path.call(**period.with_hours(mode).to_params), slice.mode == mode]
    end
    render(Core::UI::TabsComponent.new(items:, label: t("planner.hours.label")))
  end
end
```

`period_nav` is the same method as before, with `hours: false` by default, so the agenda keeps its navigation. With `hours: true` it asks for the switch and puts it in the aside. `hours_switch` is useless in the month view and when the day hours are the whole day, so no switch is shown.

The link to Today now uses `to_params` without the date: it keeps `hours`, and the day is today.

`time_grid_options` is what the partial passes to the grid. The notices link to the other slice of the same period, which `DaySlice#other` names. The page may only scroll by itself when its address has no date, so `scroll:` is passed next to it.

The views. Both pages hand their own route helper to the navigation and to the grid. The helper is a method, so `method(:planner_calendar_path)` is an object that answers `call` as the lambdas of chapter 6 did, and the page needs no variable for it:

```erb
<%# app/views/planner/calendars/show.html.erb (the navigation and the grid) %>
<%= render period_nav(@period, label: t(".nav"), path: method(:planner_calendar_path), hours: true) %>
...
<%= render "planner/time_grid", period: @period, entries_by_day: entries_by_day(@events_by_day), path: method(:planner_calendar_path), scroll: params[:date].blank?, more_href: ->(date) { planner_agenda_path(view: "day", date: date.iso8601) } %>
```

```erb
<%# app/views/planner/schedules/show.html.erb (the navigation and the grid) %>
<%= render period_nav(@period, label: t(".nav"), path: method(:planner_schedule_path), hours: true) %>
<%= render "planner/time_grid", period: @period, entries_by_day: entries_by_day(@tasks_by_day), path: method(:planner_schedule_path), scroll: params[:date].blank?, more_href: ->(date) { planner_schedule_path(view: "day", date: date.iso8601) } %>
```

The partial passes the options of the helper to the grid, together with `scroll:`:

```erb
<%# app/views/planner/_time_grid.html.erb %>
<%# One day or a week of entries on the time grid, drawing the hours of the user's slice (hours=); more_href leads to where a day's overflow can be read; path is the page's own path helper; scroll says whether the page scrolls by itself to the current time when it opens %>
<%= render Core::UI::TimeGridComponent.new(
      days: ((period.view == :week) ? period.days_of_week : [period.date]).map { |date| {date:, entries: entries_by_day.fetch(date, [])} }, today: Date.current,
      agenda_href: more_href, now: Time.current, scroll:, **time_grid_options(period, path:)
    ) %>
```

The texts of the switch, in `config/locales/planner/en.yml`:

```yaml
# config/locales/planner/en.yml (merge into planner:)
hours:
  all: All hours
  day: Day hours
  label: Hours shown
  rest: Other hours
```

Add the Italian twins (from `planner/it.yml`) and normalize.

Run the tests of this step again. They pass. Optionally, run `bin/ci`.

If another test of yours fails because it looks for an entry outside 7:00 to 22:00 on a week, day or schedule page, ask that page for `hours: "all"`, as the two controller tests do.

Look at it, with `bin/rails db:seed` done and the server running. Sign in as `demo-user@example.com`, open the calendar, week view: the grid starts at 7:00, and the switch "Day hours / Other hours / All hours" is at the right end of the first line, with the views at the left. Click "Other hours": the hours before 7:00 and after 22:00, with a band between them. Click "All hours": the whole day. Click next week: the address keeps `hours`. Open the month: no switch. Open the schedule: the same switch.

Add an event for 5:30 in the morning, then look at the day hours: a line under the day's heading says "1 entry before 7:00 AM" (or "07:00", with a 24-hour clock), as a link. Follow it.

Commit: `Calendar and schedule show the day hours`.

## 7. Back to top

A day or week of 15 hours is taller than a screen. The sticky header is always there, so we'll add a back-to-top button there.

Start with the tests.

Copy [`test/components/core/ui/back_to_top_component_test.rb`](../files/10-navigation/test/components/core/ui/back_to_top_component_test.rb). It checks that the button is a named, square button without an address, that it is invisible until the script shows it, and that `shown: true` draws it visible for previews.

Copy [`test/system/back_to_top_test.rb`](../files/10-navigation/test/system/back_to_top_test.rb).

It makes a long agenda, and asks for it by date: without a date the agenda opens scrolled to today, and the button would already be showing. It checks that:

- at the top, the button is not seen and the keyboard never reaches it,
- a little scrolling does not show it, scrolling past the heading does, and it goes again at the top,
- it stays when the page refreshes in place while it is scrolled down,
- a click, and the Enter key, take the page to the top and put focus on the page heading,
- the theme switch beside it does not move when it appears,
- it is at least 24 pixels wide and high, and has a visible focus ring,
- it has no accessibility violations when shown, in both themes, and the header fits at 320 pixels.

Run them. They fail.

The component:

```ruby
# app/components/core/ui/back_to_top_component.rb
# A button in the sticky header that takes the visitor back to the start of a
# long page.
#
# It is invisible until the page heading has gone under the header, which is
# when the controls under the heading are leaving the screen. Invisible,
# not hidden: it keeps its space, so the header does not move when it shows,
# and it is out of the tab order and the accessibility tree meanwhile. A script
# shows and hides it.
#
# shown draws it visible and without the script, for previews.
class Core::UI::BackToTopComponent < ApplicationComponent
  def initialize(shown: false)
    @shown = shown
  end

  def call
    tag.button(type: "button", class: ["btn btn-ghost btn-square", ("invisible" unless @shown)],
      data: ({controller: "back-to-top", action: "back-to-top#go"} unless @shown)) do
      safe_join([render(Core::UI::IconComponent.new(name: :arrow_up)), tag.span(t("core.ui.back_to_top.label"), class: "sr-only")])
    end
  end
end
```

`invisible` is the Tailwind class for `visibility: hidden`. The element keeps its space, so the header does not move when the button shows, and while it is invisible the browser leaves it out of the tab order and of the accessibility tree. `display: none` would make the header jump.

The button needs an arrow. In `app/components/core/ui/icon_component.rb`, add one path to `PATHS`, before `chevron_up`:

```ruby
# app/components/core/ui/icon_component.rb (in PATHS)
arrow_up: "M4.5 10.5 12 3m0 0 7.5 7.5M12 3v18",
```

The script:

```javascript
// app/javascript/controllers/back_to_top_controller.js
import { Controller } from "@hotwired/stimulus"
import { focusPageStart } from "controllers/page_start"

// The control will appear when we scroll past the heading (css: "main h1"),
// this is a distance used as a fallback when there is no heading available.
const WITHOUT_HEADING = 200

// Shows the button once the page heading has gone under the sticky header,
// which is when the controls below it (the toolbar, the period navigation)
// are leaving the screen too.
//
// The jump is instant: there is no animation to tone down for people who ask
// for less motion. Focus follows to the page heading, as after a visit.
export default class extends Controller {
  connect() {
    this.update = () =>
      this.element.classList.toggle("invisible", !this.pastHeading())
    window.addEventListener("scroll", this.update, { passive: true })
    // A refresh in place (morph) gives the button back the server's class,
    // and does not connect it again
    document.addEventListener("turbo:render", this.update)
    this.update()
  }

  disconnect() {
    window.removeEventListener("scroll", this.update)
    document.removeEventListener("turbo:render", this.update)
  }

  go() {
    window.scrollTo({ top: 0, behavior: "instant" })
    focusPageStart()
    this.update()
  }

  // The heading is looked up each time: a refresh in place can replace it.
  pastHeading() {
    const heading = document.querySelector("main h1")
    if (!heading) return window.scrollY > WITHOUT_HEADING

    const header = this.element.closest("header")
    const covered = header ? header.getBoundingClientRect().bottom : 0
    return heading.getBoundingClientRect().bottom <= covered
  }
}
```

`focusPageStart` is the function of `controllers/page_start.js` that the page focus controller already uses, so the app has one definition of where a page starts. Listening to `turbo:render` is for the refresh in place: it gives the button back the class that the server wrote, `invisible`, and does not connect the controller again.

The rule is about the heading and not about a distance, except as a safety net, because the controls a person wants to come back to (the toolbar, the period navigation) sit right under it, whatever the height of the screen. `pastHeading` asks where the heading is on each scroll, since a refresh in place can replace it, and compares it with the bottom of the sticky header. Every page of the application has a heading; the 200 pixels are for a page that is added later without one.

In the layout, before the theme switch, signed in or not, because the button belongs to the page and not to the account. In `app/views/layouts/application.html.erb`:

```erb
<%# app/views/layouts/application.html.erb (inside the header, before the theme switch) %>
<%= render Core::UI::BackToTopComponent.new %>
<%= render Core::UI::ThemeSwitchComponent.new(url: theme_path) %>
```

The text, in `config/locales/core/en.yml`, under `core.ui`:

```yaml
# config/locales/core/en.yml (under core.ui)
back_to_top:
  label: Back to top
```

Add the Italian twin and normalize.

Copy the previews: [`back_to_top_component_preview.rb`](../files/10-navigation/test/components/previews/core/ui/back_to_top_component_preview.rb) and [`header_component_preview.rb`](../files/10-navigation/test/components/previews/core/ui/header_component_preview.rb), which gains `with_back_to_top`. The button alone is a bare arrow, small on its own, so the header preview shows it in place.

Run the tests of this step again. They pass. Optionally, run `bin/ci`.

Open a long page, such as the agenda of a month with many entries, and scroll until the page heading goes under the header: the button appears. Press it: the page is at the top, and the heading has focus. Reload at the top and press Tab a few times: focus goes through the page and never lands on the button.

Commit: `Back to top in the header`.

## 8. Final checks

Run `bin/ci`.

The checks below create events and change the day hours and the language of the demo user. They give the same results from a development database in its seeded state, so it is a good idea to reset it first. Stop the server if it is running: the reset replaces the database file, and a running server keeps using the old one. The reset deletes every record, so skip it if you want to keep your data, and expect that some checks need adjusting (the event of 5:30 from step 6, for example, adds to the count of entries before the day hours).

```bash
bin/rails db:reset
```

Start the server again, then do what the tests cannot:

- Sign in as `demo-user@example.com`, and open the calendar in week view at a width of 1400 pixels. The grid starts at 7:00 and ends after 21:00. The line for the current time is where the clock is, when the clock is between 7:00 and 22:00, and absent otherwise. The switch is at the right end of the first line.
- Choose "Other hours". Two stretches with a dashed band of one hour between them. A screen reader does not announce the band. The gutter shows an ellipsis at the band.
- Choose "All hours". Twenty-four hours. The page opens on the current time when you press Today, and at the top after any other link.
- In the preferences, set the day hours to 0 and 23. The switch is gone from the calendar and the schedule, and the grid draws the whole day.
- Set them to 9 and 12. Four hours of grid, 9:00 to 13:00, and the notices for what is outside.
- Set 12 and 9 on the preferences page. The error says the last hour cannot be before the first.
- Open the same page in Italian: "Ore della giornata", "Altre ore", "Tutte le ore", the notices, and "Torna su".
- Make an event from 6:30 to 7:30. In the day hours it is drawn from the top, cut at 7:00, two rows tall instead of four, and its text still says 6:30 and 7:30.
- Make an event from 5:00 to 6:00, and another from 22:00 to 23:00. Neither is drawn; the strip says "1 entry before 7:00 AM" and "1 entry after 10:00 PM" (with your clock format), and each is a link to the same day with "Other hours".
- Press Today with "Other hours" chosen: you stay in "Other hours".
- Use only the keyboard on the schedule: skip link, menu, theme switch, the buttons of the page, the views, the hours switch, the steps. Every stop has a visible outline. "Back to top" is not in the sequence at the top of the page.
- Look at the calendar week and the schedule at 320 pixels and at 200% zoom, in both themes, with each of the three choices of hours. Nothing is cut off or scrolls sideways, and no target is smaller than 24 pixels.
- Look at the preferences page at 320 pixels: the groups stack and the fields fit.
- Open Lookbook: the time grid (`day_hours`, `other_hours`, `day_hours_single_day`, `short_cards`), the fieldset, the header with the button.
- Open the browser's console on the calendar, the preferences page and a long agenda: no Content Security Policy errors.

Those checks created events and changed preferences. Reset the development database again if you want the next chapter to start from the seeded state. Stop the server first, and start it again when you need it:

```bash
bin/rails db:reset
```

## Checkpoint

Where you are: [`files/10-navigation/`](../files/10-navigation/) holds the 49 files of this chapter.

`bin/ci` passes.

The calendar's week and day views and the schedule draw the hours of the person's day, chosen on a preferences page that now has groups. A switch shows the hours around them or all of them, the address keeps the choice, and an entry that is not on screen is counted in words with a link to where it is. A button in the header goes back to the top of a long page.

Next: [Chapter 11](11-links.md) adds links between things.
