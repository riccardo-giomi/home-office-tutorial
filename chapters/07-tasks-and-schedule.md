# 7 - Tasks and schedule

This chapter adds the second kind of planner item, the task, and a page that draws tasks on a time grid, the schedule.

A task is something to do on a day, with or without start and end times: "pay the rent", "buy stamps", "call the bank". It looks and behaves like an event wherever it can.

The difference is behavior: a task always has a done checkbox, and an event does not. A task can be abandoned, an event can also be cancelled, and both can be reopened.

The chapter starts by moving everything events and tasks have in common into one place: the time fields, the done and state behavior, the controller, the pages and the dialog. Then a task costs a model of a few lines and a controller of six.

At the end, "Schedule" is in the sidebar after "Agenda". A signed-in user creates tasks in a dialog, sees today's tasks (or a week of them) on a time grid with a strip for the untimed ones, ticks them in place, and abandons and reopens tasks and events.

## What you will have at the end

- `Planner::Task`, a second kind of item, and `Planner::Timed`, the concern that holds the time fields events and tasks share.
- `Planner::ItemsController`, one abstract controller for the pages every item has, with `EventsController` and `TasksController` as thin subclasses, and one set of views in `planner/items`.
- Type-specific text in `planner.kinds.event.*` and `planner.kinds.task.*`, found through a `kind_t` helper, so that shared pages never say "event" or "task".
- One completion route and one state route for any item: tick it, abandon it, cancel it (events), reopen it.
- An entry that says the state in words, never by dimming alone.
- `Planner::Calendar::Period` with its own list of views, so that the schedule offers a day and a week and the calendar a month, a week and a day.
- `/planner/schedule`: today's tasks by default, or a week, on the time grid of chapter 6.
- Demo tasks, including a short, overlapping, abandoned one that is the worst case for a card.
- Tests for all of it, including accessibility checks in both themes and a check at 320 pixels.

## The files for this chapter

Every file this chapter adds or changes is in [`files/07-tasks-and-schedule/`](../files/07-tasks-and-schedule/), at the same path it has in the application: 64 files. The text shows the parts that teach something and links the locale files and most tests. When in doubt, compare your file with the copy there.

The migration file name in the directory carries the timestamp of the original application. Yours will have the timestamp of the day you generate it.

Several files grow over two or more steps: the locale files, the routes, the item model, the item helper, the shared controller test.

The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter.

A few test files are copied twice: in the step where most of their examples pass, and again in the step that makes the rest pass. The text says which examples to leave out the first time.

Some files are deleted or replaced by files with another name. The directory lists them in [`REMOVED.md`](../files/07-tasks-and-schedule/REMOVED.md).

The Italian texts: the first time a step adds texts, copy their Italian twins from [`it.yml`](../files/07-tasks-and-schedule/config/locales/planner/it.yml) into your own file, and run `bundle exec i18n-tasks normalize`.

The twins have the same names as the English keys.

## Decisions of this chapter

- Tasks appear only in the schedule, and events only in the calendar and the agenda. The views are separate on purpose.
- An abandoned or cancelled item stays visible, subdued, with its state said in words beside the time and no done checkbox. There is no filter by state yet.
- Abandoning, cancelling and reopening need no confirmation, because each can be undone.
- A task always tracks done. The model sets it, the form has no field for it, and the database refuses any other value.
- An item that is not active cannot be ticked. It keeps its `done_at`, and abandoning a done task is allowed.
- The schedule has a day and a week. Under 640 pixels the week moves to the day, as in the calendar. There is no list alternative for the schedule itself.

---

## 1. Allow tasks in the items table

The table of chapter 5 accepts one type, `Planner::Event`. The first change of this chapter is in the database, because the database is where the rules about the type live.

Two rules change:

- the list of types gains `Planner::Task`,
- a task must track done, whatever the model says. An event may or may not.

Start with the test. Copy [`test/db/planner_items_constraints_test.rb`](../files/07-tasks-and-schedule/test/db/planner_items_constraints_test.rb). The examples that change:

```ruby
# test/db/planner_items_constraints_test.rb (the examples that change)
it "allows events and tasks, and nothing else yet" do
  assert_nothing_raised { insert_item(type: "Planner::Task", tracks_done: true) }
  rejects "chk_planner_items_type", type: "Planner::Todo", tracks_done: true
end

it "requires a task to track done" do
  rejects "chk_planner_items_done_always", type: "Planner::Task", tracks_done: false
  assert_nothing_raised { insert_item(type: "Planner::Event", tracks_done: false) }
end

it "keeps cancelled for events" do
  rejects "chk_planner_items_cancelled_events", type: "Planner::Task", tracks_done: true, state: "cancelled"
end
```

The last example is the one chapter 5 promised: until now every row was an event, so nothing could reach the rule "only an event may be cancelled". A task can.

Run `bin/rails test test/db/planner_items_constraints_test.rb`. The first two examples do not pass, both because of `chk_planner_items_type`. The third already passes: the database rejects the row by the rule of chapter 5.

Generate the migration and replace its contents:

```bash
bin/rails generate migration AllowTasksInPlannerItems
```

```ruby
# db/migrate/20261009170000_allow_tasks_in_planner_items.rb
class AllowTasksInPlannerItems < ActiveRecord::Migration[8.1]
  def change
    remove_check_constraint :planner_items, "type IN ('Planner::Event')", name: "chk_planner_items_type"
    add_check_constraint :planner_items, "type IN ('Planner::Event', 'Planner::Task')", name: "chk_planner_items_type"
    add_check_constraint :planner_items, "type = 'Planner::Event' OR tracks_done = 1", name: "chk_planner_items_done_always"
  end
end
```

SQLite cannot change a check constraint in place, so Rails removes the old one and adds a new one with the same name. `remove_check_constraint` is given the expression it removes: without it, Rails would not know what to put back when you roll the migration back.

Run `bin/rails db:migrate`.

Then check that the migration can be undone: run `bin/rails db:rollback`, look that `db/schema.rb` is the same as before the migration, and run `bin/rails db:migrate` again.

Run `bin/rails test test/db/planner_items_constraints_test.rb`. It passes.

Optionally, run `bin/ci`. It passes.

Commit: `Allow tasks in the items table`.

## 2. The shared timing and the task model

A task has what an event has: a day, and optionally a start and an end, typed as local `HH:MM` strings and stored as instants in UTC with the zone they were typed in.

All of that code is in `Planner::Event` today. The task needs it too, and copying it would be the first of many copies.

Move it into a concern, `Planner::Timed`. Then `Planner::Task` is the same as an event in time, and different in what it does with done and state, which lives in `Planner::Item`.

Start with the tests. Copy [`test/models/planner/task_test.rb`](../files/07-tasks-and-schedule/test/models/planner/task_test.rb). It says that a task:

- needs a title and a day,
- always tracks done, even when `0` is assigned,
- takes times like an event: a 30-minute default end, the same day, clear errors on a bad `HH:MM`,
- is done when ticked and not done when unticked.

Create `test/models/planner/item_test.rb` with the first example of a file that grows in step 5:

```ruby
# test/models/planner/item_test.rb
require "test_helper"

describe Planner::Item do
  describe ".kind" do
    it "names the type in lower case" do
      _(Planner::Event.kind).must_equal "event"
      _(Planner::Task.kind).must_equal "task"
    end
  end
end
```

`kind` is the key for everything that differs by type: the text of a flash, the title of a page, the label of a button. Step 3 uses it.

Then the fixtures. Copy [`test/fixtures/planner/items.yml`](../files/07-tasks-and-schedule/test/fixtures/planner/items.yml) and [`test/fixtures/core/entities.yml`](../files/07-tasks-and-schedule/test/fixtures/core/entities.yml). They keep the events of chapter 5 and gain:

- `pay_rent_task`: a timed task, 08:00 to 08:30 in Rome on 2026-10-07,
- `buy_stamps_task`: an all-day task,
- `done_task`: a task that is done,
- `abandoned_task`: a task that was abandoned,
- `passport_task`: a task a few days earlier than the others,
- `cancelled_event`: an event that was cancelled, on 2026-10-08,
- `other_users_task`: a task of another user.

Each item has an entity with the same label, as in chapter 5. The cancelled event is on a day of its own so that the agenda tests of chapter 6, which count headings, are not disturbed.

Run `bin/rails test`. The two new test files fail with `uninitialized constant Planner::Task`.

Create the concern. It takes what `Planner::Event` has about times, unchanged:

```ruby
# app/models/concerns/planner/timed.rb
# What events and tasks share: a day with an optional start and end, typed as local HH:MM strings
module Planner::Timed
  extend ActiveSupport::Concern

  DEFAULT_DURATION = 30.minutes
  CLOCK_TIME = /\A([01]\d|2[0-3]):[0-5]\d\z/

  included do
    # The form speaks local "HH:MM" strings; before_validation turns them into UTC instants
    attr_writer :start_time, :end_time

    before_validation :assemble_times, if: :times_given?
    before_validation :fill_end

    validate :times_are_consistent
  end

  def start_time = defined?(@start_time) ? @start_time : clock_time(starts_at)

  def end_time = defined?(@end_time) ? @end_time : clock_time(ends_at)

  private

  # ... times_given?, clock_time, assemble_times, read_clock, local_instant, fill_end,
  # end_of_start_day, times_are_consistent and local_date, moved from Planner::Event as they are
end
```

Create the file, then move into it, from `app/models/planner/event.rb`, the two constants, the `attr_writer`, the two callbacks and the validation (inside `included do`), the two public readers, and every private method except `forget_done_without_tracking`. [The finished file](../files/07-tasks-and-schedule/app/models/concerns/planner/timed.rb) has it all.

What is left in `Planner::Event` is what only an event does:

```ruby
# app/models/planner/event.rb
class Planner::Event < Planner::Item
  include Planner::Timed

  # An event has the done box only when the user turns it on
  before_validation :forget_done_without_tracking

  private

  def forget_done_without_tracking
    self.done_at = nil unless tracks_done?
  end
end
```

`done?` and `mark_done` leave the event as well, because a task has them too. They go into `Planner::Item`, with `kind`:

```ruby
# app/models/planner/item.rb (inside the class, after the scopes)
def self.kind = model_name.element

def done? = done_at.present?

def mark_done(done) = (self.done_at = (Time.current if done && tracks_done?))
```

`model_name.element` is the lower-case name without the namespace: `"event"` for `Planner::Event`, `"task"` for `Planner::Task`.

Now the task:

```ruby
# app/models/planner/task.rb
class Planner::Task < Planner::Item
  include Planner::Timed

  # A task is always done or not done: the flag is not the user's to switch off
  attribute :tracks_done, default: 1
  before_validation { self.tracks_done = 1 }
end
```

Three layers keep a task tracking done. The attribute default makes a new task show its checkbox before it is saved. The callback overrides anything assigned, including `0` from a hand-made request. The constraint of step 1 refuses the row if both fail.

The texts. A task's attributes have no entry of their own: Rails looks up a translation under `planner/task` and then under its parent, `planner/item`. Move the shared attribute names and error messages in `config/locales/planner/en.yml` from `planner/event` to `planner/item`, leaving `tracks_done` where it is, since only events have that field:

```yaml
activerecord:
  attributes:
    planner/event:
      tracks_done: Show a done checkbox
    planner/item:
      day: Day
      end_time: End time
      notes: Notes
      start_time: Start time
      title: Title
  errors:
    models:
      planner/item:
        attributes:
          day:
            not_start_day: must be the day it starts
          end_time:
            after_start: must be after the start time
            same_day: must be on the same day as the start
```

The message for `not_start_day` loses the word "event": one string now reads for both. Copy the Italian twins into your `it.yml` and run `bundle exec i18n-tasks normalize`.

Run `bin/rails test`. Everything passes: the event tests did not change, and they run on the concern now.

Optionally, run `bin/ci`. It passes.

Commit: `Add the task model with shared timing`.

## 3. One set of pages for any item

Events have pages: show, new, edit, delete, a dialog, a way back, a done checkbox.

A task needs the same pages. This step makes them work for any item, with events as the only kind. No user sees a difference; the tests prove it, and the next step adds the task in a few lines.

The pieces that are written for "event" today and become "item":

| Today                                                | Becomes                                                           |
| ---------------------------------------------------- | ----------------------------------------------------------------- |
| `Planner::EventDialog` (`event-dialog`)              | `Planner::ItemDialog` (`item-dialog`)                             |
| `Planner::EventPages`                                | `Planner::ItemPages`                                              |
| `Planner::EventsHelper`                              | `Planner::ItemsHelper`                                            |
| `PATCH /planner/events/:event_id/completion`         | `PATCH /planner/items/:item_id/completion`                        |
| `EventsController` with all the actions              | `ItemsController`, and `EventsController < ItemsController`       |
| `planner/events/{show,new,edit,_form,_show_content}` | `planner/items/...`                                               |
| texts under `planner.events.*`                       | `planner.items.*` (shared) and `planner.kinds.event.*` (per type) |

### The tests first

The tests change in their selectors (`item-dialog`, `item-form`, `delete-item`, `done_item_<id>`, the new route and text names), and the controller test is rearranged: what every kind of item must do is a module that the test of each kind includes.

Copy these files from [`files/07-tasks-and-schedule/test/`](../files/07-tasks-and-schedule/test/):

- `controllers/planner/shared_item_pages.rb`: the examples every kind of item must pass,
- `controllers/planner/events_controller_test.rb`: includes the module, and holds only what is specific to events,
- `controllers/planner/completions_controller_test.rb`,
- `controllers/planner/calendars_controller_test.rb` and `controllers/planner/agendas_controller_test.rb`,
- `system/planner/events_test.rb` and `system/planner/calendar_test.rb`,
- `system/planner/item_dialog_test.rb`, which keeps the call to `use_server_time_in_browser` after `travel_to` from chapter 6. Delete `system/planner/event_dialog_test.rb`, which it replaces.

Some examples wait for later steps. Delete them from the copies you just made; the steps bring them back:

- in `shared_item_pages.rb`, the example "offers the state changes the item can have, and a reopen once it has changed" (step 5),
- in `completions_controller_test.rb`, the last three examples, "does not tick an abandoned task either", "says so when the item cannot be ticked any more, instead of doing nothing" and "falls back to the page that lists the item's kind, not always the calendar" (step 4), because they use tasks and a task has no listing page yet.
- in `agendas_controller_test.rb`, the block `describe "entries that are not active"` at the end (step 5),
- in `item_dialog_test.rb`, the example "keeps the page behind in place when the first notice arrives, so nothing on it starts again" (step 5).

This is how the module opens, and how a kind plugs into it:

```ruby
# test/controllers/planner/shared_item_pages.rb (the start)
# The pages every item type has (new, create, show, edit, update, delete, the dialog, going back, other users).
# The including test says which type it is by defining:
#   item_class, kind          the model and its lower-case name ("event", "task")
#   sample                    a timed item of admin, on 2026-10-07 at 09:30 in Europe/Rome
#   all_day_sample            an all-day item of admin
#   foreign                   an item of another user
#   default_back(item)        where "Back" goes when the visit did not begin on a listed page
module SharedItemPages
  def self.included(base)
    base.class_eval do
      let(:admin) { users(:admin) }
      let(:param_key) { item_class.model_name.param_key }
      let(:collection_path) { polymorphic_path(item_class) }
      let(:copy) { ->(key, **options) { I18n.t("planner.kinds.#{kind}.#{key}", **options) } }
      # ... the examples
```

```ruby
# test/controllers/planner/events_controller_test.rb (the start)
class Planner::EventsControllerTest < ActionDispatch::IntegrationTest
  include SharedItemPages

  let(:item_class) { Planner::Event }
  let(:kind) { "event" }
  let(:sample) { planner_items(:dentist) }
  let(:all_day_sample) { planner_items(:holiday) }
  let(:foreign) { planner_items(:other_users_event) }

  def default_back(event) = planner_calendar_path(date: event.day.iso8601)
```

The module is written with `polymorphic_path`, the same helper the pages will use, and with the type's copy from `planner.kinds.<kind>.*`. Because nothing in it names an event, a task will pass the same examples in step 4.

Run `bin/rails test`. A lot fails: the new names do not exist.

### The dialog and the pages concern

Create `app/models/planner/item_dialog.rb`:

```ruby
# app/models/planner/item_dialog.rb
# The dialog of the calendar, the agenda and the schedule, in which item pages (show, new, edit) open
module Planner::ItemDialog
  ID = "item-dialog"
  FRAME_ID = "item-dialog-frame"
end
```

Delete `app/models/planner/event_dialog.rb`.

`Planner::EventPages` becomes `Planner::ItemPages`. It keeps what it has, with the new dialog name, and gains three things that were scattered:

```ruby
# app/controllers/concerns/planner/item_pages.rb
# What the item pages and the completion and state routes share: whether they were asked from the dialog of the
# calendar, the agenda and the schedule, and where a visit that began on one of those pages should return to.
module Planner::ItemPages
  extend ActiveSupport::Concern

  included do
    helper_method :in_dialog?, :back_location, :back_param, :default_back_page, :default_back_path
  end

  private

  # A frame request from the dialog: the page is shown over the calendar, which stays as it was
  def in_dialog? = turbo_frame_request_id == Planner::ItemDialog::FRAME_ID

  # The calendar or agenda page a full-page visit began on, when it says so and the address is one of ours
  def back_location = @back_location ||= Planner::BackLocation.parse(params[:back])

  # What to put in links and forms so the next page knows too: nothing when there is nothing to carry
  def back_param = back_location&.path

  # A change made in the dialog: the page behind refreshes (by morphing, so its scroll and view stay), the
  # dialog closes, and the notice shows after the refresh
  def dialog_done(notice)
    flash[:notice] = notice
    render turbo_stream: [turbo_stream.refresh(request_id: nil), turbo_stream.action(:close_dialog, Planner::ItemDialog::ID)]
  end

  # The page behind refreshes and the details inside the dialog are redrawn (morphed, so the focus stays on the
  # control just used); the dialog stays open. For changes made to an item that is being looked at.
  def redraw_dialog(item)
    render turbo_stream: [
      turbo_stream.refresh(request_id: nil),
      turbo_stream.update(Planner::ItemDialog::FRAME_ID, partial: "planner/items/show_content", locals: {item:}, method: :morph)
    ]
  end

  # Where "Back" goes when the visit did not begin on one of the listing pages: the page that lists this kind of
  # item, around the item's day
  def default_back_page(item) = item.class.listing_page

  def default_back_path(item) = public_send(:"planner_#{default_back_page(item)}_path", date: item.day&.iso8601)
end
```

- `redraw_dialog` used to live in the completions controller. The state route of step 5 needs it too, so it moves here.
- `default_back_page` asks the class which page lists it. That is how "Back" and the redirect after a tick learn that a task belongs to the schedule and an event to the calendar, without the code naming either.

Delete `app/controllers/concerns/planner/event_pages.rb`. Give the event its listing page:

```ruby
# app/models/planner/event.rb (after include Planner::Timed)
# The page that lists it, where "Back" goes by default
def self.listing_page = :calendar
```

### The completion route

Ticking is the same for every item that has a checkbox, so it gets a route of its own under `items`, not under `events`. Edit `config/routes.rb`:

```ruby
# config/routes.rb (inside namespace :planner)
resource :calendar, only: :show
resource :agenda, only: :show
resources :events, except: :index
resources :items, only: [] do
  resource :completion, only: :update
end
```

`resources :items, only: []` declares no routes of its own: it is a parent for the nested resource, which gives `planner_item_completion_path`. There is no items controller to reach.

Replace the completions controller:

```ruby
# app/controllers/planner/completions_controller.rb
class Planner::CompletionsController < ApplicationController
  include Planner::ItemPages

  def update
    item = Planner::Item.owned_by(Current.user).find(params[:item_id])
    if item.tracks_done? && item.active?
      item.mark_done(params[:done] == "1")
      item.save!
      flash[:notice] = item.done? ? t(".done", title: item.title) : t(".not_done", title: item.title)
    else
      flash[:alert] = t(".refused")
    end
    return redraw_dialog(item) if in_dialog?

    redirect_back_or_to default_back_path(item), status: :see_other
  end
end
```

- The item is found among the signed-in user's items of any type. `Planner::Item.owned_by(...).find` returns the subclass, so `item` is an event or a task. Someone else's id is a 404, as before.
- A tick is accepted only on an item that tracks done and is active. Anything else says so in an alert instead of doing nothing quietly. A hand-made request cannot tick a cancelled event.
- The redirect without a referer goes to the page that lists the kind of item, not always to the calendar.

Edit `app/helpers/planner/entries_helper.rb`, which builds the entries and the checkbox. `entry_attributes` takes any item and links with `polymorphic_path`, and the checkbox uses the new route and an id that does not name a type:

```ruby
# app/helpers/planner/entries_helper.rb
def entry_attributes(item)
  {
    title: item.title, href: polymorphic_path(item, back: request.fullpath), done: item.done?, link_data: {turbo_frame: Planner::ItemDialog::FRAME_ID},
    starts_at: item.starts_at, ends_at: item.ends_at, time_zone: item.time_zone,
    from: clock_minutes(item.start_time), to: clock_minutes(item.end_time),
    check: (completion_check(item) if item.tracks_done?)
  }
end

def completion_check(item)
  form_with url: planner_item_completion_path(item), method: :patch, data: {controller: "auto-submit"} do
    render Core::UI::CheckboxComponent.new(name: "done", checked: item.done?, label: t("planner.calendars.show.done_label", title: item.title),
      id: "done_item_#{item.id}", data: {action: "auto-submit#submit"})
  end
end
```

The first line of the file, a comment, now says "events and tasks". The rest of the helper stays as it is. The title and the navigation of the period stay in `calendar_helper.rb`.

### The controller

`Planner::ItemsController` holds what `EventsController` had, now written against `@item`. It is abstract: no route points at it. A subclass says which model it works on and which fields the form may set.

```ruby
# app/controllers/planner/items_controller.rb
# The pages every kind of item has (show, new, edit, delete), written once. A subclass names its model and its
# permitted fields; its views come from planner/items unless it has its own.
class Planner::ItemsController < ApplicationController
  include Planner::ItemPages

  before_action :set_item, only: %i[show edit update destroy]

  def show
  end

  def new
    @item = item_class.new(day: Date.current)
  end

  def create
    @item = item_class.new(item_params.merge(user: Current.user))
    if @item.save
      return dialog_done(kind_t("created")) if in_dialog?

      redirect_to back_path_or_default(@item), notice: kind_t("created")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @item.update(item_params)
      return dialog_done(kind_t("updated")) if in_dialog?

      redirect_to polymorphic_path(@item, back: back_param), notice: kind_t("updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  # Permanent until the trash exists
  def destroy
    @item.destroy!
    return dialog_done(kind_t("deleted")) if in_dialog?

    redirect_to back_path_or_default(@item), notice: kind_t("deleted"), status: :see_other
  end

  private

  def items = item_class.owned_by(Current.user)

  def set_item
    @item = items.find(params[:id])
  end

  # Never user_id, state, time_zone or done_at: those are not the form's to set
  def item_params = params.expect(item_class.model_name.param_key => permitted_attributes)

  def back_path_or_default(item) = back_location&.path || default_back_path(item)

  def kind_t(key, **options) = t("planner.kinds.#{item_class.kind}.#{key}", **options)
end
```

- `items` scopes by `Current.user` and by the subclass's `item_class`. An id of another user's item, or of an item of the other type, is a 404.
- `item_params` reads the parameters under the model's own key: `planner_event`, later `planner_task`.
- `kind_t` finds text that differs by type: "Event created." and "Task created.". Each is a separate string rather than "%{kind} created.", because in some languages the word around it changes with the noun. Italian is one of them.

The event controller shrinks to what only it knows:

```ruby
# app/controllers/planner/events_controller.rb
class Planner::EventsController < Planner::ItemsController
  private

  def item_class = Planner::Event

  def permitted_attributes = [:title, :notes, :day, :start_time, :end_time, :tracks_done]
end
```

### The views

Move the views of the event pages from `app/views/planner/events/` to `app/views/planner/items/`, and rewrite them against `item`:

- `show.html.erb`, `new.html.erb` and `edit.html.erb` use `@item`.
- `_form.html.erb` is split in two: the form with the fields every item has (`_fields`), and a place for the fields of one type (`_extra_fields`).
- `_show_content.html.erb` takes the local `item`.

Delete the old `show`, `new`, `edit`, `_form` and `_show_content` from `planner/events/`, and `app/helpers/planner/events_helper.rb`. The directory `app/views/planner/events/` keeps only one file, the event's own field.

The type's own fields are the interesting part. `ItemsController` renders the shared form, and the shared form renders `extra_fields`. Rails looks for the partial in the controller's own directory first and then in its parent's:

```erb
<%# app/views/planner/items/_form.html.erb %>
<%# time-offset: typing a start fills the end 30 minutes later until the end is typed by hand %>
<%= form_with model: item, id: "item-form", data: {controller: "time-offset", time_offset_minutes_value: Planner::Timed::DEFAULT_DURATION.in_minutes.to_i} do |form| %>
  <%= hidden_field_tag :back, back_param if back_param %>
  <%= render Core::UI::ErrorSummaryComponent.new(record: item) %>
  <%= render "fields", form:, item: %>
  <%= render "extra_fields", form:, item: %>
<% end %>
```

```erb
<%# app/views/planner/items/_extra_fields.html.erb %>
<%# Nothing beyond the shared fields; a type draws its own in planner/<type>/_extra_fields %>
```

```erb
<%# app/views/planner/events/_extra_fields.html.erb %>
<%= render Core::UI::FieldComponent.new(form:, attribute: :tracks_done, label: item.class.human_attribute_name(:tracks_done), as: :check_box) %>
```

For an event, `planner/events/_extra_fields` is found first and draws the done checkbox. For any controller that has no such file, the empty default in `planner/items` is used. A task will use the default.

This is Rails' view inheritance, not something this chapter adds. Every controller has a list of directories to search, its own first and then one for each parent class. Ask the controller in `bin/rails console`:

```ruby
Planner::EventsController._prefixes
# => ["planner/events", "planner/items", "application"]
```

Rails tries the directories in that order for every template and partial the controller renders, and uses the first file it finds. `Planner::ItemsController` is "abstract" only because no route points at it: it is an ordinary class, so its directory stays in the list of its subclasses.

`_fields.html.erb` holds the five fields every item has: title, day, start time, end time, notes.

Copy [`_fields.html.erb`](../files/07-tasks-and-schedule/app/views/planner/items/_fields.html.erb).
Two details come from the type's copy: labels come from `item.class.human_attribute_name`, and the hint under the times is `kind_t(item, "times_hint")`, since "all-day event" and "all-day task" are different sentences.

Copy [`new.html.erb`](../files/07-tasks-and-schedule/app/views/planner/items/new.html.erb) and [`edit.html.erb`](../files/07-tasks-and-schedule/app/views/planner/items/edit.html.erb).
What changed from the event versions: every text comes from `kind_t(@item, "...")`, the form's id is `item-form`, the delete confirmation is `delete-item`, and the links use `polymorphic_path(@item, ...)`.

The show page is a shell around the content that the dialog also draws:

```erb
<%# app/views/planner/items/show.html.erb %>
<% content_for :title, kind_t(@item, "show_title", title: @item.title) %>
<%# A tick saves and redirects back here: morphing keeps focus on the checkbox %>
<% turbo_refreshes_with method: :morph, scroll: :preserve %>
<%= item_frame do %>
  <%= render "show_content", item: @item %>
<% end %>
```

```erb
<%# app/views/planner/items/_show_content.html.erb %>
<%# The details of an item: a full page, or the content of the dialog. In the dialog there is no way back to
    draw (the dialog closes), and a tick redraws this part %>
<div class="w-full max-w-2xl">
  <%= render Core::UI::PageHeaderComponent.new(id: "dialog-title", title: item.title, back_href: (item_back_href(item) unless in_dialog?), back_label: item_back_label(item)) %>
  <dl class="grid gap-x-6 gap-y-4 sm:grid-cols-[8rem_1fr]">
    <dt class="font-semibold"><%= t("planner.items.show.when") %></dt>
    <dd>
      <%= format_date(item.day) %>
      <% if item.starts_at %>
        <br><%= format_time(item.starts_at, zone: item.time_zone) %>&ndash;<%= format_time(item.ends_at, zone: item.time_zone) %>
      <% else %>
        <br><%= t("core.ui.entry.all_day") %>
      <% end %>
    </dd>
    <% if item.tracks_done? %>
      <dt class="font-semibold"><%= t("planner.items.show.done") %></dt>
      <dd class="flex items-center gap-2">
        <%= completion_check(item) %>
        <% if item.done? %><span><%= t("planner.items.show.done_at_html", time: format_datetime(item.done_at)) %></span><% end %>
      </dd>
    <% end %>
    <% if item.notes.present? %>
      <dt class="font-semibold"><%= t("planner.items.show.notes") %></dt>
      <dd class="whitespace-pre-line wrap-anywhere"><%= item.notes %></dd>
    <% end %>
  </dl>
  <div class="mt-8">
    <%= render(Core::UI::ButtonComponent.new(href: polymorphic_path([:edit, item], back: back_param))) { kind_t(item, "edit") } %>
  </div>
</div>
```

Finally the helper that all these views use. It replaces `EventsHelper`:

```ruby
# app/helpers/planner/items_helper.rb
module Planner::ItemsHelper
  # In the dialog the page lives in the frame the dialog holds; a full page needs no frame (its own forms and
  # links must not be captured by one)
  def item_frame(&block) = in_dialog? ? turbo_frame_tag(Planner::ItemDialog::FRAME_ID, &block) : capture(&block)

  # Where "Back" goes: the page the visit began on, else the page of the item's own type around its day
  def item_back_href(item) = back_param || default_back_path(item)

  def item_back_label(item) = t("planner.items.back.#{back_location&.page || default_back_page(item)}")

  # Copy that differs by type ("Event created.", "Save event"): the shared pages never name a type
  def kind_t(item, key, **options) = t("planner.kinds.#{item.class.kind}.#{key}", **options)

  # The page's main action: opens the new-item form in the dialog over the page
  def new_item_button(item_class, label)
    render(Core::UI::ButtonComponent.new(href: new_polymorphic_path(item_class, back: request.fullpath), data: {turbo_frame: Planner::ItemDialog::FRAME_ID})) { label }
  end

  # The dialog the item pages open in, on every page that lists items
  def item_dialog = render(Core::UI::FrameDialogComponent.new(id: Planner::ItemDialog::ID, frame_id: Planner::ItemDialog::FRAME_ID))
end
```

`new_item_button` and `item_dialog` are the two pieces of page chrome the calendar and the agenda repeated. The schedule needs them too, so write them once. Edit `app/views/planner/calendars/show.html.erb` and `app/views/planner/agendas/show.html.erb`:

- in the toolbar, replace the `ButtonComponent` that opens the new-event form by `<%= new_item_button(Planner::Event, t(".new")) %>`,
- at the end, replace the `FrameDialogComponent` line by `<%= item_dialog %>`.

### The texts

Merge these keys into `config/locales/planner/en.yml`, inside `planner:`, and delete the whole `events:` block (`back`, `create`, `destroy`, `edit`, `form`, `new`, `show`, `update`), which these replace:

```yaml
completions:
  update:
    refused: That item cannot be ticked.
items:
  back:
    agenda: Back to agenda
    calendar: Back to calendar
  show:
    done: Done
    done_at_html: Done on %{time}
    notes: Notes
    when: When
kinds:
  event:
    back_to_item: Back to event
    created: Event created.
    delete: Delete event
    delete_confirm: Delete event
    delete_title: Delete this event?
    delete_warning: "“%{title}” will be deleted for good."
    deleted: Event deleted.
    edit: Edit event
    edit_title: "Edit event: %{title}"
    new_title: New event
    show_title: "Event: %{title}"
    submit: Save event
    times_hint: Leave both times empty for an all-day event.
    updated: Event updated.
```

(`completions.update.done` and `not_done` stay).

Copy the Italian twins into your `it.yml`, delete its `events:` block, and run `bundle exec i18n-tasks normalize`. `planner.kinds.*` and `planner.items.back.*` are looked up with a variable (`t("planner.kinds.#{item.class.kind}.#{key}")`), which `i18n-tasks` follows when it looks for unused keys.

Run `bin/rails test` and `bin/rails test:system`. Everything passes. Open Calendar and use an event: open it in the dialog, edit it, tick it, delete another. Nothing looks different.

Optionally, run `bin/ci`. It passes.

Commit: `One set of pages for any item`.

## 4. Task pages

With the pages written for any item, a task needs a controller of six lines, a listing page, some text and a route.

The tests are already in the shared module.

Copy [`test/controllers/planner/tasks_controller_test.rb`](../files/07-tasks-and-schedule/test/controllers/planner/tasks_controller_test.rb). It includes the module for tasks, and adds what only tasks have:

```ruby
# test/controllers/planner/tasks_controller_test.rb (the start)
class Planner::TasksControllerTest < ActionDispatch::IntegrationTest
  include SharedItemPages

  let(:item_class) { Planner::Task }
  let(:kind) { "task" }
  let(:sample) { planner_items(:pay_rent_task) }
  let(:all_day_sample) { planner_items(:buy_stamps_task) }
  let(:foreign) { planner_items(:other_users_task) }

  def default_back(task) = planner_schedule_path(date: task.day.iso8601)

  describe "what only tasks have" do
    before { sign_in_as admin }

    it "always tracks done, whatever the request says" do
      post planner_tasks_path, params: {planner_task: {title: "Pay", day: "2026-10-09", tracks_done: "0"}}
      assert_equal 1, Planner::Task.order(:id).last.tracks_done
    end

    it "has no field to switch the done checkbox off" do
      get new_planner_task_path
      assert_select "input[name='planner_task[tracks_done]']", 0
    end
    # ...
```

The file also has a block, `describe "in Italian"`, about the words for the states. Leave it out for now: it waits for step 5. Delete it from your copy.

Copy [`completions_controller_test.rb`](../files/07-tasks-and-schedule/test/controllers/planner/completions_controller_test.rb) again, this time with the three examples you left out: they are about tasks.

Run `bin/rails test`. The task tests fail: `undefined method 'planner_task_path'`, and `undefined method 'listing_page'` where a page goes back.

The routes. Edit `config/routes.rb`:

```ruby
# config/routes.rb (inside namespace :planner)
resource :calendar, only: :show
resource :agenda, only: :show
resource :schedule, only: :show
resources :events, except: :index
resources :tasks, except: :index
resources :items, only: [] do
  resource :completion, only: :update
end
```

`resource :schedule` is there because the task pages lead back to it. The page itself is step 7; until then, the route has no controller.

The controller, and the listing page:

```ruby
# app/controllers/planner/tasks_controller.rb
class Planner::TasksController < Planner::ItemsController
  private

  def item_class = Planner::Task

  def permitted_attributes = [:title, :notes, :day, :start_time, :end_time]
end
```

```ruby
# app/models/planner/task.rb (after include Planner::Timed)
def self.listing_page = :schedule
```

`permitted_attributes` has no `tracks_done`. A task has no `_extra_fields` of its own, so its form is the shared one: no checkbox to switch done off. Its show page has the checkbox, because `tracks_done?` is always true.

The texts. Merge into `config/locales/planner/en.yml`, inside `planner:`:

```yaml
items:
  back:
    schedule: Back to schedule
kinds:
  task:
    back_to_item: Back to task
    created: Task created.
    delete: Delete task
    delete_confirm: Delete task
    delete_title: Delete this task?
    delete_warning: "“%{title}” will be deleted for good."
    deleted: Task deleted.
    edit: Edit task
    edit_title: "Edit task: %{title}"
    new_title: New task
    show_title: "Task: %{title}"
    submit: Save task
    times_hint: Leave both times empty for an all-day task.
    updated: Task updated.
```

Add the Italian twins and normalize.

Run `bin/rails test`. Everything passes. You can see the task form at `/planner/tasks/new`.

A task you save there ends on an error page, because the schedule it returns to does not exist yet: `uninitialized constant Planner::SchedulesController`. The tests do not follow that redirect.

Optionally, run `bin/ci`. It passes.

Commit: `Add the task pages`.

## 5. Abandon, cancel and reopen

An item that will not happen has to leave the list without disappearing: abandoned (a task or an event nobody will do) or cancelled (an event that was called off). Both can be undone, so there is no confirmation.

The rules belong to the model: from active, a task can be abandoned; an event can be abandoned or cancelled; from abandoned or cancelled, any item can be reopened. Anything else is refused.

Start with the tests. Copy:

- [`test/models/planner/item_test.rb`](../files/07-tasks-and-schedule/test/models/planner/item_test.rb), which now has the table of cases,
- [`test/controllers/planner/states_controller_test.rb`](../files/07-tasks-and-schedule/test/controllers/planner/states_controller_test.rb),
- the complete [`shared_item_pages.rb`](../files/07-tasks-and-schedule/test/controllers/planner/shared_item_pages.rb), [`tasks_controller_test.rb`](../files/07-tasks-and-schedule/test/controllers/planner/tasks_controller_test.rb) and [`agendas_controller_test.rb`](../files/07-tasks-and-schedule/test/controllers/planner/agendas_controller_test.rb), with the examples you left out,
- in the copy of `tasks_controller_test.rb`, delete the three lines of the first example in `describe "in Italian"` that request the schedule (`get planner_schedule_path(...)` and the two `assert_select "li"` that follow). The schedule page comes in step 7, which brings them back,
- [`test/components/core/ui/entry_component_test.rb`](../files/07-tasks-and-schedule/test/components/core/ui/entry_component_test.rb),
- the complete [`item_dialog_test.rb`](../files/07-tasks-and-schedule/test/system/planner/item_dialog_test.rb), with the example you left out: it abandons an event from the dialog and checks that the page behind is updated in place when its first notice appears, which is what `<div id="flash">` in the layout of chapter 4 is for.

The table in the model test is the rulebook:

```ruby
# test/models/planner/item_test.rb (the cases)
cases = [
  [:pay_rent_task, "abandoned", true, "abandoned"],
  [:pay_rent_task, "cancelled", false, "active"],
  [:dentist, "cancelled", true, "cancelled"],
  [:dentist, "abandoned", true, "abandoned"],
  [:abandoned_task, "active", true, "active"],
  [:cancelled_event, "active", true, "active"],
  [:dentist, "active", false, "active"],
  [:dentist, "banana", false, "active"],
  [:dentist, nil, false, "active"]
]
```

Each row is a fixture, a state asked for, whether the change is allowed and the state the item ends in. A task cannot be cancelled; an active item cannot be "reopened"; junk is just refused.

The remaining tests say that a state shows in words, beside the time, and not by dimming alone; that an abandoned or cancelled entry has no checkbox even if its event tracks done; that the show page offers only the changes the item can have; and that the Italian words for a state follow the gender of the kind (`Abbandonata` for a task, `Abbandonato` for an event).

Run `bin/rails test`. They fail.

The model. Edit `app/models/planner/item.rb`:

```ruby
# app/models/planner/item.rb
class Planner::Item < ApplicationRecord
  include Core::EntityRecord

  # The states an item can be moved to, from the state it is in.
  STATE_CHANGES = {"abandoned" => %w[active], "cancelled" => %w[active], "active" => %w[abandoned cancelled]}.freeze

  # ... (the associations, validations and scopes are as before)

  def self.kind = model_name.element

  def done? = done_at.present?

  def mark_done(done) = (self.done_at = (Time.current if done && tracks_done?))

  def state_changes = STATE_CHANGES.keys.select { |to| can_change_state_to?(to) }

  # Abandon (tasks, events), cancel (events), reopen
  def change_state(to)
    to = to.to_s
    can_change_state_to?(to) && update(state: to)
  end

  private

  def can_change_state_to?(to)
    STATE_CHANGES.fetch(to, []).include?(state) && (to != "cancelled" || is_a?(Planner::Event))
  end
end
```

`STATE_CHANGES` is keyed by the state you move to and lists the states you may move from. `state_changes` gives the page the buttons to draw, so the view does not repeat the rules, and `change_state` answers `true` or `false` and changes nothing when the move is not allowed. `update` runs the validations, so a row that cannot be saved is not moved either.

The route and the controller. Add the state next to the completion:

```ruby
# config/routes.rb (inside namespace :planner)
resources :items, only: [] do
  resource :completion, only: :update
  resource :state, only: :update
end
```

```ruby
# app/controllers/planner/states_controller.rb
# Abandon, cancel and reopen: the rules are the model's (Item#change_state); this only reports what happened
class Planner::StatesController < ApplicationController
  include Planner::ItemPages

  # What was done, by the state the item is in afterwards
  DONE = {"abandoned" => "abandoned", "cancelled" => "cancelled", "active" => "reopened"}.freeze

  def update
    item = Planner::Item.owned_by(Current.user).find(params[:item_id])
    if item.change_state(params[:state])
      flash[:notice] = item_copy(item, DONE.fetch(item.state))
    else
      flash[:alert] = t(".refused")
    end
    return redraw_dialog(item) if in_dialog?

    redirect_to polymorphic_path(item, back: back_param), status: :see_other
  end
end
```

Add `item_copy` to `Planner::ItemPages`, next to `redraw_dialog`. It is the controller's version of `kind_t`, for an item that is already loaded:

```ruby
# app/controllers/concerns/planner/item_pages.rb (inside the private methods)
# Copy that differs by type, for an item already loaded
def item_copy(item, key, **options) = t("planner.kinds.#{item.class.kind}.#{key}", **options)
```

The notice says what happened with the correct words for the kind: "Task abandoned." and "Event reopened.". A refusal is one sentence, the same for both.

The show page. In `_show_content.html.erb`, add a row for the state under "When", and replace the closing `div` with one that holds the edit button and a button per change the item can have:

```erb
<%# app/views/planner/items/_show_content.html.erb (after the "When" row) %>
<% unless item.active? %>
  <dt class="font-semibold"><%= t("planner.items.show.state") %></dt>
  <dd><%= kind_t(item, "state_#{item.state}") %></dd>
<% end %>
```

The "Done" row follows the rule of the completion route: only an active item can be ticked. An abandoned or cancelled item has no box, even if it was done, and reopening it brings the row back. Change the condition of that row:

```erb
<%# app/views/planner/items/_show_content.html.erb (the "Done" row) %>
<% if item.tracks_done? && item.active? %>
```

```erb
<%# app/views/planner/items/_show_content.html.erb (the end) %>
<div class="mt-8 flex flex-wrap gap-2">
  <%= render(Core::UI::ButtonComponent.new(href: polymorphic_path([:edit, item], back: back_param))) { kind_t(item, "edit") } %>
  <% item.state_changes.each do |to| %>
    <%= state_button(item, to) %>
  <% end %>
</div>
```

Add `state_button` to `Planner::ItemsHelper`:

```ruby
# app/helpers/planner/items_helper.rb
STATE_BUTTONS = {"abandoned" => "abandon", "cancelled" => "cancel", "active" => "reopen"}.freeze

# One small form per state the item can move to (abandon, cancel, reopen); the rules are the model's
def state_button(item, to)
  form_with url: planner_item_state_path(item), method: :patch do
    safe_join([
      (hidden_field_tag(:back, back_param) if back_param),
      hidden_field_tag(:state, to, id: "state_#{item.id}_#{to}"),
      render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary)) { kind_t(item, STATE_BUTTONS.fetch(to)) }
    ].compact)
  end
end
```

Now the entries: an entry gets a new optional input, `state_label`: the state in words.

```ruby
# app/components/core/ui/entry_component.rb
def initialize(title:, href:, starts_at: nil, ends_at: nil, time_zone: nil, done: false, compact: false, link_data: {}, state_label: nil)
  # ... @state_label = state_label

# The state (abandoned, cancelled) is said in words after the time, never by the dimming alone
def time_text
  range = if @starts_at
    safe_join([helpers.format_time(@starts_at, zone: @time_zone), "–", helpers.format_time(@ends_at, zone: @time_zone)])
  else
    t("core.ui.entry.all_day")
  end
  @state_label ? safe_join([range, " · ", @state_label]) : range
end

def title_link
  label = @done ? safe_join([tag.s(@title), tag.span(" #{t("core.ui.entry.done")}", class: "sr-only")]) : @title
  link_to(label, @href, class: ["link inline-flex items-center min-h-6 wrap-anywhere", ("opacity-70" if @done || @state_label)], data: @link_data)
end
```

Edit the component: add the `state_label:` argument and its instance variable, replace `time_text` and `title_link` with the versions above, and update the comment on top ("optional check, time range, optional state, title link"). The component does not know "abandoned" or "cancelled" and has no text of the planner: the page passes the words in.

Then the helper that builds the entries passes them, and draws the checkbox only for an item that can still be ticked:

```ruby
# app/helpers/planner/entries_helper.rb
# A box only for an item that can still be ticked; one that was abandoned or cancelled says so instead
def entry_attributes(item)
  {
    title: item.title, href: polymorphic_path(item, back: request.fullpath), done: item.done?, link_data: {turbo_frame: Planner::ItemDialog::FRAME_ID},
    starts_at: item.starts_at, ends_at: item.ends_at, time_zone: item.time_zone,
    from: clock_minutes(item.start_time), to: clock_minutes(item.end_time),
    check: (completion_check(item) if item.tracks_done? && item.active?),
    state_label: (kind_t(item, "state_#{item.state}") unless item.active?)
  }
end
```

The grids, the month and the agenda hand every key of the hash to the entry except `check`, `from` and `to`, so none of them changes.

The texts. Merge into `config/locales/planner/en.yml`, inside `planner:`:

```yaml
items:
  show:
    state: State
kinds:
  event:
    abandon: Abandon event
    abandoned: Event abandoned.
    cancel: Cancel event
    cancelled: Event cancelled.
    reopen: Reopen event
    reopened: Event reopened.
    state_abandoned: Abandoned
    state_cancelled: Cancelled
  task:
    abandon: Abandon task
    abandoned: Task abandoned.
    reopen: Reopen task
    reopened: Task reopened.
    state_abandoned: Abandoned
    state_cancelled: Cancelled
states:
  update:
    refused: That change is not possible.
```

The state words are per kind because Italian says abandoned, cancelled and reopened differently for a masculine event and a feminine task. Add the Italian twins and normalize.

Now the previews. The entry has two new states to look at, and the time grid has its worst case.

Copy [`entry_component_preview.rb`](../files/07-tasks-and-schedule/test/components/previews/core/ui/entry_component_preview.rb), which gains `abandoned` and `cancelled`, and [`time_grid_component_preview.rb`](../files/07-tasks-and-schedule/test/components/previews/core/ui/time_grid_component_preview.rb), whose `short_entries` gain a short card with a state:

```ruby
# test/components/previews/core/ui/time_grid_component_preview.rb (in short_entries)
entry("Abandoned and short", 10 * 60 + 45, 11 * 60 + 15, state_label: "Abandoned")
```

A card is drawn at least 30 minutes tall, and the state is written after the time, which is the line that gets clipped in a short card. Anything added to a card must be tried here first.

Run `bundle exec i18n-tasks normalize`, `bin/rails test` and `bin/rails test:system`.

Then look at the previews in Lookbook: "Abandoned" and "Cancelled" in the entry examples, and the time grid examples `short_cards` and `short_cards_in_a_week`, where the last card is abandoned.

Look at the default width and at 320 pixels.

Check whether the state is readable in the shortest card and in a narrow column of the week; if it is clipped, say so in your notes: the word is in the page for a screen reader, but a sighted user sees only the dimming.

Open an event in the dialog and abandon it: the notice appears behind the dialog, the dialog now shows the state and a "Reopen" button, and the entry in the calendar says "Abandoned" and has no checkbox. Cancel an event, reopen it.

Optionally, run `bin/ci`. It passes.

Commit: `Abandon, cancel and reopen`.

## 6. Periods with their own views

The calendar offers a month, a week and a day. The schedule will offer a day and a week, and open on the day. `Planner::Calendar::Period` knows its views as a constant. Make it a parameter.

Start with the tests. Copy [`test/models/planner/calendar/period_test.rb`](../files/07-tasks-and-schedule/test/models/planner/calendar/period_test.rb). It gains a block:

```ruby
# test/models/planner/calendar/period_test.rb (the new block)
describe "with its own list of views (the schedule)" do
  def schedule_period(view: nil, date: nil) = Planner::Calendar::Period.new(view:, date:, first_weekday: 0, today:, views: %i[day week], default: :day)

  it "knows its views and defaults to the first" do
    _(schedule_period.views).must_equal %i[day week]
    _(schedule_period.view).must_equal :day
    _(schedule_period(view: "week").view).must_equal :week
  end

  it "falls back to the default for a view it does not offer, or junk" do
    ["month", "banana", "", nil].each { |view| _(schedule_period(view:).view).must_equal :day, view.inspect }
  end

  it "keeps its views when it moves or changes view" do
    _(schedule_period(view: "week").next.views).must_equal %i[day week]
    _(schedule_period.previous.view).must_equal :day
    _(schedule_period.with_view(:week).views).must_equal %i[day week]
    _(schedule_period.with_view(:month).view).must_equal :day
  end
end
```

A period that was moved or switched must remember its views, or "next" on the schedule would turn into a calendar. A view the page does not offer is the same as junk: it falls back to the default.

Run `bin/rails test test/models/planner/calendar/period_test.rb`. It fails: `unknown keywords: :views, :default`.

Edit `Period`:

```ruby
# app/models/planner/calendar/period.rb
attr_reader :view, :views, :date, :first_weekday

# views: the views this page offers (the schedule has two); default: the one used for anything else
def initialize(view:, date:, first_weekday:, today:, views: VIEWS, default: :month)
  @views = views
  @default = default
  @view = views.find { |candidate| candidate.to_s == view.to_s } || default
  @date = parse(date) || today
  @first_weekday = first_weekday
  freeze
end
```

The two methods that build a new period from this one pass both along:

```ruby
# app/models/planner/calendar/period.rb
def with_view(new_view) = self.class.new(view: new_view, date:, first_weekday:, today: date, views:, default: @default)

# in the private method shifted:
self.class.new(view:, date: moved, first_weekday:, today: date, views:, default: @default)
```

The calendar passes nothing and gets what it had: all three views, the month as the default.

The view switch of the navigation draws one tab per view of the period, not per view of the constant. Edit `period_nav` in `app/helpers/planner/calendar_helper.rb`: the line that builds `views:` iterates over `period.views` instead of `Planner::Calendar::Period::VIEWS`.

```ruby
# app/helpers/planner/calendar_helper.rb (inside period_nav)
views: period.views.map { |candidate| [t("planner.periods.views.#{candidate}"), path.call(**period.with_view(candidate).to_params), view == candidate] }
```

Run `bin/rails test`. Everything passes, and the calendar and the agenda still show three views.

Optionally, run `bin/ci`. It passes.

Commit: `Period views as a list`.

## 7. The schedule page

The schedule is the calendar's day and week without the month: it loads the signed-in user's tasks for the period, groups them by day and gives them to the time grid of chapter 6.
The time grid already knows how to draw all-day entries in a strip, overlaps side by side, a line for the current time, and "+N more".

Three things come with it: the calendar's time-grid branch moves into a partial both pages use, the sidebar gets its entry, and "Back" learns about the schedule.

Start with the tests. Copy:

- [`test/controllers/planner/schedules_controller_test.rb`](../files/07-tasks-and-schedule/test/controllers/planner/schedules_controller_test.rb),
- [`test/controllers/planner/tasks_controller_test.rb`](../files/07-tasks-and-schedule/test/controllers/planner/tasks_controller_test.rb), again, with the schedule lines in its Italian example,
- [`test/models/planner/back_location_test.rb`](../files/07-tasks-and-schedule/test/models/planner/back_location_test.rb),
- [`test/models/core/modules_test.rb`](../files/07-tasks-and-schedule/test/models/core/modules_test.rb),
- [`test/integration/sidebar_navigation_test.rb`](../files/07-tasks-and-schedule/test/integration/sidebar_navigation_test.rb),
- [`test/components/core/ui/icon_component_test.rb`](../files/07-tasks-and-schedule/test/components/core/ui/icon_component_test.rb).

The schedule's examples, in short:

- anonymous visitors are sent to sign in,
- by default the page is today's tasks and nothing else: not another day's, not events, not another user's,
- an all-day task is in the strip, a task has its done box, an abandoned one says so and has none,
- a task made in `Asia/Tokyo` by a user whose zone is `Europe/Rome` is on its own day, at its own wall-clock time,
- the week shows seven days from the user's first weekday, and a phone is sent to the day,
- `?view=month`, `?view=banana` and `?date=junk` never fail: they fall back to the day of today,
- the page makes one query for the items,
- the entries open in the dialog, "New task" is the main action, and the sidebar lists Schedule third in the Planner group.

The query test matters: the schedule asks for `Planner::Task.owned_by(user).on_days(range)`, which walks the index on `(user_id, type, day, starts_at)` in order, with no extra sorting.

Run `bin/rails test`. They fail: the route exists since step 4, but `Planner::SchedulesController` does not, and the sidebar and the icon do not know the schedule.

The controller:

```ruby
# app/controllers/planner/schedules_controller.rb
# The user's tasks, a day (the default: what is there to do today) or a week at a time, on a time grid
class Planner::SchedulesController < ApplicationController
  def show
    @period = Planner::Calendar::Period.new(view: params[:view], date: params[:date], first_weekday: effective_preferences.first_weekday,
      today: Date.current, views: %i[day week], default: :day)
    @tasks_by_day = Planner::Task.owned_by(Current.user).on_days(@period.range).group_by(&:day)
  end
end
```

The calendar and the schedule draw the same grid from the same hashes. Extract it. Create the partial:

```erb
<%# app/views/planner/_time_grid.html.erb %>
<%# One day or a week of entries on the time grid; more_href leads to where a day's overflow can be read; scroll says whether the page scrolls by itself to the current time when it opens %>
<%= render Core::UI::TimeGridComponent.new(
      days: ((period.view == :week) ? period.days_of_week : [period.date]).map { |date| {date:, entries: entries_by_day.fetch(date, [])} }, today: Date.current,
      agenda_href: more_href, now: Time.current, scroll:
    ) %>
```

In `app/views/planner/calendars/show.html.erb`, replace the `TimeGridComponent` call in the `else` branch by:

```erb
<%# app/views/planner/calendars/show.html.erb %>
<%= render "planner/time_grid", period: @period, entries_by_day: entries_by_day(@events_by_day), scroll: params[:date].blank?, more_href: ->(date) { planner_agenda_path(view: "day", date: date.iso8601) } %>
```

`scroll:` is the rule of chapter 6: the page scrolls to the current time only when the address has no date.

The parameter is called `agenda_href` in the component, because the calendar sends the overflow to the agenda. The schedule sends it to its own day. The component only needs a place to link.

The schedule view is the calendar's, without the month and the agenda link:

```erb
<%# app/views/planner/schedules/show.html.erb %>
<% content_for :title, t(".title_with_period", period: calendar_title(@period)) %>
<%# A tick saves and redirects back here: morphing keeps focus on the checkbox %>
<% turbo_refreshes_with method: :morph, scroll: :preserve %>
<%# Under 640 px only the day is shown, as in the calendar; the week needs more room %>
<div class="w-full" <%= tag.attributes(data: {controller: ("narrow-day" unless @period.view == :day), narrow_day_href_value: planner_schedule_path(**@period.with_view(:day).to_params)}) %>>
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
  <%= render(Core::UI::PageToolbarComponent.new) do |toolbar| %>
    <% toolbar.with_leading do %>
      <%= new_item_button(Planner::Task, t(".new")) %>
    <% end %>
  <% end %>
  <%= render period_nav(@period, label: t(".nav"), path: ->(**params) { planner_schedule_path(**params) }) %>
  <%= render "planner/time_grid", period: @period, entries_by_day: entries_by_day(@tasks_by_day), scroll: params[:date].blank?, more_href: ->(date) { planner_schedule_path(view: "day", date: date.iso8601) } %>
  <%= item_dialog %>
</div>
```

`entries_by_day` takes items of any kind: the entries of a task have the same shape as those of an event. It was called `calendar_entries_by_day` and took `events_by_day`. Now that it serves tasks as well, rename it in `app/helpers/planner/entries_helper.rb`, together with its parameter and the instance variable that remembers its result, and rename the calls in the calendar and agenda views:

```ruby
# app/helpers/planner/entries_helper.rb
def entries_by_day(items_by_day)
  @entries_by_day ||= items_by_day.transform_values { |items| items.map { |item| entry_attributes(item) }.each_with_index.sort_by { |entry, index| [entry[:from] || -1, entry[:to] || -1, index] }.map(&:first) }
end
```

The comment above it speaks of items instead of events. In the views, `calendar_entries_by_day(...)` becomes `entries_by_day(...)` (one call is left in the calendar, in the month branch, because the partial call you pasted already uses the new name; the agenda has one).

"New task" opens the task form in the dialog, on today by default.

"Back" learns about the schedule. Edit `app/models/planner/back_location.rb`: the allowed pages gain `schedule`, and the comment names it.

```ruby
# app/models/planner/back_location.rb
# Where a visit to an item began: the calendar, the agenda or the schedule, with its view and date.
# The item pages carry it in a `back` parameter and return to it. Only those pages (and a plain query string) are
# accepted, so the parameter can never send anyone to another page or site.
class Planner::BackLocation
  ALLOWED = %r{\A/planner/(?<page>calendar|agenda|schedule)(?:\?[A-Za-z0-9_=&%.:-]*)?\z}
```

The sidebar. The manifest of the Planner module lists its entries in order:

```ruby
# app/models/planner/manifest.rb (the navigation list)
Core::NavItem.new(label_key: "planner.nav.agenda", route: :planner_agenda_path, icon: :list, group_key: "planner.nav.groups.planner"),
Core::NavItem.new(label_key: "planner.nav.schedule", route: :planner_schedule_path, icon: :checklist, group_key: "planner.nav.groups.planner")
```

The entry has a new icon, `checklist`. Add it to the paths in `app/components/core/ui/icon_component.rb`, after `warning`, with the path from [the finished file](../files/07-tasks-and-schedule/app/components/core/ui/icon_component.rb).

The texts. Merge into `config/locales/planner/en.yml`, inside `planner:`:

```yaml
nav:
  schedule: Schedule
schedules:
  show:
    nav: Schedule navigation
    new: New task
    title: Schedule
    title_with_period: "Schedule: %{period}"
```

Add the Italian twins and normalize.

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

Start the server and open Schedule. There are no tasks yet: the next step adds some. Click "New task", fill the title and a start time, and save: the dialog closes, the task is on the grid and a notice says it was created. Tick it: the focus stays on the box.

Optionally, run `bin/ci`. It passes.

Commit: `Add the schedule page`.

## 8. Demo tasks

An empty schedule is hard to try. Add demo tasks to `db/seeds.rb`. The seeds already wipe the demo user's records and recreate them with fresh dates; the wipe now covers every kind of item, and the tasks are created below the events:

```ruby
# db/seeds.rb
Planner::Item.owned_by(demo_user).destroy_all
```

```ruby
# db/seeds.rb (below the events)
# Tasks around today: timed, all-day, done, abandoned (one of them short and overlapping, the worst case for a
# card) and older ones
[
  {title: "Write the report", days: 0, times: %w[09:00 10:30]},
  {title: "Water the plants", days: 0, times: %w[09:30 09:45], state: "abandoned"},
  {title: "Buy stamps", days: 0},
  {title: "Call the bank", days: 0, done: true},
  {title: "Book the train", days: 1, times: %w[14:00 14:30]},
  {title: "Sort the attic", days: -3, state: "abandoned"},
  {title: "Renew the passport", days: -5},
  {title: "Return the library book", days: -12}
].each do |attrs|
  Planner::Task.create!(user: demo_user, title: attrs[:title]) do |task|
    task.assign_attributes(day: Date.current + attrs[:days], state: attrs.fetch(:state, "active"))
    task.start_time, task.end_time = attrs[:times] if attrs[:times]
    task.mark_done(true) if attrs[:done]
  end
end
```

"Water the plants" is on purpose a card of 15 minutes, which the grid draws 30 minutes tall, abandoned, and overlapping "Write the report": the smallest space the entry has to fit its state in. The older tasks are not ticked, so a later chapter can show them as forgotten.

Copy [`test/seeds_test.rb`](../files/07-tasks-and-schedule/test/seeds_test.rb). It gains one example:

```ruby
# test/seeds_test.rb (the new example)
it "gives the demo user tasks around today, to try the schedule" do
  load_seed_as_development
  demo = User.find_by!(email_address: "demo-user@example.com")
  tasks = Planner::Task.owned_by(demo)
  _(tasks.count).must_equal 8
  _(tasks.where(day: Date.current).count).must_equal 4
  _(tasks.where(state: "abandoned").count).must_equal 2
  _(tasks.where.not(done_at: nil)).wont_be_empty
end
```

The example that runs the seeds twice and compares the tables covers the tasks too: there is still one set, however often it runs.

Run `bin/rails test test/seeds_test.rb`, then `bin/rails db:seed`. Sign in as `demo-user@example.com`, open Schedule and look at today: a timed task, an all-day task in the strip, a done task, and the short abandoned one beside the first. The grid opens at the current time, so later in the day the tasks are above it: scroll up. Open the week and the day before and after today.

Optionally, run `bin/ci`. It passes.

Commit: `Add demo tasks`.

## 9. Browser tests for tasks and the schedule

The tests of the schedule that run in a browser are the ones that need a browser: focus, the dialog, a narrow window and the accessibility checks.

Copy [`test/system/planner/schedule_test.rb`](../files/07-tasks-and-schedule/test/system/planner/schedule_test.rb).

It has:

- a task created in the dialog, with the notice behind it,
- a tick that keeps the focus on the box,
- an abandon from the dialog, which shows "Abandoned" in the schedule and removes the box, and a reopen that brings it back,
- the all-day strip, and the current-time line only when today is shown,
- a 320 pixel window on the week that lands on the day,
- a 255-character title that does not overflow at 320 pixels, on the schedule and on the task pages,
- three overlapping tasks in the week at 1280 pixels,
- the keyboard: the entry opens with Enter and Escape returns to it,
- axe in both themes, on the schedule (day and week, at 1400 and 320 pixels), a task page, the edit form and the open dialog.

An example of the first kind:

```ruby
# test/system/planner/schedule_test.rb (one example)
it "ticks a task in place and keeps focus on its box" do
  make_task "Pay the rent", start_time: "08:00", end_time: "08:30"
  visit planner_schedule_path
  id = "done_item_#{Planner::Task.find_by!(title: "Pay the rent").id}"
  find("##{id}").send_keys(:space)
  assert_text I18n.t("planner.completions.update.done", title: "Pay the rent")
  assert_selector "main s", text: "Pay the rent", visible: :all
  assert_equal id, active_id
end
```

To see that this example guards something, comment out `turbo_refreshes_with` in `app/views/planner/schedules/show.html.erb` and run the file: the focus is lost and it fails. Put the line back.

Run `bin/rails test:system`. Everything passes.

Optionally, run `bin/ci`. It passes.

Commit: `Add browser tests for tasks and the schedule`.

## 10. Final checks

Run `bin/ci`, then do what the tests cannot:

- Run `bin/rails db:seed`, sign in as `demo-user@example.com` and open Schedule. Today shows "Write the report", with "Water the plants" beside it, abandoned; "Buy stamps" in the strip above the grid; "Call the bank" ticked. Later in the day, scroll up to see them: the grid opens at the current time.
- Look at the abandoned card. Where there is room, "Abandoned" is written after the time. In the shortest card, and in a narrow column of the week, the word can be clipped, and the dimming is all you see; the word is still in the page for a screen reader, and the dialog always shows it. Open the Lookbook examples `short_cards` and `short_cards_in_a_week` of the time grid at 320 and at 1280 pixels, and write down what you see: the accessibility pass at the end of the tutorial decides whether the smallest card needs a cue that survives clipping.
- Open the week: seven columns from your first weekday, the line for the current time on today. Go to another week: no line. Narrow the window under 640 pixels: you land on the day, and nothing scrolls sideways.
- Create a task from "New task": the dialog opens over the schedule, has no done checkbox field, saves and closes, and a notice says it was created. Leave the times empty and it is in the strip.
- Tick a task with the space bar. The focus stays on the box and the page does not jump. Do the same inside the dialog.
- Abandon a task from its dialog. The schedule shows "Abandoned" beside the time and no box. Reopen it: the box is back. Cancel an event in the calendar and reopen it. Try to cancel a task: there is no such button.
- Open a task page directly with `?back=https://example.com`: the way back is the schedule, not that address.
- Copy the address of one of your tasks and open it as another user: a not-found page.
- Change your zone in Preferences to a distant one. A task still shows on its own day at the time it was created with.
- Change the language to Italian: the words for a state follow the kind ("Abbandonata" for a task, "Abbandonato" for an event).
- Switch to the dark theme and look at the schedule, a task page and the dialog.
- Use only the keyboard. Tab through the navigation, the entries and the boxes: each has a visible focus ring. Open an entry with Enter and close it with Escape: the focus goes back to the entry.
- Zoom the page to 200% in a window 640 pixels wide, which leaves 320 CSS pixels: nothing is cut off.
- Open the browser's console on every page: no Content Security Policy errors.

## Checkpoint

Where you are: [`files/07-tasks-and-schedule/`](../files/07-tasks-and-schedule/) holds the 64 files of this chapter.

`bin/ci` passes.

A user creates tasks, sees a day or a week of them on a time grid, and ticks them in place. Events and tasks share one controller, one set of pages, one dialog, one completion route and one state route. Abandoning, cancelling and reopening follow rules that the model owns, and the state is always said in words.

Next: [Chapter 8](08-todos.md) adds todos: items without a day, with priorities and an order the user can change.
