# 14 - Home dashboard

The home page is the natural place to show a quick overview of a user's situation: current todos, incoming events, today's tasks, and so on.

At the moment the home page shows who you are and nothing else. This chapter turns it into a grid of cards, each with a few numbers, and each number a link to the list it counts.

The numbers are the ones of the sidebar, from `Planner::Counts` (chapter 13), so the page and the sidebar always agree. The page is a summary of the user's situation more than a dashboard of live data: a few counts and the links to what they count. Even so, its numbers should not go stale while it is open, so the second half of the chapter keeps them right in two ways. The server sends the page a message when a number changes, and the page catches up by itself when it comes back after being away.

## What you will have at the end

- `Planner::Counts` with the numbers of the day, the week and the todos, and the first weekday of the user in `Current`.
- `Core::UI::StatCardComponent`, a card of numbers.
- The home page as a dashboard: `dashboard` in the manifest, `Core::DashboardCard` and `Core::DashboardLine`, the cards Events, Tasks, Todos and Trash.
- A refresh of the home page when the browser shows it again after a while, or when its connection returns.
- `Core::Overview`, which sends a refresh message to the open home pages of a user when a number changed, called by the models and by the writes that skip callbacks, and the home page receiving it.
- Tests for all of it, including accessibility checks in both themes and checks at 320 pixels.

## The files for this chapter

Every file this chapter adds or changes is in [`files/14-home-dashboard/`](../files/14-home-dashboard/), at the same path it has in the application: 38 files.

The text shows the parts that teach something and links most tests. When in doubt, compare your file with the copy there.

Some files grow over two or more steps: `Planner::Counts`, the manifest of the Planner, the locale files. The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter. Where a test file in `files/` has examples for a later step, the text says which ones to leave out for now and in which step they come back.

The Italian texts: the first time a step adds texts, copy their Italian twins from [`core/it.yml`](../files/14-home-dashboard/config/locales/core/it.yml) or [`planner/it.yml`](../files/14-home-dashboard/config/locales/planner/it.yml) into your own file, and run `bundle exec i18n-tasks normalize`.

The twins have the same names as the English keys.

## Decisions of this chapter

- The numbers of the sidebar and of the dashboard are the same numbers, calculated once per request. "Today" and "this week" are relative to the user's timezone, and the week starts on the first weekday that the user chose.
- Every line of every card is always drawn, a zero included, so the numbers keep their place. On a phone, the week is replaced by the agenda and by the day.
- Each module decides which cards it has, and Core adds the Trash card, last.
- The home page refreshes in place when the browser shows it again and it was last loaded more than a minute ago. It does not poll. It also refreshes, whatever its age, when the connection of its stream comes back after a drop, because the messages of that time are lost.
- A page that stays in view receives a message when a number changes. The message carries no data. The message is sent after the change is committed, from the process that made it, with no job. Callbacks are not enough in this application, so Core offers `Core::Overview.announce` for the writes that skip them.

---

## 1. Numbers for the home page

The home page of this chapter shows what is on the day and the week: how many events and tasks, and how many todos. This step adds those numbers to `Planner::Counts`, the object that already gives the number of each of the three lists to the sidebar.

Two of them need a week, and a week starts on a day that is the user's choice (the preference "first day of the week", chapter 4). So the object is given that day, once per request, the same way it is given today.

The rules, enforced by the tests:

- Events count when they are kept and active: not in the trash, not abandoned, not cancelled. An event of a day is on that day whether it was ticked or not. The unsaved occurrences of a series are events too, and count.
- Tasks and todos count what is open: not done. A task that was done does not need doing.
- Urgent todos are counted apart.
- "Today" is the day of the zone of the user, and the week goes from the first weekday of the user to the day before it.

Start with the tests.

Copy [`test/models/planner/counts_test.rb`](../files/14-home-dashboard/test/models/planner/counts_test.rb), the one of chapter 13 plus the new examples.

It checks that today comes from the zone of the user and not from UTC, that the week follows the first weekday, the events of the day and of the week (the unsaved occurrences of a series included), the open tasks and todos and the urgent todos, and that every number leaves out the trash, what is abandoned and what belongs to another user.

Run them:

```bash
bin/rails test test/models/planner/counts_test.rb
```

They fail: the `before` of every example sets `Current.first_weekday`, which does not exist yet, and `Planner::Counts` has no week and no events or todos.

`Current` gets the day. In `app/models/current.rb`:

```ruby
# app/models/current.rb
class Current < ActiveSupport::CurrentAttributes
  attribute :session, :first_weekday, :counts
  delegate :user, to: :session, allow_nil: true
end
```

And the request sets it where it sets the zone and the language. In `app/controllers/concerns/request_preferences.rb`, in `use_effective_preferences`:

```ruby
# app/controllers/concerns/request_preferences.rb (in use_effective_preferences, before I18n.with_locale)
Current.first_weekday = effective_preferences.first_weekday
```

> **Nerd corner: what `Current` is**
>
> `ActiveSupport::CurrentAttributes` stores its attributes per thread of execution, so `Current.first_weekday = 1` is visible from any code that runs in the same request, a model or a view included, and from no other request. Rails clears it before and after each request and each job, so a value set in one request is never seen by the next, even though the server process stays alive.
>
> It is not the session. The session lasts across requests, lives in a cookie, holds small data like an id, and only controllers and views reach it. `Current` lasts for one request, can hold any Ruby object, and any code can read it. The two work together: the session cookie identifies the caller, a controller concern loads the `Session` record into `Current.session`, and from then on `Current.user` is all the code needs.
>
> Two things to know. A job starts with an empty `Current`, which is why `Planner::Counts.for` below has a default for the first weekday. And `Current.set(first_weekday: 0) { ... }` sets a value for a block and restores the previous one afterwards, handy in the console and in scripts.

Now the object. Replace `app/models/planner/counts.rb`:

```ruby
# app/models/planner/counts.rb
# The numbers shown by the sidebar badges and the dashboard cards.
# `Planner::Counts.for` returns one instance for each user and request, and each
# number is queried at most once.
#
# Only records of the user that are not in the trash are counted. "Today" is the
# date in the time zone of the user and the week starts on the first weekday of
# the user. The request sets both before the first call.
class Planner::Counts
  def self.for(user)
    Current.counts ||= {}
    Current.counts[user.id] ||= new(user, today: Date.current, first_weekday: Current.first_weekday || 1)
  end

  def self.reset = (Current.counts = nil)

  def initialize(user, today:, first_weekday:)
    @user = user
    @today = today
    @weekday = Planner::Calendar::Period::WEEKDAYS.fetch(first_weekday)
  end

  def important = (@important ||= Planner::ImportantEvents.new(@user, today: @today).count)

  def missed = (@missed ||= Planner::Event.owned_by(@user).missed(@today).count)

  def forgotten = (@forgotten ||= Planner::Task.owned_by(@user).forgotten(@today).count)

  def events_today = (@events_today ||= events_on(@today..@today))

  def events_week = (@events_week ||= events_on(week))

  def tasks_today = (@tasks_today ||= open_tasks.where(day: @today).count)

  def tasks_week = (@tasks_week ||= open_tasks.where(day: week).count)

  def todos = (@todos ||= open_todos.count)

  def todos_urgent = (@todos_urgent ||= open_todos.where(priority: "urgent").count)

  private

  def week = @today.beginning_of_week(@weekday)..@today.end_of_week(@weekday)

  # Counts the active events in the range, done or not. The unsaved occurrences
  # of series are included.
  def events_on(range) = Planner::Occurrences.for(@user, range).count(&:active?)

  def open_tasks = Planner::Task.owned_by(@user).kept.where(state: "active", done_at: nil)

  def open_todos = Planner::Todo.owned_by(@user).kept.where(state: "active", done_at: nil)
end
```

Each number is worked out when its method is first called, and kept: `@x ||= ...` keeps a zero, as it is a number. The week is Monday when nothing set the first weekday (a script or a job has no request).

The events are the only ones that need the occurrences of the series, so they call `Planner::Occurrences` for the range, the same object that the calendar uses, and count what is active. The tasks and the todos are two scopes.

Run the tests again: they pass. Optionally, run `bin/ci`.

Commit: `Count what is on today and this week`.

## 2. The card of numbers

The home page will be a grid of cards, each with a title and a few numbers that lead to the list they count: "7 This week", "12 Missed events". The card of the trash hub of chapter 9 is a link as a whole, and it has no numbers of its own. A card of numbers has several links, so it is another component.

Its rules:

- The card is an `article` with its title as a link in a heading, and a list of lines under it. A line is a count and a label, and it is a link of its own. The card as a whole is not one, since a link cannot contain links.
- Every line is drawn, a zero included, in the order it was given: the numbers keep their place, so the information is always easy to parse at a glance.
- The count comes first in a line, as a number in an element of its own. A zero is shown as "0": unlike the badge of the sidebar, a card has no reason to hide it.
- The title can have a total beside it, as text.
- A title or a line can have a second address for a narrow screen (a phone has a day to look at, where a computer has a week). It is drawn as a second anchor with the same text, and one of the two is hidden by CSS at each width. The hidden one is not in the accessibility tree, so a screen reader finds one link.
- A line link names the card it belongs to, in text that only a screen reader reads: a link such as "7 This week" read out of its place is not clear.
- A long label breaks instead of leaving the card.

Start with the tests.

Copy [`test/components/core/ui/stat_card_component_test.rb`](../files/14-home-dashboard/test/components/core/ui/stat_card_component_test.rb).

It checks the article and the heading, the total as text, every line in order and each its own link, the count first, no link around the lines, the pairs of anchors with the same text and the breakpoint classes, one anchor where there is no narrow address, the wrapping of a label of 255 characters, the title link that stays inline so the total sits beside it, the hidden title in each line link, and the same heading id on every render (a refresh in place keeps the focus on the heading only when the id is the same).

Copy [`test/components/previews/core/ui/stat_card_component_preview.rb`](../files/14-home-dashboard/test/components/previews/core/ui/stat_card_component_preview.rb): a normal card, a card with a total, all zeros, long labels, and a card with narrow links.

Run the tests:

```bash
bin/rails test test/components/core/ui/stat_card_component_test.rb
```

They fail: there is no `Core::UI::StatCardComponent`.

The component:

```ruby
# app/components/core/ui/stat_card_component.rb
# A card with a title and a list of lines. A line is a count and a label. The
# title and each line are separate links; the card itself is not a link.
#
# Every line is drawn, including a count of 0, so that each count keeps its
# position.
#
# A title or line with a `narrow_href` is drawn as two anchors: one for screens
# narrower than 640 px and one for screens 640 px wide or wider. CSS hides one
# of them, and a hidden element is not in the accessibility tree, so a screen
# reader finds one link.
#
# lines: [{label:, count:, href:, narrow_href: nil}].
# total: text shown beside the title. It is not a link.
class Core::UI::StatCardComponent < ApplicationComponent
  CARD = "h-full rounded-box border border-base-300 bg-base-100 p-4"
  LINK = "underline underline-offset-2 hover:decoration-2 rounded-xs focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary wrap-anywhere"

  def initialize(title:, href:, lines:, narrow_href: nil, total: nil)
    @title = title
    @href = href
    @narrow_href = narrow_href
    @total = total
    @lines = lines
  end

  def call
    list = tag.ul(safe_join(@lines.map { |line| item(line) }), class: "mt-2 space-y-1")
    tag.article(safe_join([heading, list]), class: CARD, aria: {labelledby: heading_id})
  end

  private

  # Same value on every render. A refresh in place keeps the focus on the
  # heading only if the id does not change.
  def heading_id = @heading_id ||= "stat-card-#{"#{@title} #{@href}".parameterize}"

  def heading
    total = tag.span(@total, data: {part: "total"}, class: "ms-2 text-sm text-base-content/80") if @total
    tag.h2(id: heading_id, class: "wrap-anywhere") do
      safe_join([anchors(@title, @href, @narrow_href, "text-lg font-bold"), (" " if @total), total].compact)
    end
  end

  # Each link starts with the card title in visually hidden text, so that a
  # screen reader reading the link out of context ("Events: 7 This week")
  # announces what the count is about.
  def item(line)
    body = safe_join([
      tag.span("#{@title}: ", class: "sr-only"),
      tag.span(line[:count], data: {part: "count"}, class: "font-bold tabular-nums"),
      " ", line[:label]
    ])
    tag.li(anchors(body, line[:href], line[:narrow_href], "min-h-6 py-0.5", "hidden sm:block", "block sm:hidden", "block"))
  end

  # Returns one link, or two when `narrow_href` is given. Both have the same
  # text: one goes to `href` and shows from 640 px, the other goes to
  # `narrow_href` and shows below 640 px.
  def anchors(body, href, narrow_href, extra, wide_only = "hidden sm:inline", narrow_only = "sm:hidden", alone = nil)
    return link_to(body, href, class: [LINK, extra, alone]) unless narrow_href

    safe_join([
      link_to(body, href, class: [LINK, extra, wide_only]),
      link_to(body, narrow_href, class: [LINK, extra, narrow_only])
    ])
  end
end
```

Some things in it that are not obvious.

The links are underlined with utility classes and not with daisyUI's `link`. The daisyUI class removes the outline of a focused link, and the keyboard focus would be invisible: the focus ring, a 2 pixel outline, is part of the classes here.

A link is not told apart by color alone, so it is underlined, and the underline gets thicker when the pointer is on it.

A line link is a block with a minimum height of 24 pixels (`min-h-6`), the smallest target that WCAG 2.2 accepts (criterion 2.5.8). An inline link of a line of text would be 20 pixels tall.

The title link has no `block` class when it has a total: a block would drop the total under the title instead of leaving it beside it. A line link has it, and the pair of a line is `hidden sm:block` and `block sm:hidden`, so there is never a second display class competing.

The id of the heading is made from the title and the address. A card refreshed in place keeps its focus because the new heading has the same id as the old one, and two cards with the same title on one page (the Theme page lists several previews) have different ids as long as their addresses differ.

Run the tests again: they pass. Optionally, run `bin/ci`.

Open Lookbook and look at the five examples of the card in both themes. The one with long labels does not leave the card. Resize the frame of the one with narrow links across 640 pixels to see the pair swap. Press Tab: every link has a visible outline.

Commit: `Add the card of numbers`.

## 3. The home page as a dashboard

This step makes the home page show what the planner has for today: a card for the events, one for the tasks, one for the todos, and one for the trash.

The cards:

- **Events**: this week, today, important, missed events.
- **Tasks**: today, this week, forgotten tasks.
- **Todos**: the total beside the title (what is still to do), and the urgent ones.
- **Trash**: always last, the total beside the title, and a line for each kind of thing in it.

The rules:

- Every line of every card is always there, a zero included, and the lines keep their order. A user who has nothing sees four cards of zeros, not an empty page.
- The events of the cards are the active ones, done or not; the tasks and the todos are the ones that are not done. A task that was done does not need doing, and an event of the day is on that day either way. So the number "Today" of the tasks can be one less than the rows of the schedule of the day, which shows the task that was ticked too.
- Each number is the size of the list it links to. The Important and Missed numbers are the ones of the sidebar.
- Below 640 pixels, the title of Events and its line "This week" go to the agenda, which reads better than a week on a phone, and the title of Tasks and its line "This week" go to the day of the schedule. From 640 pixels they go to the calendar and to the week of the schedule.
- The home page is not kept by the browser for the Back button: it would bring the numbers of the visit before.

Core owns the page, and the Planner owns the numbers. So the cards are a part of what a module defines in its manifest, the way it already defines its menu and its trash, and Core never edits to add a module. It is another hook of the manifest, like `catch_up`: a callable that takes the user and today and returns the cards of the module. The Trash card is Core's, built from what each module said about its trash.

Start with the tests.

Copy [`test/models/planner/dashboard_test.rb`](../files/14-home-dashboard/test/models/planner/dashboard_test.rb).

With the clock at 22:00 on a Wednesday in New York it checks the three cards of a user with nothing, the lines of each in order with the places they go to (and the narrow ones), that each number is what the list holds on the day of the user and for the user only, and that the number of queries on items is the same for three items and for sixty.

Copy [`test/models/core/dashboard_cards_test.rb`](../files/14-home-dashboard/test/models/core/dashboard_cards_test.rb): `Core::Modules.dashboard_cards` gives the cards of the modules in order and then the Trash card; the Trash card has the total and a line for each kind, zeros included, each to its tab of the trash; and there is no Trash card when no module has a trash.

In `test/controllers/home_controller_test.rb`, a block `describe "the dashboard"` at the end.

Copy [the file](../files/14-home-dashboard/test/controllers/home_controller_test.rb): four cards of zeros, the 13 links of a page with the narrow ones, each line to the place it counts, the counts of the lists, the Italian titles, the line "Signed in as", and the meta tag that keeps the page out of the cache.

The system tests.

Copy [`test/system/home_test.rb`](../files/14-home-dashboard/test/system/home_test.rb), and leave out for now the two blocks at the end, `describe "refreshing when the page comes back"` and `describe "changes made while the page is open"`: they are for steps 4 and 6. The rest checks the page with axe in both themes with items and with nothing, at 320 pixels in English and in Italian with the panel of the menu open, that a wide screen goes to the calendar and the schedule and a phone to the agenda and the day, and that the keyboard goes through the cards in order, every stop with a visible outline.

Run the tests of the step:

```bash
bin/rails test test/models/planner/dashboard_test.rb test/models/core/dashboard_cards_test.rb test/controllers/home_controller_test.rb
```

They fail: there is no `Planner::Dashboard`.

First, what a card is. A module does not build the HTML of its cards: it returns plain objects that describe them, and Core and the view turn those into the page. Two small `Data` classes define that description, so that every module and Core agree on it.

A card holds only addresses, numbers and locale keys, and never a finished text. `title_key` is the name of a translation, such as `planner.dashboard.events.title`, and the view calls `t` on it when the page is drawn. That way the text follows the language of the request, and the object that counts things does not need to know any language. For the same reason a line has a `label_key`, and the view passes it the `count`, so that the translation can choose between the singular and the plural form. A card can also have a total beside its title, and it has the same pair: `total` is the number and `total_key` is the translation that words it.

```ruby
# app/models/core/dashboard_card.rb
# A card of the home page. `title_key` and `total_key` are locale keys, and the
# view translates them (`total_key` is pluralized with `total`). `href` is where
# the title links to, `narrow_href` where it links to below 640 px, and `lines`
# are Core::DashboardLine entries. The card holds only keys and numbers; the
# view writes the text.
Core::DashboardCard = Data.define(:title_key, :href, :narrow_href, :total, :total_key, :lines) do
  def initialize(title_key:, href:, lines:, narrow_href: nil, total: nil, total_key: nil) = super
end
```

```ruby
# app/models/core/dashboard_line.rb
# One line of a card: a count and a label. `label_key` is a locale key,
# pluralized with `count`. `href` is where the line links to and `narrow_href`
# where it links to below 640 px.
Core::DashboardLine = Data.define(:label_key, :count, :href, :narrow_href) do
  def initialize(label_key:, count:, href:, narrow_href: nil) = super
end
```

The manifest gets the hook.

In `app/models/core/module_manifest.rb`, `dashboard` goes after `catch_up` in the fields, in the comment and in the initializer:

```ruby
# app/models/core/module_manifest.rb
Core::ModuleManifest = Data.define(
  :name, :navigation, :setup_steps, :trash, :linkable_kinds, :purge,
  :catch_up, :dashboard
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
  def initialize(
    name:, navigation: [], setup_steps: [], trash: nil, linkable_kinds: [],
    purge: nil, catch_up: nil, dashboard: nil
  ) = super
end
```

The Trash card needs, for each kind in the trash, where its list is and how it is named. `Core::TrashSource` holds it, in `app/models/core/trash_source.rb`:

```ruby
# app/models/core/trash_source.rb
# What a module tells Core about its trash.
#
# counts: takes a user, answers an ordered hash of kind => how many (zeros
# included).
# total: takes a user, answers one number. It is a cheap query, because the
# sidebar asks on every page.
# labels_key: where the line for a kind lives ("<labels_key>.<kind>", pluralized
# on count).
#
# kind_path: takes a kind and returns the path of the list of that kind.
# kinds_key is the locale key of the name of a kind ("<kinds_key>.<kind>",
# pluralized with the count). The Trash card of the home page uses both to link
# each kind.
Core::TrashSource = Data.define(:title_key, :route, :counts, :total, :labels_key, :kind_path, :kinds_key) do
  def initialize(title_key:, route:, counts:, total:, labels_key:, kind_path: nil, kinds_key: nil) = super
end
```

`labels_key` has the count in its words ("3 events"), and a line of a card shows the count apart, so it needs the bare name.

`Core::Modules` collects the cards.

In `app/models/core/modules.rb`, after `catch_up`:

```ruby
# app/models/core/modules.rb (after catch_up)
# Returns the cards of the home page: the cards of each module in module order,
# followed by the Trash card. There is no Trash card if no trash source has a
# `kind_path`.
def dashboard_cards(user, today:)
  cards = all.filter_map(&:dashboard).flat_map { |hook| hook.call(user, today) }
  trash = trash_card(user)
  trash ? cards + [trash] : cards
end
```

And, at the end of `class << self`, after `trash_total`, the private part that builds the Trash card. It goes last because `private` makes every method after it private, and the methods above it are called from outside:

```ruby
# app/models/core/modules.rb (at the end of class << self)
private

def trash_card(user)
  sources = trash_sources.select(&:kind_path)
  return if sources.empty?

  lines = sources.flat_map do |source|
    source.counts.call(user).map do |kind, count|
      Core::DashboardLine.new(
        label_key: "#{source.kinds_key}.#{kind}", count:,
        href: source.kind_path.call(kind)
      )
    end
  end
  Core::DashboardCard.new(
    title_key: "core.dashboard.trash.title",
    href: Rails.application.routes.url_helpers.trash_path,
    total: trash_total(user), total_key: "core.dashboard.trash.total", lines:
  )
end
```

The cards of the Planner:

```ruby
# app/models/planner/dashboard.rb
# Builds the Planner cards of the home page: Events, Tasks and Todos. Each card
# has a few counts and links to the lists they count.
#
# The counts come from Planner::Counts, the object that the sidebar uses too,
# so each number is queried once for a request.
module Planner::Dashboard
  Line = Core::DashboardLine
  Card = Core::DashboardCard

  def self.cards(user, today)
    counts = Planner::Counts.for(user)
    routes = Rails.application.routes.url_helpers
    day = today.iso8601
    [
      Card.new(
        title_key: "planner.dashboard.events.title",
        href: routes.planner_calendar_path, narrow_href: routes.planner_agenda_path,
        lines: [
          Line.new(
            label_key: "planner.dashboard.events.this_week", count: counts.events_week,
            href: routes.planner_calendar_path(view: "week", date: day),
            narrow_href: routes.planner_agenda_path(view: "week", date: day)
          ),
          Line.new(
            label_key: "planner.dashboard.events.today", count: counts.events_today,
            href: routes.planner_calendar_path(view: "day", date: day)
          ),
          Line.new(
            label_key: "planner.dashboard.events.important", count: counts.important,
            href: routes.planner_important_events_path
          ),
          Line.new(
            label_key: "planner.dashboard.events.missed", count: counts.missed,
            href: routes.planner_missed_events_path
          )
        ]
      ),
      Card.new(
        title_key: "planner.dashboard.tasks.title",
        href: routes.planner_schedule_path,
        narrow_href: routes.planner_schedule_path(view: "day", date: day),
        lines: [
          Line.new(
            label_key: "planner.dashboard.tasks.today", count: counts.tasks_today,
            href: routes.planner_schedule_path(view: "day", date: day)
          ),
          Line.new(
            label_key: "planner.dashboard.tasks.this_week", count: counts.tasks_week,
            href: routes.planner_schedule_path(view: "week", date: day),
            narrow_href: routes.planner_schedule_path(view: "day", date: day)
          ),
          Line.new(
            label_key: "planner.dashboard.tasks.forgotten", count: counts.forgotten,
            href: routes.planner_forgotten_tasks_path
          )
        ]
      ),
      Card.new(
        title_key: "planner.dashboard.todos.title", href: routes.planner_todos_path,
        total: counts.todos, total_key: "planner.dashboard.todos.total",
        lines: [
          Line.new(
            label_key: "planner.dashboard.todos.urgent", count: counts.todos_urgent,
            href: routes.planner_todos_path
          )
        ]
      )
    ]
  end
end
```

It is a module with one method, like the other pieces that a manifest hook calls. The lines go to the same pages as the sidebar entries and the buttons: the numbers are the same, since they come from `Planner::Counts`.

In `app/models/planner/manifest.rb`, the manifest points at it, and gives the trash source what it needs to link each kind.

After `catch_up:`:

```ruby
# app/models/planner/manifest.rb (after catch_up:)
dashboard: ->(user, today) { Planner::Dashboard.cards(user, today) },
```

And the trash source gets two more fields:

```ruby
# app/models/planner/manifest.rb (in Core::TrashSource.new)
trash: Core::TrashSource.new(
  title_key: "planner.nav.groups.planner",
  route: :planner_trash_path,
  # i18n-tasks-use t("planner.trash.counts.event")
  # i18n-tasks-use t("planner.trash.counts.task")
  # i18n-tasks-use t("planner.trash.counts.todo")
  labels_key: "planner.trash.counts",
  counts: ->(user) { Planner::Trash.new(user).counts },
  total: ->(user) { Planner::Trash.new(user).total },
  kind_path: lambda do |kind|
    Rails.application.routes.url_helpers.planner_trash_path(type: kind)
  end,
  kinds_key: "planner.trash.kinds"
),
```

The names of the kinds, "Event", "Task", "Todo", are already in `planner.trash.kinds` since chapter 9, where the tabs of the trash use them.

The page:

```ruby
# app/controllers/home_controller.rb
class HomeController < ApplicationController
  def show
    @cards = Core::Modules.dashboard_cards(Current.user, today: Date.current)
  end
end
```

```erb
<%# app/views/home/show.html.erb %>
<%# The numbers change while the page is open, so Turbo must not cache the page for the Back button %>
<% content_for :head, tag.meta(name: "turbo-cache-control", content: "no-cache") %>
<div>
  <h1 class="text-3xl font-bold"><%= t(".title") %></h1>
  <p class="my-4"><%= t(".signed_in_as", email: Current.user.email_address) %></p>
  <%= render(Core::UI::CardGridComponent.new(label: t(".cards"))) do |grid| %>
    <% @cards.each do |card| %>
      <% grid.with_card do %>
        <%= render Core::UI::StatCardComponent.new(
              title: t(card.title_key), href: card.href, narrow_href: card.narrow_href,
              total: (t(card.total_key, count: card.total) if card.total_key),
              lines: card.lines.map { |line| {label: t(line.label_key, count: line.count), count: line.count, href: line.href, narrow_href: line.narrow_href} }
            ) %>
      <% end %>
    <% end %>
  <% end %>
</div>
```

`CardGridComponent` is the grid of chapter 9: a list of cards, announced with its length, in one column on a phone and more as the room grows. `:head` is the slot that the layout yields in the `<head>`.

The texts, in English first; copy the Italian twins. In `config/locales/core/en.yml`:

```yaml
# config/locales/core/en.yml (merge)
core:
  dashboard:
    trash:
      title: Trash
      total:
        one: "%{count} item"
        other: "%{count} items"
home:
  show:
    cards: Overview
```

In `config/locales/planner/en.yml`:

```yaml
# config/locales/planner/en.yml (merge)
planner:
  dashboard:
    events:
      important: Important
      missed: Missed events
      this_week: This week
      title: Events
      today: Today
    tasks:
      forgotten: Forgotten tasks
      this_week: This week
      title: Tasks
      today: Today
    todos:
      title: Todos
      total:
        one: "%{count} to do"
        other: "%{count} to do"
      urgent: Urgent
```

The labels and totals are made plural by the count, as the other texts of the app are. The cards and lines pass the keys as literal `title_key:`, `total_key:` and `label_key:` arguments, and the view translates them. `title_key:` and `total_key:` are new names for the scanner of chapter 4. In `config/i18n-tasks.yml`:

```yaml
# config/i18n-tasks.yml (in the scanner at the end)
patterns: [['\b(?:label|title|total|group|subgroup|badge_label)_key:\s*%{key}', "%{key}"]] %>
```

Run the tests of the step again: they pass. Then the system tests of the home page, since they are the ones that open the page in a browser:

```bash
bin/rails test test/system/home_test.rb test/system/shell_test.rb
```

The block of the refresh is not there yet. Optionally, run `bin/ci`.

Sign in as the demo user and open the home page. Four cards. Press Tab: the title of the first card, then its lines, then the next card. Every link has a visible outline. Click "Missed events" in the card of Events, and then Back: the page is drawn again, with the numbers as they are now, not as they were. Shrink the window to a phone width: the cards stack in one column, and the title of Events leads to the agenda.

Commit: `Make the home page a dashboard`.

## 4. A simple refresh system for the dashboard

Depending on how the dashboard is used, it might stay open in the background for a long time, while users work on their items in a different tab or window, referring back to the dashboard as the general overview of the situation.

To support this scenario the dashboard needs some sort of auto-refresh system. The main one will be Hotwire's broadcasting, in steps 5 and 6: the server sends the page a message when a number changes. A message can be lost, though, for example when the connection drops, and it is not sent again. So the page also needs a simple way to catch up by itself.

That is what this step builds, with a Stimulus controller. It makes the page refresh when the browser shows it again, if it was drawn more than a minute earlier. It does not poll and it does not hold a connection open: the browser reports when the page is visible, and the page requests fresh numbers from the server only then. It cannot help a page that stays in view while the data changes, and that is what the broadcasts are for.

The rules:

- When the page becomes visible, and it was drawn at least a minute ago, it is visited again in place: the scroll place and the focus stay, since the page is set to morph (chapter 6: the same way a tick refreshes the calendar).
- A page that was seen a moment ago does not refresh. A page that becomes hidden does not refresh either.
- Each time Turbo draws the page, the minute starts again.

Start with the tests.

In `test/system/home_test.rb`, the block that you left out in the step before, `describe "refreshing when the page comes back"`, at the end of the file. Add the block:

```ruby
# test/system/home_test.rb (at the end of the class)
describe "refreshing when the page comes back" do
  # Only the browser sets the visibility of the page, so the test sets it with
  # the event that the browser sends
  def show_page(state)
    execute_script(<<~JS, state)
      const state = arguments[0]
      Object.defineProperty(document, "visibilityState", { configurable: true, get: () => state })
      Object.defineProperty(document, "hidden", { configurable: true, get: () => state === "hidden" })
      document.dispatchEvent(new Event("visibilitychange"))
    JS
  end

  before do
    Planner::Item.delete_all
    sign_in_through_form users(:member)
    visit root_path
    assert_selector "main article li a", text: "0 Urgent"
  end

  it "shows what changed while it was away, keeping the place and the focus" do
    Planner::Todo.create!(user: users(:member), title: "Behind your back", priority: "urgent")
    find("main [data-controller~=refresh-after-absence]").execute_script("this.dataset.refreshAfterAbsenceSecondsValue = 0")
    execute_script("window.scrollTo(0, 40)")
    find("main article li a", text: "0 Urgent").send_keys(:tab) # focus is somewhere on the page
    focused = evaluate_script("document.activeElement.outerHTML")
    show_page("hidden")
    show_page("visible")
    assert_selector "main article li a", text: "1 Urgent"
    assert_selector "main article h2", text: "1 to do"
    assert_equal focused, evaluate_script("document.activeElement.outerHTML")
  end

  it "does not refresh a page seen a moment ago" do
    Planner::Todo.create!(user: users(:member), title: "Behind your back", priority: "urgent")
    show_page("hidden")
    show_page("visible")
    sleep 0.5
    assert_selector "main article li a", text: "0 Urgent"
  end

  it "never refreshes while the page is hidden" do
    Planner::Todo.create!(user: users(:member), title: "Behind your back", priority: "urgent")
    find("main [data-controller~=refresh-after-absence]").execute_script("this.dataset.refreshAfterAbsenceSecondsValue = 0")
    show_page("hidden")
    sleep 0.5
    assert_selector "main article li a", text: "0 Urgent"
  end
end
```

A test cannot make a tab go to the background, so it does what the browser would do: it redefines `document.visibilityState` and fires the same event.

To not wait a minute, the first and the last test turn the minute to zero through the data attribute of the controller (the value is read each time, so changing the attribute changes it).

The middle test keeps the minute, and it shows that no request is made. It waits half a second to be sure, and it can pass for the wrong reason if the controller is missing, so the first test is the one that proves the refresh.

Run it:

```bash
bin/rails test test/system/home_test.rb
```

The new tests fail: there is no `refresh-after-absence`.

The controller:

```javascript
// app/javascript/controllers/refresh_after_absence_controller.js
import { Controller } from "@hotwired/stimulus"

// Refreshes the page when it comes back after being away.
//
// The refresh is a Turbo visit to the same address with action `replace`. The
// page morphs, so the scroll position and the focus are kept.
//
// It is away when it is out of view, in another tab or in a minimized window.
// When it becomes visible again it is refreshed if it was rendered at least
// `seconds` ago, so switching back and forth quickly does nothing. It does
// nothing when it becomes hidden.
export default class extends Controller {
  static values = { seconds: { type: Number, default: 60 } }

  connect() {
    this.renderedAt = Date.now()
    this.onVisibility = () => this.refreshIfOld()
    this.onRender = () => {
      this.renderedAt = Date.now()
    }
    document.addEventListener("visibilitychange", this.onVisibility)
    document.addEventListener("turbo:render", this.onRender)
  }

  disconnect() {
    document.removeEventListener("visibilitychange", this.onVisibility)
    document.removeEventListener("turbo:render", this.onRender)
  }

  refreshIfOld() {
    if (document.visibilityState !== "visible") return
    if (Date.now() - this.renderedAt < this.secondsValue * 1000) return

    this.refresh()
  }

  refresh() {
    this.renderedAt = Date.now()
    Turbo.visit(location.href, { action: "replace" })
  }
}
```

The listeners are on `document`, since the page is what changes visibility, and they are taken away when the controller disconnects. `Turbo.visit(location.href, { action: "replace" })` is the same visit that the current-time line of chapter 6 makes at midnight: it replaces the page in history, so Back does not go through each refresh. With the morph that the page asks for, Turbo changes what is different and keeps the rest, the focused link included.

The page is set to morph and gets the controller. In `app/views/home/show.html.erb`, at the top, and on the element that wraps the page:

```erb
<%# app/views/home/show.html.erb (the top of the file) %>
<%# Refreshes in place when the page comes back; morphing keeps the scroll position and the focus %>
<% turbo_refreshes_with method: :morph, scroll: :preserve %>
```

```erb
<%# app/views/home/show.html.erb (the element that wraps the page) %>
<div data-controller="refresh-after-absence" data-refresh-after-absence-seconds-value="60">
```

Run the system tests again: they pass. Optionally, run `bin/ci`.

Look at it by hand. Open the home page in a browser tab, and in another tab tick a todo or make an urgent one. Go back to the first tab: if less than a minute passed, nothing changes. Wait a minute, leave the tab and come back: the numbers change with no flicker, and if you had focus on a link, you still have it.

This covers the return to the page. It does not cover a page that stays in view while the data changes, on a second screen for example. The next two steps do.

Commit: `Refresh the dashboard when it comes back into view`.

## 5. Sending a message when a number changes

The refresh of the step before works when the user comes back to the page. It does not help a page that stays in view, on a second screen for example, while the user changes something on the first. For that the server has to send a message when a number changes, and the page has to receive it. This step is the first half, the sending. The next step is the receiving.

Turbo can refresh a page when the server sends it a "refresh" message over Action Cable, the websocket connection that comes with Rails. In a Rails application the usual way to send it is a model callback. Here that is not enough: several writes of this application skip the callbacks on purpose, because they change many rows in one statement. These are `update_all`, `insert_all!`, `delete_all` and `update_columns`, and they are used when the done todos go to the trash, when a series is deleted, when the trash is emptied or purged, when a record is trashed or restored, and when the catch-up of chapter 13 makes the missed events.

So the message cannot depend on the callbacks alone. We need a way to send it that does not, and Core is the right place for it: the message means "a number needed by the dashboard may have changed", and the dashboard is the home page, which Core owns. Core sends the message, and each module decides when to make Core send it.

This is the way back into the conventions: the statements that skip the callbacks stay as they are, and each one gets a call to Core that sends the message they would have sent.

The rules:

- There is one stream for each user, named by Core. A module calls Core and does not depend on what receives the message.
- A message means "a number may have changed". It carries nothing: the page requests the new numbers from the server, as in the step before.
- Only a change that moves a number sends the message. For an item that is a change of its state, its done time, its day, its priority, whether it tracks done, or the series it belongs to. A new title or new notes send nothing. Neither does an occurrence of a series saved as it was drawn: the event was already counted when it was not saved. An occurrence saved as cancelled, on another day, or late and not done changes a number, and sends the message.
- Nothing is sent before the data is committed: a page that refreshed first would read the old numbers.
- The writes of one transaction send one message for each user, not one for each write.
- There is no job. The message is sent from the process that made the change, as soon as the transaction commits. A job needs a worker running, and without one the message would never be sent and nothing would report an error.

A message costs little. In production Solid Cable writes each one as a row in its own database and deletes it after a day (`message_retention` in `config/cable.yml`), whether a page is subscribed or not. Changes are rare compared with the times a page is looked at, so a message for each change is much less work than a refresh for each look.

Start with the tests.

The tests count the messages that are sent, with `capture_turbo_stream_broadcasts`. [Turbo](https://github.com/hotwired/turbo-rails) adds that helper to the test classes only after Action Cable has been used in the process, so a test that runs before anything else uses Action Cable fails with "undefined method `capture_turbo_stream_broadcasts`", depending on the order of the tests. Include the helper yourself, in `test/test_helper.rb`:

```ruby
# test/test_helper.rb (after the other require lines)
require "turbo/broadcastable/test_helper"
```

```ruby
# test/test_helper.rb (in ActiveSupport::TestCase, after include CatchUpMode)
include Turbo::Broadcastable::TestHelper
```

Copy [`test/models/core/overview_test.rb`](../files/14-home-dashboard/test/models/core/overview_test.rb). It checks that every user has a stream of their own, that a refresh goes only to its user, that the calls of one transaction send one message, that a rolled back transaction sends none and does not stop the next one, and that `announce` returns what its block returns and sends nothing if the block raises.

Copy [`test/models/planner/overview_announcements_test.rb`](../files/14-home-dashboard/test/models/planner/overview_announcements_test.rb). It goes through every place that changes a number: an item made, destroyed, trashed or restored, and each column the counts read, with a title and notes that stay silent; the three kinds of occurrence; a series made, changed and destroyed; and the writes that run no callbacks, which are the catch-up, deleting a series with all its events, restoring it, emptying the trash and the two purges. The catch-up makes several events and sends one message.

In `test/controllers/planner/done_todos_controller_test.rb`, one more example, after the first one. Copy [the file](../files/14-home-dashboard/test/controllers/planner/done_todos_controller_test.rb): the request that trashes the done todos sends one message to the stream of the user.

Run them:

```bash
bin/rails test test/models/core/overview_test.rb test/models/planner/overview_announcements_test.rb test/controllers/planner/done_todos_controller_test.rb
```

They fail: there is no `Core::Overview`.

The module of Core:

```ruby
# app/models/core/overview.rb
# Sends a message to the open home pages of a user when a number that they
# show may have changed.
#
# The message is a Turbo "refresh" on a stream of the user. It carries no
# numbers: the page that receives it requests the new numbers from the server.
#
# A module calls `refresh` when it changes something that a card counts, or
# wraps a bulk write in `announce`. A bulk write (`update_all`, `insert_all!`,
# `delete_all`) runs no callbacks, so no other code would send the message.
#
# Nothing is sent before the data is committed: a page that refreshed first
# would read the old numbers. The users are remembered in `Current`, so the
# writes of one transaction send one message for each user, not one for each
# write.
#
# The users are a set, not a single user. A request changes the data of the
# signed-in user, but a purge changes the data of several users in one pass, and
# a job has no signed-in user at all.
module Core::Overview
  # The streamables of the stream of a user, for `turbo_stream_from` and for the
  # tests.
  def self.stream(user_id) = ["overview", user_id]

  # Sends a refresh to the user once the open transactions have committed.
  #
  # The callback is registered on every call, because a transaction that is
  # rolled back drops it. Sending twice is harmless: the second call finds
  # no user left to send to.
  def self.refresh(user_id)
    (Current.overview_users ||= Set.new) << user_id
    ActiveRecord.after_all_transactions_commit { send_pending }
  end

  # Runs the block, which writes, and then sends the message. Returns what the
  # block returns, so it can wrap an expression.
  def self.announce(user_id)
    yield.tap { refresh(user_id) }
  end

  def self.send_pending
    users = Current.overview_users
    Current.overview_users = nil
    users&.each { |id| Turbo::StreamsChannel.broadcast_refresh_to(*stream(id)) }
  end
  private_class_method :send_pending
end
```

`ActiveRecord.after_all_transactions_commit` runs its block when the outermost open transaction commits, at once if none is open, and never if the transaction is rolled back. That is what keeps the message after the data. The set of users in `Current` is what makes the writes of one transaction send one message: the first callback to run sends for all the users that it finds, and the others find the set empty.

The users are a set because one user is not always the case. In a request the data changed is the data of the signed-in user, but `Current` lasts for a request or a job, not for a user. A purge deletes the rows of every user in one pass, and a job has no signed-in user: the owners of the rows are the only ones who can be named. With a single value, a second user would replace the first, and one of them would never receive the message. A set also drops the repeats by itself.

`Current` has a new attribute for it. In `app/models/current.rb`:

```ruby
# app/models/current.rb
class Current < ActiveSupport::CurrentAttributes
  attribute :session, :first_weekday, :counts, :overview_users
  delegate :user, to: :session, allow_nil: true
end
```

The columns that the counts read are named next to the counts, so that the two stay together.

In `app/models/planner/counts.rb`, at the top of the class:

```ruby
# app/models/planner/counts.rb (at the top of the class)
# The columns of `planner_items` that the numbers read. A save that changes
# none of them cannot change a number, so it sends no message to the home
# page (see Planner::Item). A column that a count starts to read goes here.
ITEM_ATTRIBUTES = %w[state done_at day priority tracks_done series_id occurrence_on].freeze
```

An item sends the message after it is saved or destroyed.

In `app/models/planner/item.rb`, after the validations:

```ruby
# app/models/planner/item.rb (after the validations)
# The home page shows counts of items, so a change sends it a message.
after_save { Core::Overview.refresh(user_id) if changes_counts? }
after_destroy { Core::Overview.refresh(user_id) }
```

and, as a private methods:

```ruby
# app/models/planner/item.rb (private, before can_change_state_to?)
# Whether the save that just ran changed something that the home page counts.
#
# An update does if it changed one of the columns that the counts read. A new
# row does, except an occurrence saved as it was drawn: it is the same event
# on the same day, and the unsaved one was already counted. It is not the
# same if it is not active, if it is on another day, or if it is late and
# open, which makes it a missed event.
def changes_counts?
  return saved_changes.keys.intersect?(Planner::Counts::ITEM_ATTRIBUTES) unless previously_new_record?

  late_and_open = tracks_done? && !done? && day.present? && day < Date.current
  !(occurrence? && active? && day == occurrence_on && !late_and_open)
end
```

`previously_new_record?` is true in a callback that follows the save that created the row. `saved_changes` has the columns the last save changed, as a hash.

A series sends the message after every change, since its unsaved occurrences are events that the counts include. In `app/models/planner/series.rb`, after the validations:

```ruby
# app/models/planner/series.rb (after the validations)
# Its unsaved occurrences are events of the home page counts, so any change
# to the series can change a number.
after_save { Core::Overview.refresh(user_id) }
after_destroy { Core::Overview.refresh(user_id) }
```

Now the writes that run no callbacks. Each one keeps its statement and gets the call around or after it.

A record that goes to the trash or comes back changes the Trash card and the counts of the lists, and it uses `update_columns`.

In `app/models/core/soft_deletable.rb`:

```ruby
# app/models/core/soft_deletable.rb (in the instance methods)
# Both send the message to the home page: `update_columns` runs no callbacks.
def trash = Core::Overview.announce(user_id) { update_columns(deleted_at: Time.current) }

def restore = Core::Overview.announce(user_id) { update_columns(deleted_at: nil) }
```

The purge removes what stayed in the trash too long, which changes the number in the Trash card. It can belong to several users, so it looks up their ids before it deletes.

In the same file, replace `purge_expired`:

```ruby
# app/models/core/soft_deletable.rb (in class_methods)
# Uses delete_all: no callbacks and no renumbering.
# The database cascade removes the records and their links.
#
# The number of things in the trash changes, so the message for the home
# page goes to each user who lost something.
def purge_expired(now = Time.current)
  users = purgeable(now).distinct.pluck(:user_id)
  purgeable(now).delete_all.tap { users.each { |id| Core::Overview.refresh(id) } }
end
```

"Delete all done" trashes a user's done todos with one statement. In `app/controllers/planner/done_todos_controller.rb`:

```ruby
# app/controllers/planner/done_todos_controller.rb (in destroy)
count = Core::Overview.announce(Current.user.id) do
  Core::Entity.where(id: done.select(:id)).update_all(deleted_at: Time.current)
end
```

Deleting a series with "All events" trashes the series and its events with two statements.

In `app/models/planner/recurrence/delete.rb`:

```ruby
# app/models/planner/recurrence/delete.rb (replace trash_part and trash_rows)
# The statements run no callbacks, so each one sends the message to the
# home page.
def trash_part(part)
  Core::Overview.announce(@series.user_id) { Planner::Series.where(id: part.id).update_all(deleted_at: @moment) }
  trash_rows(Planner::Event.where(series_id: part.id))
end

def trash_rows(rows)
  Core::Overview.announce(@series.user_id) do
    Core::Entity.where(id: rows.select(:id), deleted_at: nil).update_all(deleted_at: @moment)
  end
end
```

Restoring a series takes a whole group out of the trash.

In `app/models/planner/series.rb`, wrap the body of `restore_group`:

```ruby
# app/models/planner/series.rb (restore_group)
def restore_group
  group = self.class.where(user_id:, deleted_at:).where("id = :key OR chain_id = :key", key: chain_key)
  Core::Overview.announce(user_id) do
    self.class.transaction do
      group.where.not(materialized_through: nil)
        .update_all(["materialized_through = MAX(materialized_through, ?)", Date.current - 1])
      Core::Entity.where(id: Planner::Item.where(series_id: group.select(:id)).select(:id), deleted_at:)
        .update_all(deleted_at: nil)
      group.update_all(deleted_at: nil)
    end
  end
end
```

Two actions purge series: emptying the trash, below, and the hourly purge of what stayed in the trash too long. Each one sends the message itself, once for the whole action, so `purge` and `purge_ids` send nothing. In the same file, say so above both:

```ruby
# app/models/planner/series.rb (the end of the comment above purge)
#
# Sends no message to the home page: the caller does that once for the whole
# action (`Planner::Trash#empty!`, `purge_expired`).
```

```ruby
# app/models/planner/series.rb (the end of the comment above purge_ids)
#
# The statements below run no callbacks, and the caller of `purge` sends the
# message to the home page.
```

The hourly purge deletes the series of several users. Replace `purge_expired`, so that it collects the user ids first and sends the message to each of them at the end:

```ruby
# app/models/planner/series.rb (purge_expired)
# Purges the series that sat in the trash past their time.
#
# The purge runs for every user at once, so the refresh message for the home
# page goes to each user who lost a series.
def self.purge_expired(now = Time.current)
  users = purgeable(now).distinct.pluck(:user_id)
  purge(purgeable(now)).tap { users.each { |id| Core::Overview.refresh(id) } }
end
```

Emptying the trash is one call around what it already does. In `app/models/planner/trash.rb`:

```ruby
# app/models/planner/trash.rb (empty!)
def empty!
  groups = all_series_groups.size
  Core::Overview.announce(@user.id) do
    Planner::Series.transaction do
      Planner::Series.purge(Planner::Series.owned_by(@user).trashed)
      Core::Entity.where(id: scope.select(:id)).delete_all + groups
    end
  end
end
```

And the catch-up inserts its events in one statement.

In `app/models/planner/series/catch_up.rb`, in `insert_occurrences`, after `Planner::Item.insert_all!(rows)`:

```ruby
# app/models/planner/series/catch_up.rb (in insert_occurrences, after the insert)
# The statements above run no callbacks. The new events can be missed ones.
Core::Overview.refresh(user_id)
```

Two writes of the same kind are left alone, because they cannot change a number: the ones that move the events of a series to another part of the chain, and the one that detaches events a new rule no longer gives. The events are the same events on the same days.

Run the tests again: they pass. Optionally, run `bin/ci`.

Nothing in the browser has changed yet: the messages go to a stream with no subscriber. The tests are the proof for now.

Commit: `Send a refresh message when a number changes`.

## 6. The home page subscribes

This step is short because step 5 did the work: from here on the page uses the mechanism that Turbo provides, and only the subscription and the reconnection are left.

The home page has to subscribe to the stream. In `app/views/home/show.html.erb`, as the first line inside the element that has the controller:

```erb
<%# app/views/home/show.html.erb (the first line inside the div of the controller) %>
<%# Core::Overview sends a refresh on this stream when a number of the page changes. It is inside the element of the controller, which watches its connection %>
<%= turbo_stream_from(*Core::Overview.stream(Current.user.id)) %>
```

`turbo_stream_from` draws a `<turbo-cable-stream-source>` element. When it is in the page, it opens the connection to `/cable` (one for the whole page) and subscribes to the stream. The name of the stream is in the element, signed with the secret of the application, so a page cannot subscribe to the stream of another user by editing it.

The connection itself is accepted only with the cookie of a session of an active user: `ApplicationCable::Connection` has done that since chapter 3. A refresh message makes Turbo do what the first lines of the page set, `turbo_refreshes_with method: :morph, scroll: :preserve`: fetch the page again and change what is different. The scroll place and the focus stay. A page ignores a message about a request that it made itself, and ignores one that arrives while it is already loading a new version.

Nothing else is needed. Development uses the `async` adapter, which works inside one process, and the tests use the `test` adapter, which is the same adapter plus a record of what was sent. Production uses Solid Cable, which `config/cable.yml` already defines. The Content Security Policy allows the connection, since `connect_src` is `:self`, and the system tests would fail on a violation.

The refresh of the step before stays, and it gets a companion. A message that is sent while the page is not connected is lost, and it is not sent again. The connection drops when the server restarts or the network goes away, and the page, still in view, keeps its old numbers until the next change. The refresh on return does not detect that, since the page never left the screen.

The page can detect it, though. The `turbo-cable-stream-source` element has the attribute `connected` while its subscription is confirmed, and loses it when the connection drops. Action Cable connects again by itself, and the attribute comes back. That is the moment to refresh, and whatever the age of the page: the messages of the time between are gone.

The controller of the step before watches for it. In `app/javascript/controllers/refresh_after_absence_controller.js`, the comment at the top is rewritten, since the page is now away in two ways, `connect` and `disconnect` get a line each, and there is a new method:

```javascript
// app/javascript/controllers/refresh_after_absence_controller.js (the comment at the top, from "It is away" on)
// The page is away in two ways.
//
// It can be out of view, in another tab or in a minimized window. When it
// becomes visible again it is refreshed if it was rendered at least `seconds`
// ago, so switching back and forth quickly does nothing. It does nothing when
// it becomes hidden.
//
// Or the connection of its stream can drop. The messages sent meanwhile are
// lost, so when the connection is back the page is refreshed whatever its age.
```

```javascript
// app/javascript/controllers/refresh_after_absence_controller.js (the last line of connect)
this.watchStream()
```

```javascript
// app/javascript/controllers/refresh_after_absence_controller.js (the last line of disconnect)
this.streamObserver.disconnect()
```

```javascript
// app/javascript/controllers/refresh_after_absence_controller.js (a new method, after refresh)
// The stream element has the attribute `connected` while its subscription is
// confirmed, and loses it when the connection drops. The first time it
// appears is the page loading, not a return.
watchStream() {
  this.dropped = false
  this.streamObserver = new MutationObserver((records) => {
    for (const { target } of records) {
      if (!target.hasAttribute("connected")) {
        this.dropped = true
      } else if (this.dropped) {
        this.dropped = false
        this.refresh()
      }
    }
  })
  this.streamObserver.observe(this.element, {
    subtree: true,
    attributes: true,
    attributeFilter: ["connected"]
  })
}
```

A `MutationObserver` reports changes to attributes. This one watches the element of the controller and everything inside it, which is why the stream element is the first line of that `div`. The flag `dropped` records that the connection dropped: the attribute disappearing sets it, and the attribute coming back with the flag set is a return. Without the flag, the first connection of every page would refresh the page that was just drawn.

Two gaps are left, and they are small. A change committed in the fraction of a second between the server drawing the page and the browser subscribing is lost, and the next change or the next return corrects it. And a page that stays in view while the machine sleeps depends on Action Cable noticing that its connection went stale, which it does by itself but not at the same speed in every browser.

The tests of the step before now have a problem: the page would receive the change through its stream, and the tests would not prove anything about the refresh on return. So they cut the page off from the stream, as a dropped connection would. In `test/system/home_test.rb`, in the `before` of `describe "refreshing when the page comes back"`, after the last assertion:

```ruby
# test/system/home_test.rb (the before of the refresh block)
# The page would receive the change through its stream and the tests would
# prove nothing about this refresh. Taking the element out cuts the page off
# from the stream, as a connection that dropped would.
execute_script("window.stream = document.querySelector('turbo-cable-stream-source'); window.stream.remove()")
```

The same block gets a test for the reconnection. It puts the element back, which is what a connection that returns looks like to the controller:

```ruby
# test/system/home_test.rb (in the refresh block)
it "refreshes when the connection of the stream comes back, whatever the age of the page" do
  Planner::Todo.create!(user: users(:member), title: "Behind your back", priority: "urgent")
  sleep 0.5
  assert_selector "main article li a", text: "0 Urgent"
  execute_script("document.querySelector('[data-controller~=refresh-after-absence]').prepend(window.stream)")
  assert_selector "main article li a", text: "1 Urgent"
end
```

The todo is made while the page has no subscription, so no message reaches it. The page changes only when the element comes back, with a page that is seconds old, so it is the reconnection that did it and not the age.

Then, at the end of the class, the new block.

Copy [the file](../files/14-home-dashboard/test/system/home_test.rb) again, or add:

```ruby
# test/system/home_test.rb (at the end of the class)
describe "changes made while the page is open" do
  before do
    Planner::Item.delete_all
    sign_in_through_form member
    visit root_path
    assert_selector "main article li a", text: "0 Urgent"
  end

  it "shows a change made elsewhere without waiting for anything" do
    Planner::Todo.create!(user: member, title: "Behind your back", priority: "urgent")
    assert_selector "main article li a", text: "1 Urgent"
    assert_selector "main article h2", text: "1 to do"
  end

  it "keeps the place and the focus" do
    execute_script("window.scrollTo(0, 40)")
    find("main article li a", text: "0 Urgent").send_keys(:tab)
    focused = evaluate_script("document.activeElement.outerHTML")
    Planner::Todo.create!(user: member, title: "Behind your back", priority: "urgent")
    assert_selector "main article li a", text: "1 Urgent"
    assert_equal focused, evaluate_script("document.activeElement.outerHTML")
  end
end
```

The test creates the todo from the thread of the test. The server of the system tests runs in the same process, so the message reaches the page through the adapter, and the page reads the new numbers from the server. Turbo's test helpers make `visit` wait until the page is connected to its stream, so the todo cannot be created before the page is subscribed.

Run the system tests of the home page:

```bash
bin/rails test test/system/home_test.rb
```

Optionally, run `bin/ci`.

Look at it by hand. Open the home page in a window, and another window beside it on the same page, or on another screen. Tick a todo, make an urgent one, or trash an item in the second window. The first one changes at once, without being focused or reloaded, and if you had focus on a link, you still have it. In the developer tools of the browser, the network panel shows one websocket connection to `/cable`. Stop the server and start it again: the page connects again by itself.

Commit: `Update the dashboard when numbers change`.

## 7. Final checks

Run `bin/ci`, then check what the tests cannot.

The checks below tick and make todos and put things in the trash, and some of them empty it. They give the same results from a development database in its seeded state, so it is a good idea to reset it first. Stop the server if it is running: the reset replaces the database file, and a running server keeps using the old one. The reset deletes every record, so skip it if you want to keep your data, and expect that some checks need adjusting.

```bash
bin/rails db:reset
```

Start the server again and sign in as `demo-user@example.com`.

The first checks use one window, and the later ones use two.

### The cards

Open the home page. You should see four cards: Events, Tasks, Todos and Trash, in that order, with the Trash card last. Switch the theme and look at them in both themes.

Each number is the size of the list that its link opens. Click "Missed events" in the card of Events, then "Forgotten tasks" in the card of Tasks, and compare each with the number in the sidebar: they must be the same. The "Today" line of Tasks can be one less than the rows of the day in the Schedule, because the Schedule also shows the task that was ticked.

Make the window narrower and wider across 640 pixels. Below it, the title of Events and its line "This week" lead to the agenda, and the title of Tasks and its line "This week" lead to the day of the Schedule. From 640 pixels they lead to the calendar and to the week of the Schedule.

With only the keyboard, go through every link of the page. The focus should go through the title and the lines of each card in turn, and every link should have a visible outline.

### At 320 pixels

Open the home page at 320 pixels wide, in English and in Italian, with the panel of the menu open. Nothing should make the page scroll sideways.

### A change shows in the other window

Open the home page in a window, and open the application in a second window beside it, or on another screen. Do these in the second window, and look at the first after each one:

- Tick a todo that is not done, or make an urgent todo. The line "Urgent" and the total of Todos should change within a moment, without clicking anything in the first window.
- Move an event to the trash. The number in the Trash card should go up and the numbers of Events should go down. Restore it from the trash: they should go back.
- Use the button that moves the done todos to the trash. One change should be enough to update the numbers.
- Delete a series with "All events", restore it, and then delete it again and empty the trash. Each step should change the numbers of the first window.
- Change only the title or the notes of an event. The first window should not change, and the network panel of its developer tools should show no new request for the page.

If you had focus on a link of the first window, you should still have it after each update, and the scroll position should stay.

### One request for each change

Open the network panel of the developer tools on the first window, and make one change in the second. You should see one request for the page, not a series of them. If the requests repeat, the stream element is being replaced by each refresh and the controller takes that for a reconnection. In the same panel, the websocket connection to `/cable` should appear once.

### A connection that returns

Stop the server and start it again, with the home page open. The page should connect again by itself and refresh once. Then make a change in the second window: the first one should follow it again.

### A page that comes back

Open the home page in a tab and leave it for more than a minute, in another tab, with a change made meanwhile. When you come back, the numbers should change with no flicker. A page that you leave and come back to within a minute does not refresh.

### Lookbook

Open Lookbook and look at the card of numbers (five examples), in both themes. The one with long labels should not leave the card, and the one with narrow links should change its links when the frame crosses 640 pixels.

### Content Security Policy

Open the console of the browser on the home page. It should show no Content Security Policy errors, and the websocket connection should not be blocked.

What these checks and the tests cannot say is how a screen reader announces the numbers of the cards (a link reads "Events: 7 This week"), and how it treats a page that changes while it is being read: the page does not announce the new numbers. Try it with one if you can. Touch devices and browsers other than the one that the system tests use are also still to be tried, in particular for the websocket connection.

Those checks changed and trashed records. Reset the development database again if you want the next chapter to start from the seeded state. Stop the server first, and start it again when you need it:

```bash
bin/rails db:reset
```

## Checkpoint

Where you are: [`files/14-home-dashboard/`](../files/14-home-dashboard/) holds the files of this chapter.

`bin/ci` passes.

The home page is a dashboard of cards of numbers, each a link to the list it counts. It receives a message when a number changes, and it refreshes when it comes back into view or when its connection returns. The sidebar and the cards show the same numbers.

Next: [Chapter 15](15-mcp-server.md) adds the MCP server.
