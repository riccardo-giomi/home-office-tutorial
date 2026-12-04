# 8 - Todos

This chapter adds the third kind of planner item, the todo, and a page that lists todos in an order the user chooses.

A todo is something to do with no day or time of its own: "call mom", "fix the leaking tap", "sort the photos". It is not scheduled, so it never appears in the calendar, the agenda or the schedule. It has a priority and a place in a list.

A todo behaves like a task in one way: it always has a done checkbox. It differs in two: it cannot be abandoned (a todo nobody wants is deleted), and it has a position.

The user moves a todo with four buttons (up, down, to the top, to the bottom) or by dragging it. Either way the move is announced and the moved row is highlighted for a moment.

Priority is not only for todos. Every item gets one, and the lists show it.

At the end, "Todos" is in the sidebar after "Schedule". A signed-in user keeps a list of todos, ticks them in place, gives them a priority and puts them in the order they want.

## What you will have at the end

- Two new columns on every item: `priority` (four levels) and `position`, and the [positioning](https://github.com/brendon/positioning) gem to keep the positions in order.
- `Planner::Todo`, a third kind of item, with `Planner::AlwaysDone`, the concern that Task and Todo share.
- `Core::UI::PriorityComponent`, a small pill of four bars that says how much an item matters, and a priority field on the forms of events, tasks and todos.
- A reworked entry: a strip of statuses (the state, the priority) above the title, a tooltip, a link that covers the whole card, and a time grid with slightly taller rows.
- The todo pages: the same show, new, edit and delete pages and the same dialog as events and tasks, without the day and times.
- `Core::UI::ReorderableListComponent`, a list whose rows carry move buttons, knowing nothing about todos.
- A `highlight` Stimulus controller, a `focus-fallback` controller that keeps the keyboard where it was after a list changes, and a `sortable` controller for dragging, built on [SortableJS](https://github.com/SortableJS/Sortable).
- `Planner::PositionsController`, the one route that moves a todo.
- Demo todos.
- Tests for all of it, including accessibility checks in both themes, a check at 320 pixels and a real mouse drag in the browser.

## The files for this chapter

Every file this chapter adds or changes is in [`files/08-todos/`](../files/08-todos/), at the same path it has in the application: 68 files. The text shows the parts that teach something and links the locale files and most tests. When in doubt, compare your file with the copy there.

The migration file names in the directory carry the timestamps of the original application. Yours will have the timestamps of the day you generate them.

Several files grow over two or more steps: the locale files, the routes, the item model, the item views, the shared controller test. The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter.

A few test files are copied twice: in the step where most of their examples pass, and again in the step that makes the rest pass. The text says which examples to leave out the first time.

The Italian texts: the first time a step adds texts, copy their Italian twins from [`it.yml`](../files/08-todos/config/locales/planner/it.yml) into your own file, and run `bundle exec i18n-tasks normalize`.

The twins have the same names as the English keys.

## Decisions of this chapter

- A todo is a row of the same table as events and tasks, with the type `Planner::Todo`. A todo may hold a day and times it does not use: a later chapter turns an item into another kind by changing its type only, and turning it back must lose nothing. The todo's pages never show the day and times and its form never sets them, but no rule forbids them in the row.
- `position` exists on every item, not only on todos. The positioning gem must be declared once, on the base class of the table, and events and tasks get numbers that nothing shows. `position` is required and unique for each user and type, and it is the only column that orders anything.
- Priority never moves an item. The one exception is a new todo: an urgent or high one goes to the top of the list, a low or normal one to the bottom.
- The priority scale has four levels. Normal is the baseline, so lists show no marker for it, and exceptions stand out instead. Low is green, high is amber, urgent is red, and each level is also a number of filled bars, so color is never the only cue.
- A todo cannot be abandoned or cancelled, by the page or by a hand-made request.
- A done todo stays where it is, subdued. How done todos are cleared is a later chapter's job.
- The todo list has no pagination. Order and pages do not go together, and a list that shows every todo encourages doing them.
- An entry lists its statuses in a strip of icons, most important first, so a new marker (a repeat, a link selection) is one more item and not a new row. A compact entry shows icons only, and its tooltip and accessible names carry the words. The check keeps its 24 pixels and the whole entry is a link.
- The move buttons are the accessible way to reorder. Dragging is a shortcut for people with a pointer: its handle is hidden from assistive technology and is not reachable by keyboard. The rule behind this is WCAG 2.2 criterion 2.5.7, Dragging Movements: whatever can be done by dragging can be done by a single pointer or the keyboard.
- A button that cannot move the row (the first row's "up") stays in place as an inert button marked `aria-disabled`, so that the focus has somewhere to stay after a move.

---

## 1. Priority and position on every item

Two columns on the items table:

- `priority`: a number from 0 to 3 for low, normal, high and urgent. Required, normal by default.
- `position`: the place of the item in the list of its user and its type. Required, and unique for each user and type.

The positions come from a gem. [positioning](https://github.com/brendon/positioning) keeps the numbers of a list consecutive: a new record goes to the end unless it says otherwise, a record can be moved to the first or last place or next to another record, and deleting one closes the gap.

Add it:

```bash
bundle add positioning --version "~> 0.5.0"
```

Write above the new line in the `Gemfile` why its version is held:

```ruby
# Gemfile
# Keep within the minor version and update deliberately: the position column and
# its unique index rely on how this version moves a record.
gem "positioning", "~> 0.5.0"
```

Step 3 shows how the gem moves a record, and why the table depends on it.

Why `position` on events and tasks too? The gem refuses to be declared on an STI subclass: it must be declared on the class the table belongs to, `Planner::Item`. So every item gets a position, and a later chapter that turns an event into a todo only changes its type.

Start with the tests. In `test/db/planner_items_constraints_test.rb`, the helper that inserts a row with raw SQL needs the two new columns. A position must be free for its user and type, so the helper counts up from a high number:

```ruby
# test/db/planner_items_constraints_test.rb (the helper)
# Raw SQL on purpose: the model validations must not be what rejects the row. An item needs its entity first,
# and a position that is free for its user and type: a high one by default.
def insert_item(type: "Planner::Event", title: "Dentist", day: "'2026-10-07'", starts_at: "NULL", ends_at: "NULL",
  time_zone: "NULL", state: "active", tracks_done: false, done_at: "NULL", user_id: user.id, id: nil, record_type: "Planner::Item",
  priority: 1, position: @next_position = (@next_position || 1000) + 1)
  id ||= insert_entity(user_id:)
  connection.execute(<<~SQL)
    INSERT INTO planner_items (id, user_id, record_type, type, title, day, starts_at, ends_at, time_zone, state, tracks_done, done_at, priority, position, created_at, updated_at)
    VALUES (#{id}, #{user_id}, '#{record_type}', '#{type}', '#{title}', #{day}, #{starts_at}, #{ends_at}, #{time_zone}, '#{state}', #{tracks_done}, #{done_at}, #{priority}, #{position}, '2026-01-01', '2026-01-01')
  SQL
end
```

Add two examples at the end of the file:

```ruby
# test/db/planner_items_constraints_test.rb (at the end)
it "keeps the priority between 0 and 3" do
  [0, 3].each { |level| assert_nothing_raised { insert_item(priority: level) } }
  rejects "chk_planner_items_priority", priority: 4
  rejects "chk_planner_items_priority", priority: -1
end

it "gives each user and type a position only once" do
  insert_item(position: 5)
  rejects "planner_items.position", position: 5
  assert_nothing_raised { insert_item(type: "Planner::Task", tracks_done: true, position: 5) }
  assert_nothing_raised { insert_item(user_id: users(:other_admin).id, position: 5) }
end
```

The second example looks for `planner_items.position` in the message and not for the name of the index: SQLite's message for a unique index names the columns.

Copy [`test/models/planner/item_test.rb`](../files/08-todos/test/models/planner/item_test.rb).

It gains two groups of examples:

- priority is normal by default, takes low, high and urgent, and an unknown value makes the item invalid with an error on `:priority` instead of raising an exception,
- positions count from 1 for each user and each type, and new items go to the end.

Then the fixtures. Fixture rows go straight into the table, without a model and without callbacks, so nothing assigns them a position. `position` is required, so every item in the fixture file must give its own, unique for its user and type.

Copy [`test/fixtures/planner/items.yml`](../files/08-todos/test/fixtures/planner/items.yml). It is the file of chapter 7 with a `position` on each row, counting from 1 for each user and type in the order of the file. At the end of the file are five todo fixtures that step 3 needs. Delete them for now: the rows from `water_plants_todo` to the end.

Run `bin/rails test`. The new examples fail, and so do all the tests that load fixtures: the table has no `position` column yet.

Generate the migration and replace its contents:

```bash
bin/rails generate migration AddPriorityAndPositionToPlannerItems
```

```ruby
# db/migrate/20261009171000_add_priority_and_position_to_planner_items.rb
class AddPriorityAndPositionToPlannerItems < ActiveRecord::Migration[8.1]
  def up
    add_column :planner_items, :priority, :integer, default: 1, null: false
    add_check_constraint :planner_items, "priority BETWEEN 0 AND 3", name: "chk_planner_items_priority"

    # Nullable first, so rows that exist get a place before the column refuses NULL
    add_column :planner_items, :position, :integer
    execute <<~SQL
      UPDATE planner_items SET position = (
        SELECT numbered.n FROM (
          SELECT id, ROW_NUMBER() OVER (PARTITION BY user_id, type ORDER BY id) AS n FROM planner_items
        ) numbered WHERE numbered.id = planner_items.id)
    SQL
    add_index :planner_items, %i[user_id type position], unique: true, name: "index_planner_items_position"
    change_column_null :planner_items, :position, false
  end

  def down
    remove_index :planner_items, name: "index_planner_items_position"
    remove_column :planner_items, :position
    remove_check_constraint :planner_items, name: "chk_planner_items_priority"
    remove_column :planner_items, :priority
  end
end
```

A column that is required cannot be added to a table that has rows in it. So the migration adds `position` as nullable, gives every existing row a number (the `ROW_NUMBER()` window function numbers the rows of each user and type, from 1, in the order of their ids), adds the unique index, and only then makes the column required. The migration has its own `up` and `down` because it uses `execute`.

Run `bin/rails db:migrate`.

Then check that the migration can be undone: run `bin/rails db:rollback`, look that `db/schema.rb` is the same as before the migration, and run `bin/rails db:migrate` again.

Now the model:

```ruby
# app/models/planner/item.rb (after the state enum)
# Importance of an Item, controls how it looks.
enum :priority, {low: 0, normal: 1, high: 2, urgent: 3}, default: :normal, validate: true
# The position of the item relative to the others of the same type.
# Controls the order the items appear in.
positioned on: [:user_id, :type]
```

`validate: true` is the option that makes an unknown value an ordinary validation error, as it does for `state`. `positioned on: [:user_id, :type]` says that a list is made of the items of one user and one type, so a user's events, tasks and todos are three separate lists.

Run `bin/rails test`. Everything passes.

Optionally, run `bin/ci`. It passes.

Commit: `Add priority and position to items`.

## 2. What todos will reuse

A todo needs two things that a task already has, in places where a todo cannot take them:

- A task always tracks done: the model forces `tracks_done` to 1. Those two lines are in `Planner::Task`. A todo needs them, so they move into a concern.
- `Planner::Item` validates that `day` is present, because every item had a day. A todo has none. The validation moves into `Planner::Timed`, the concern of events and tasks.

And a test module needs splitting. `SharedItemPages` holds the examples every item must pass, and some of them type a day and times. Those examples move into a second module, so that todos can include the first one without the second.

This step changes no behavior. The tests of chapters 5 to 7 are the net: they pass before and after.

Create the concern:

```ruby
# app/models/concerns/planner/always_done.rb
# Items that are always either done or not done: the flag is not the user's to switch off
module Planner::AlwaysDone
  extend ActiveSupport::Concern

  included do
    attribute :tracks_done, default: 1
    before_validation { self.tracks_done = 1 }
  end
end
```

Include it in the task, and delete the two lines it replaces:

```ruby
# app/models/planner/task.rb
class Planner::Task < Planner::Item
  include Planner::Timed
  include Planner::AlwaysDone

  def self.listing_page = :schedule
end
```

Move the day validation. In `app/models/planner/item.rb` delete this line:

```ruby
validates :day, presence: true
```

In `app/models/concerns/planner/timed.rb`, add it to the `included` block:

```ruby
# app/models/concerns/planner/timed.rb (the included block)
included do
  # The form speaks local "HH:MM" strings; before_validation turns them into UTC instants
  attr_writer :start_time, :end_time

  before_validation :assemble_times, if: :times_given?
  before_validation :fill_end

  validates :day, presence: true
  validate :times_are_consistent
end
```

Now the tests. Copy these files from [`files/08-todos/test/controllers/planner/`](../files/08-todos/test/controllers/planner/):

- `shared_item_pages.rb`: what every item must do. Delete from your copy the whole `describe "priority" do ... end` block, which belongs to step 4.
- `shared_timed_item_pages.rb`: what only items with a day and times do, moved out of the first file: the time fields of the new form, all-day and timed creation, the stored values on the edit form, making an item all-day, the "when" row on the show page.

Include the second module in the tests of events and tasks, after the first one. Both modules define `item_params`, and the one included last wins:

```ruby
# test/controllers/planner/events_controller_test.rb (the start)
require "test_helper"
require_relative "shared_item_pages"
require_relative "shared_timed_item_pages"

class Planner::EventsControllerTest < ActionDispatch::IntegrationTest
  include SharedItemPages
  include SharedTimedItemPages
```

Make the same two changes in `tasks_controller_test.rb`.

The comment at the top of `shared_item_pages.rb` lists what an including test must define. With the split, `sample` is "an item of admin": for events and tasks it is still a timed one, and `all_day_sample` is needed only by the timed module.

Run `bin/rails test`. Everything passes, with the same examples as before.

Optionally, run `bin/ci`. It passes.

Commit: `Share what todos will reuse`.

## 3. The todo model and its moves

A todo is an item that:

- has no day of its own, and no time fields in its form,
- is always done or not done,
- cannot change state: no abandon, no cancel,
- goes to the top of the user's list when it is urgent or high, and to the bottom otherwise, and
- moves: up, down, to the top, to the bottom, or right before or after another todo.

### The tests first

Copy [`test/models/planner/todo_test.rb`](../files/08-todos/test/models/planner/todo_test.rb). It covers:

- a todo saves with a title only, has no day, and keeps a day and times if the row holds them, as a converted event would,
- `tracks_done` is 1 even when 0 is assigned,
- `change_state("abandoned")` and `"cancelled"` answer false and the state stays `active`,
- low and normal todos are created at the bottom, high and urgent ones on top, and a later priority change never moves a todo,
- each user counts from 1, and todos do not share numbers with tasks,
- `move` goes up, down, to the top and the bottom, and answers false when the todo is already there,
- `move(before: other)` and `move(after: other)` place a todo right there, and refuse a target that is the todo itself, another user's todo, an event, `nil` or junk,
- `move` uses the order as it is now, not the one a stale record remembers,
- deleting a todo leaves no gap, and deleting an event does not disturb the todos.

One of them:

```ruby
# test/models/planner/todo_test.rb (one example)
it "uses the order as it is now, not the one the record remembers" do
  stale = Planner::Todo.find(d.id)
  a.move(:bottom)
  b.reload.move(:bottom)
  _(titles).must_equal %w[c d a b]
  _(stale.move(:top)).must_equal true
  _(titles.first).must_equal "d"
  _(positions).must_equal [1, 2, 3, 4]
end
```

Two tabs open on the same list is a normal thing to happen. A move must never trust the position the page or the record remembers.

Now the database test. Replace the example "allows events and tasks, and nothing else yet" in `test/db/planner_items_constraints_test.rb` with these three:

```ruby
# test/db/planner_items_constraints_test.rb (replaces "allows events and tasks, and nothing else yet")
it "allows events, tasks and todos, and nothing else" do
  assert_nothing_raised { insert_item(type: "Planner::Task", tracks_done: true) }
  assert_nothing_raised { insert_item(type: "Planner::Todo", tracks_done: true, day: "NULL") }
  rejects "chk_planner_items_type", type: "Planner::Banana", tracks_done: true
end

it "lets a todo hold a day and times it does not use" do
  assert_nothing_raised do
    insert_item(type: "Planner::Todo", tracks_done: true, starts_at: "'2026-10-07 07:30:00'", ends_at: "'2026-10-07 08:00:00'", time_zone: "'Europe/Rome'")
  end
end

it "requires a todo to track done" do
  rejects "chk_planner_items_done_always", type: "Planner::Todo", tracks_done: false, day: "NULL"
end
```

The second example is the decision of this chapter, written as a test: the table does not forbid a todo to hold a day and times. The existing checks (the times come in pairs, the end follows the start) still apply to them.

The fixtures. Copy [`test/fixtures/planner/items.yml`](../files/08-todos/test/fixtures/planner/items.yml) again, this time keeping the five todos at the end, and [`test/fixtures/core/entities.yml`](../files/08-todos/test/fixtures/core/entities.yml). The todos of `admin` are:

- `water_plants_todo`, position 1,
- `call_mom_todo`, position 2, priority high,
- `read_book_todo`, position 3, done,
- `renew_license_todo`, position 4, priority low,

and `other_users_todo` belongs to another user. As in chapter 5, each item has an entity with the same label.

Run `bin/rails test`. The todo tests fail with `uninitialized constant Planner::Todo`, and the fixtures fail on `chk_planner_items_type`.

### The migration

The type column accepts two types. Generate a migration that accepts three:

```bash
bin/rails generate migration AllowTodosInPlannerItems
```

```ruby
# db/migrate/20261009172000_allow_todos_in_planner_items.rb
class AllowTodosInPlannerItems < ActiveRecord::Migration[8.1]
  def change
    remove_check_constraint :planner_items, "type IN ('Planner::Event', 'Planner::Task')", name: "chk_planner_items_type"
    add_check_constraint :planner_items, "type IN ('Planner::Event', 'Planner::Task', 'Planner::Todo')", name: "chk_planner_items_type"
  end
end
```

This is the move of chapter 7, step 1. Run `bin/rails db:migrate`. Rolling this migration back works only while no todo exists: SQLite rebuilds the table and refuses the old check when a todo row is there. Check it now, while there is none: `bin/rails db:rollback`, compare `db/schema.rb`, `bin/rails db:migrate`.

### The model

```ruby
# app/models/planner/todo.rb
# A thing to do with no moment of its own, kept in the order the user chooses. A todo may still carry a day and
# times (an event or task turned into one keeps them, so turning it back loses nothing); its pages never show them.
class Planner::Todo < Planner::Item
  include Planner::AlwaysDone

  def self.listing_page = :todos

  # Important ones go to the top of the list, the rest to the bottom; later priority changes never move it
  before_validation :place_by_priority, on: :create

  scope :in_order, -> { order(:position) }

  def timed? = false

  # Moves the todo within its user's list. `where` is :up, :down, :top, :bottom,
  # {before: todo} or {after: todo}. Returns false when nothing moves.
  #
  # The neighbors are read from the database, not from this record, so a page
  # that has gone stale cannot scramble the order.
  def move(where)
    list = self.class.where(user_id:).in_order.to_a
    index = list.index { |todo| todo.id == id }
    target = index && destination(where, list, index)
    target ? update!(position: target) : false
  end

  private

  def destination(where, list, index)
    case where
    in :up then index.positive? && {before: list[index - 1]}
    in :down then list[index + 1] && {after: list[index + 1]}
    in :top then index.positive? && :first
    in :bottom then index < list.size - 1 && :last
    in Hash if where.size == 1 && where.keys.first.in?(%i[before after])
      other = where.values.first
      other.is_a?(Planner::Todo) && other.id != id && list.any? { |todo| todo.id == other.id } && where
    else false
    end
  end

  def place_by_priority = (self.position ||= (high? || urgent?) ? :first : :last)

  # No abandoning: a todo that is no longer wanted is deleted
  def can_change_state_to?(_) = false
end
```

Three parts of it need explaining.

_Placing a new todo_. The `positioning` gem understands `:first` and `:last` as a position, and puts a record with no position at the end. `place_by_priority` runs before validation, only on create, and only when no position was given.

_Moving_. The gem understands four things as a new position: `:first`, `:last`, `{before: record}` and `{after: record}`. `move` translates the user's intention into one of them. "Up" is "before the previous todo", and "down" is "after the next one". It finds those neighbors by reading the user's list now, never from `self.position`.

`move` does not touch the other todos: it makes one `update!(position: ...)`, and the gem does the rest. Before the update it locks the user's list and turns the target into a number (for `{after: other}`, the position of `other` plus one). Then, in the same transaction, it parks the moved todo at position 0, shifts every todo between the old and the new place by one, and writes the final position. The park at 0 keeps the unique index from `(user_id, type, position)` from being violated half way, which is also why the column has no check that positions are greater than 0.

Moving a todo one place up looks like a swap of two neighbors. It is not: moving a todo to the top shifts every todo above its old place down by one, and no other list is touched.

The answer is `false` when nothing moves: the todo is already there, or the target is not one of this user's todos, or it is the todo itself. The `case ... in` is Ruby's pattern matching. The last branch accepts a hash with exactly one key, `before` or `after`, and only if the value is a todo of the same list.

_State_. `can_change_state_to?` is the private method of `Planner::Item` that decides which state changes are allowed. A todo allows none, so `change_state("abandoned")` answers false, and so does a hand-made request.

`timed?` is new on the item: it says whether the item has a day and times of its own to show. Add it to `Planner::Item`, and let `Todo` override it, as above:

```ruby
# app/models/planner/item.rb (after done?)
# Whether the item has a day and times of its own to show
def timed? = true
```

Run `bin/rails test`. Everything passes.

Optionally, run `bin/ci`. It passes.

Commit: `Add the todo model with ordering`.

## 4. Priority on events and tasks

Priority is shown in three places: a small pill in the entry of every list and grid, a pill and a word on the item's page, and a select on the form.

Showing it exposes a problem that was waiting. An entry is small: in a week view it is a card 30 minutes tall and a few dozen pixels wide. The entry already carries a check, a title, a time and the state, and chapters 11 and 12 add more (links, a repeat marker, a "selected for link" marker). So this step also redesigns the entry, once, so that a new marker is one more item in a list and not a new row.

### The pill

`Core::UI::PriorityComponent` draws a small pill with four bars growing to the right, one more filled at each level. The number of filled bars is the cue that does not depend on color. Color is the second cue: green, amber and red from the theme.

The pill has no visible text; its full name ("High priority") is its accessible name and its tooltip, so no translation has to fit inside it.

Start with the tests.

Copy [`test/components/core/ui/priority_component_test.rb`](../files/08-todos/test/components/core/ui/priority_component_test.rb).

It says that:

- low, high and urgent are pills with `role="img"`, named by their label, also as `title`,
- the pill has no visible text, and four bars,
- the bars filled are 1, 2, 3 and 4 for low, normal, high and urgent,
- each of the three has its own color,
- normal shows nothing unless `always: true`: in a list it would only be noise,
- `compact: true` is the small size (16 px high), the one an entry uses,
- an unknown level raises a `KeyError`.

Run it: `uninitialized constant Core::UI::PriorityComponent`.

```ruby
# app/components/core/ui/priority_component.rb
# How much an item matters to the person who made it: a small pill with four bars, one more filled at each level.
# The count of filled bars is the shape cue, the color a second one; the words are for readers (the full name is
# the accessible name and the tooltip), so no translation has to fit inside the pill. Normal is the rule, so it is
# silent unless asked for (`always:`).
class Core::UI::PriorityComponent < ApplicationComponent
  # Low is green, high is amber, urgent is red; normal is neutral. Solid pills carry their own content color.
  LEVELS = {
    low: {bars: 1, css: "badge-success"},
    normal: {bars: 2, css: "border-base-300 bg-base-100 text-base-content"},
    high: {bars: 3, css: "badge-warning"},
    urgent: {bars: 4, css: "badge-error"}
  }.freeze
  BAR_HEIGHTS = [4, 7, 10, 13].freeze

  # label: the full name ("High priority"), already in the user's language
  def initialize(level:, label:, compact: false, always: false)
    @level = level.to_sym
    @config = LEVELS.fetch(@level)
    @label = label
    @compact = compact
    @always = always
  end

  def render? = @always || @level != :normal

  def call
    tag.span(bars, role: "img", "aria-label": @label, title: @label,
      class: ["badge", (@compact ? "badge-xs px-1" : "badge-md px-2"), @config[:css]])
  end

  private

  # Four bars growing to the right; the ones above the current priority level
  # are faint (30% opacity).
  def bars
    tag.svg(safe_join(BAR_HEIGHTS.each_with_index.map { |height, index| bar(height, index) }),
      xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 16 16", fill: "currentColor", "aria-hidden": "true", class: [(@compact ? "size-3" : "size-4"), "shrink-0"])
  end

  def bar(height, index)
    tag.rect(x: (index * 4) + 0.5, y: 15 - height, width: 3, height:, rx: 0.5, opacity: (0.3 if index >= @config[:bars]))
  end
end
```

`render?` is a ViewComponent hook: when it answers false, the component renders nothing. That is how normal stays silent. `LEVELS.fetch` raises a `KeyError` for an unknown level, which the last test expects.

The solid pills (`badge-success`, `badge-warning`, `badge-error`) take their text and fill color from the theme, so they work in both themes without a color of our own. Bars above the current priority level are drawn at 30% opacity.

Copy the preview, [`priority_component_preview.rb`](../files/08-todos/test/components/previews/core/ui/priority_component_preview.rb).

Besides one example per level, it has `scale` and `compact_scale`, which show all four levels in the light and the dark theme at once at a size that can be judged.

### The entry

The entry takes its statuses as a list, and draws them in a strip.

A status is a small fact about the item that is worth knowing at a glance: it was abandoned or cancelled, it has a priority. Each is a hash with a `label` and either an `icon` or a `priority` (the level of the pill). The order of the list is the order of importance: the state, then the priority. The next chapters add a "repeats" status and a "selected for link" status to the same list.

The entry draws, from top to bottom:

1. a line with the done check and the strip of statuses, when there is a check or at least one status,
2. the title, as a link,
3. the time range.

Every entry has this shape, in a list or a grid, wide or narrow. The title never moves up beside the check: that keeps entries recognizable, and it is the only layout that cannot break when a card is narrow.

In a full entry (the agenda, the todo list, a long card in the day view) each status is its icon followed by its word. In a compact entry (a short card, or any card of the week view) a status is its icon only. The word is its accessible name and its tooltip. The priority is always the small pill, so that it matches the 16 px icons around it.

A few rules keep it that way when there is little room:

- The check and the strip are one line that never breaks. If they do not fit, what is left over is clipped, and the check is never separated from the icons.
- The time is the last line, so it is the first thing a short card clips.
- In a compact entry the title is limited to two lines, with an ellipsis. The card is clipped anyway, and the ellipsis tells the reader that something is missing instead of cutting the text silently.

Two more things. First, the whole entry has a `title` attribute, a tooltip with the full title, the time range and the label of each status, one to a line. For a mouse user it answers "what is this event?" wherever the card has no room to say it. It is an extra: the dialog and the accessible names still carry the same information, for keyboard and touch users.

Second, the title link covers the whole entry. A pseudo-element of the link (`after:absolute after:inset-0`) stretches over the entry's root, which is `relative`, so a click anywhere on the card opens the event, also where the title is clipped. The done check sits in a `relative z-10` wrapper above that link, so it can still be ticked.

The check stays at 24 pixels. WCAG 2.2 (2.5.8, Target Size, Minimum) asks for 24 CSS pixels unless another control or the spacing around the target makes up for it. The card-wide link takes the spacing exception away, so the size is the only safe way to comply.

Start with the tests.

Copy [`test/components/core/ui/entry_component_test.rb`](../files/08-todos/test/components/core/ui/entry_component_test.rb).

It replaces the one of chapter 7: the `state_label:` examples become `statuses:` and `muted:` ones.

It says that:

- there is no strip without statuses, and the statuses come in the order given, above the title,
- a status is an icon with its word in a full entry, and an icon with the word as its name in a compact one,
- the priority is a small pill, compact or not,
- a compact entry, and a full one, keep the check and the statuses together in one `flex-nowrap` line, then the title, then the time,
- a compact title is limited to two lines, a full one is not,
- the tooltip has the title, the time range ("All day" without times, "Done" when done) and the statuses, one per line,
- the title link covers the entry, and the check stays above it,
- the lines of a card are stacked from the top, with no wrapping flex,
- the entry takes no time line with `show_time: false`, and a muted entry dims its title.

Two of the tests compare where the title and the time are in the markup. They look at the markup without the tooltip (a small `markup` helper in the test), because the tooltip repeats the title before anything else.

Copy the preview, [`entry_component_preview.rb`](../files/08-todos/test/components/previews/core/ui/entry_component_preview.rb). Among its new examples are `urgent`, `low_priority_compact`, `without_time`, and the worst cases `all_statuses` and `all_statuses_compact`.

The state needs two icons. Add them to `PATHS` in `app/components/core/ui/icon_component.rb`, above its last entry. Every line of `PATHS` but the last ends with a comma, and so do the icon lines of this chapter, so they always go above the last entry:

```ruby
# app/components/core/ui/icon_component.rb (in PATHS)
minus_circle: "M15 12H9m12 0a9 9 0 1 1-18 0 9 9 0 0 1 18 0Z",
x_circle: "m9.75 9.75 4.5 4.5m0-4.5-4.5 4.5M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0Z",
```

Replace the component. It is a new version of the file of chapter 6, that chapter 7 extended:

```ruby
# app/components/core/ui/entry_component.rb
# One entry of a list or a grid (an event, a task or a todo).
#
# Always the same shape, from top to bottom: a line with the done check and the
# statuses (only when there is a check or a status), the title as a link, and
# the time range.
#
# The "done" look is a struck-through title plus a hidden "Done", never color
# alone.
#
# The whole entry has a tooltip with the full title, the time range and the
# statuses, for a mouse user who has no room to see them.
#
# statuses: what is worth knowing at a glance, most important first. Each one is
# {icon:, label:} or {priority:, label:}, where priority is the level of the
# priority pill. A compact entry shows icons only; the others add the word.
class Core::UI::EntryComponent < ApplicationComponent
  renders_one :check

  def initialize(title:, href:, starts_at: nil, ends_at: nil, time_zone: nil, done: false, muted: false, compact: false, link_data: {}, statuses: [], show_time: true)
    @title = title
    @href = href
    @starts_at = starts_at
    @ends_at = ends_at
    @time_zone = time_zone
    @done = done
    @muted = muted
    @compact = compact
    @link_data = link_data
    @statuses = statuses
    @show_time = show_time
  end

  def call
    tag.div(class: "relative h-full min-w-0", title: tooltip) do
      safe_join([lead, tag.div(title_link), time].compact)
    end
  end

  private

  # The check and the statuses are one line that never breaks, whatever the width:
  # what does not fit is clipped.
  def lead
    return unless check? || @statuses.any?

    tag.div(safe_join([check_above, status_strip].compact), class: "flex flex-nowrap items-center gap-1 overflow-hidden")
  end

  # The done check stays above the link that covers the whole entry, so it can
  # still be ticked.
  def check_above = (tag.div(check, class: "relative z-10") if check?)

  def status_strip
    return if @statuses.empty?

    tag.div(safe_join(@statuses.map { |status| status_chip(status) }), class: "flex shrink-0 flex-nowrap items-center gap-1 overflow-hidden")
  end

  def status_chip(status)
    # The small pill, in any entry: it must match the 16 px icons of the other
    # chips.
    return render(Core::UI::PriorityComponent.new(level: status[:priority], label: status[:label], compact: true)) if status[:priority]

    icon = render(Core::UI::IconComponent.new(name: status[:icon], class: "size-4 shrink-0"))
    if @compact
      tag.span(icon, role: "img", "aria-label": status[:label], title: status[:label], class: "shrink-0")
    else
      tag.span(safe_join([icon, status[:label]], " "), class: "inline-flex shrink-0 items-center gap-1 text-xs text-base-content/80")
    end
  end

  def time
    return unless @show_time

    tag.span(time_range, class: ["block text-base-content/80", (@compact ? "text-xs" : "text-sm")])
  end

  def time_range
    return t("core.ui.entry.all_day") unless @starts_at

    safe_join([helpers.format_time(@starts_at, zone: @time_zone), "–", helpers.format_time(@ends_at, zone: @time_zone)])
  end

  # Lines: the full title, the time range, the statuses.
  def tooltip
    lines = [@title, (helpers.strip_tags(time_range) if @show_time), *@statuses.map { |status| status[:label] }]
    lines << t("core.ui.entry.done") if @done
    lines.compact.join("\n")
  end

  # The title is limited to two lines in a compact entry, with an ellipsis: the
  # card is clipped anyway, and the full title is in the tooltip.
  #
  # The link also covers the whole entry (the ::after), so the entry opens when
  # clicked anywhere, even where its title is clipped.
  def title_link
    text = @done ? safe_join([tag.s(@title), tag.span(" #{t("core.ui.entry.done")}", class: "sr-only")]) : @title
    text = tag.span(text, class: "line-clamp-2") if @compact
    link_to(text, @href, class: ["link inline-flex items-center min-h-6 wrap-anywhere after:absolute after:inset-0", ("opacity-70" if @done || @muted)], data: @link_data)
  end
end
```

Read it from `call`. Every entry has the same shape: the `lead` (the check and the strip, `flex-nowrap` and `overflow-hidden`), the title, and the time. The root is `relative h-full`: `relative` is what the link's `::after` stretches over, and `h-full` makes it as tall as the card it is in. There is no wrapping flex here: the three parts are blocks, so the lines stack from the top of a tall card and stay together.

The time grid has a row of 1.25 rem for each 15 minutes, and a short card (30 minutes, two rows) turned out too tight for a check line and a title. Make the rows a little higher, 1.5 rem. In `app/components/core/ui/time_grid_component.html.erb` the height is in two places, the first line (`repeat(96,1.25rem)`) and the line of the hour rules (`4.9rem` and `5rem`):

```erb
<%# app/components/core/ui/time_grid_component.html.erb (the values that change) %>
grid-rows-[auto_auto_repeat(96,1.5rem)]
bg-[repeating-linear-gradient(to_bottom,transparent_0,transparent_5.9rem,var(--color-base-300)_5.9rem,var(--color-base-300)_6rem)]
```

The rule line is drawn at the bottom of each hour: four rows of 1.5 rem are 6 rem, and the line is the last tenth of a rem of it. The line for the current time works in percent, and the hour labels follow the rows through a subgrid, so nothing else depends on the height.

Several older tests assumed the old layout: that the time comes before the title, that the state is a word in the card text. Copy them again from `files/08-todos`:

- [`test/components/core/ui/time_grid_component_test.rb`](../files/08-todos/test/components/core/ui/time_grid_component_test.rb): the title comes before the time in every card,
- [`test/components/core/ui/agenda_list_component_test.rb`](../files/08-todos/test/components/core/ui/agenda_list_component_test.rb): the entries are read from their links,
- [`test/controllers/planner/schedules_controller_test.rb`](../files/08-todos/test/controllers/planner/schedules_controller_test.rb): the abandoned task is an icon and its word in its entry. Delete its example "is the third entry of the Planner group, before Todos" for now: the Todos entry comes in step 5, which copies the file again,
- [`test/system/planner/calendar_test.rb`](../files/08-todos/test/system/planner/calendar_test.rb) and [`test/system/planner/schedule_test.rb`](../files/08-todos/test/system/planner/schedule_test.rb): the agenda order is read from the links, the all-day text follows the title, and the abandoned state is found by the accessible name of its icon.

The preview of the time grid, [`time_grid_component_preview.rb`](../files/08-todos/test/components/previews/core/ui/time_grid_component_preview.rb), gets `statuses:` and `muted:` in its short abandoned card.

### The item and its helpers

The `entry_attributes` helper builds the hash the components draw. It no longer gives a `state_label`: it gives the statuses, and whether the entry is muted (dimmed: abandoned or cancelled):

```ruby
# app/helpers/planner/entries_helper.rb (in entry_attributes, replaces state_label)
muted: !item.active?,
statuses: entry_statuses(item)
```

```ruby
# app/helpers/planner/entries_helper.rb (after entry_attributes)
STATE_ICONS = {"abandoned" => :minus_circle, "cancelled" => :x_circle}.freeze

# What is worth knowing about an item at a glance, most important first
def entry_statuses(item)
  [
    (item.active? ? nil : {icon: STATE_ICONS.fetch(item.state), label: kind_t(item, "state_#{item.state}")}),
    (item.normal? ? nil : {priority: item.priority.to_sym, label: priority_name(item.priority)})
  ].compact
end
```

The normal priority gives no status: normal is the baseline, and a list should show only what stands out.

The words come from the items helper, which is also where the select takes its choices:

```ruby
# app/helpers/planner/items_helper.rb (after kind_t)
# The short word (the select, beside the pill on the item's page) and the full name (the pill's accessible name)
def priority_label(priority) = t("planner.items.priorities.#{priority}")

def priority_name(priority) = t("planner.items.priority_names.#{priority}")

def priority_choices = Planner::Item.priorities.keys.map { |priority| [priority_label(priority), priority] }
```

The controller. Until now each subclass listed all its permitted attributes. Priority belongs to every kind, so the base controller lists what every kind may set, and a subclass adds its own:

```ruby
# app/controllers/planner/items_controller.rb (after set_item)
# What every kind may set; a kind adds its own. Never user_id, state, time_zone or done_at: those are not the form's to set
def permitted_attributes = %i[title notes priority]
```

The line `# Never user_id, ...` that sat above `item_params` moves into this comment. In the two subclasses:

```ruby
# app/controllers/planner/events_controller.rb
def permitted_attributes = super + [:day, :start_time, :end_time, :tracks_done]
```

```ruby
# app/controllers/planner/tasks_controller.rb
def permitted_attributes = super + [:day, :start_time, :end_time]
```

The form gets a select, between the end time and the notes:

```erb
<%# app/views/planner/items/_fields.html.erb (after the end time field) %>
<%= render Core::UI::FieldComponent.new(form:, attribute: :priority, label: item.class.human_attribute_name(:priority), as: :select, choices: priority_choices) %>
```

And the item's page has a row for it, after the "When" row:

```erb
<%# app/views/planner/items/_show_content.html.erb (after the When row) %>
<dt class="font-semibold"><%= t("planner.items.show.priority") %></dt>
<dd class="flex items-center gap-2">
  <%= render Core::UI::PriorityComponent.new(level: item.priority.to_sym, label: priority_name(item.priority), always: true) %>
  <span><%= priority_label(item.priority) %></span>
</dd>
```

Here the pill is forced (`always: true`) and the short word stands beside it. On the page there is room, and "Normal" is information, not noise.

### The texts

Merge into `config/locales/planner/en.yml`:

```yaml
activerecord:
  attributes:
    planner/item:
      priority: Priority
planner:
  items:
    priorities:
      high: High
      low: Low
      normal: Normal
      urgent: Urgent
    priority_names:
      high: High priority
      low: Low priority
      normal: Normal priority
      urgent: Urgent priority
    show:
      priority: Priority
```

Add the Italian twins and normalize.

### The tests of the pages

Copy [`test/controllers/planner/shared_item_pages.rb`](../files/08-todos/test/controllers/planner/shared_item_pages.rb) again, this time keeping the `describe "priority"` block. It says that the new form offers the four levels with normal chosen, that the level chosen is saved, that an unknown level answers 422 with an error summary and not a crash, and that the edit form and the item's page show the stored level.

Copy [`test/controllers/planner/agendas_controller_test.rb`](../files/08-todos/test/controllers/planner/agendas_controller_test.rb). It gains one example: an urgent event shows the pill with its full name, and the others show nothing. Its example about the cancelled event now looks for the icon and the word, and for "All day", separately.

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

Start the server and open Lookbook at `/lookbook`. Look at the priority previews, `scale` and `compact_scale` in both themes, and at the new entry examples, including `all_statuses` and `all_statuses_compact`. Is every level distinct, in the light and in the dark theme? The scale is the example to judge them in: a single pill is tiny at the default width.

Then look at the cards where space is scarce: the time grid examples `short_cards` and `short_cards_in_a_week`, the week and the day view of the calendar with a short, overlapping event, and the agenda. The strip, the title and the time should be in that order, the lines together at the top, and the check never separated from the icons. Hover a card: the tooltip appears.

Edit an event: set its priority to urgent. The agenda shows the red pill above its title, and the item's page shows the pill and the word.

Optionally, run `bin/ci`. It passes.

Commit: `Add priority to events and tasks`.

The entry redesign can be a commit of its own, `Rework the entry layout`, if you prefer to keep it apart.

## 5. The todo pages

A todo gets the pages events and tasks have: show, new, edit, delete, in a dialog or on their own. Chapter 7 made them generic, so this step is short: a controller of a few lines, a route, a way to leave out the day and times, and the texts.

### The tests first

Copy [`test/controllers/planner/todos_controller_test.rb`](../files/08-todos/test/controllers/planner/todos_controller_test.rb).

It includes `SharedItemPages`, so a todo must pass every example an event passes, and it has its own. Some examples wait for the list in step 6. Delete them from your copy:

- in `describe "signed in"`, every example except "says so when there are none",
- in `describe "in Italian"`, the last example, "names the priority in full for a reader".

What remains of the file:

- the new form asks for a title, a priority and notes, and no day and no times,
- a request that sends `day` or times anyway creates a todo with none,
- a todo that holds a day from an earlier life has no "When" row,
- the page offers no state change, and a hand-made `PATCH` with `abandoned` is refused with the alert and changes nothing,
- ticking works,
- the way back says "Back to todos",
- a new urgent todo goes to the top and a normal one to the bottom,
- anonymous visitors are sent to sign in, and an empty list says so,
- the sidebar entry is after "Schedule",
- in Italian the list is "Da fare", and a todo is a masculine noun on its own pages.

Fixing the other tests that know the list of pages. Copy these four files; each differs from its chapter 7 version by a line or two:

- [`test/models/planner/back_location_test.rb`](../files/08-todos/test/models/planner/back_location_test.rb): `/planner/todos` is accepted and `/planner/todosx` is not,
- [`test/integration/sidebar_navigation_test.rb`](../files/08-todos/test/integration/sidebar_navigation_test.rb) and [`test/models/core/modules_test.rb`](../files/08-todos/test/models/core/modules_test.rb): "Todos" follows "Schedule",
- [`test/controllers/planner/schedules_controller_test.rb`](../files/08-todos/test/controllers/planner/schedules_controller_test.rb): the same, in the schedule's own navigation example.

Run `bin/rails test`. The new tests fail with `undefined method 'planner_todos_path'` and similar.

### Routes, controller and the way back

```ruby
# config/routes.rb (inside namespace :planner, after tasks)
resources :todos
```

Unlike events and tasks, which have no index (the calendar and the schedule are their lists), todos have the full set, including `index`.

```ruby
# app/controllers/planner/todos_controller.rb
# The todo list: the CRUD pages every item has, plus the list in the order the user keeps
class Planner::TodosController < Planner::ItemsController
  def index
    @todos = Planner::Todo.owned_by(Current.user).in_order
  end

  private

  def item_class = Planner::Todo

  def initial_attributes = {}
end
```

`ItemsController#new` built the item with a day: today. A todo has none, so the base controller asks `initial_attributes` and the todo answers with nothing. In `app/controllers/planner/items_controller.rb`:

```ruby
# app/controllers/planner/items_controller.rb (in new)
@item = item_class.new(initial_attributes)
```

```ruby
# app/controllers/planner/items_controller.rb (after set_item)
# What a new item starts with; an item with no day of its own starts with nothing
def initial_attributes = {day: Date.current}
```

No additional `permitted_attributes` in the todo controller: the base attributes (title, notes, priority) are what all a todo can work with set. A request that sends `day` or `start_time` is ignored by strong parameters, which is what the test asks.

`Planner::BackLocation` is the list of pages a visit may begin on. Add the todos:

```ruby
# app/models/planner/back_location.rb
ALLOWED = %r{\A/planner/(?<page>calendar|agenda|schedule|todos)(?:\?[A-Za-z0-9_=&%.:-]*)?\z}
```

The comment above it names the pages too: add "or the todos".

### Leaving out the day and times

The form of an event is: title, day, start time, end time, priority, notes. A todo's is: title, priority, notes. The day and time fields become a partial of their own, and a todo replaces it with an empty one.

Create `app/views/planner/items/_schedule_fields.html.erb` with the three fields that leave `_fields`:

```erb
<%# app/views/planner/items/_schedule_fields.html.erb %>
<%# The day and times fields. A type without them overrides this partial in planner/<type>/ %>
<%# time-offset: typing a start fills the end 30 minutes later until the end is typed by hand %>
<%= tag.div class: "contents", data: {controller: "time-offset", time_offset_minutes_value: Planner::Timed::DEFAULT_DURATION.in_minutes.to_i} do %>
  <%= render Core::UI::DateFieldComponent.new(form:, attribute: :day, label: item.class.human_attribute_name(:day), required: true) %>
  <%= render Core::UI::FieldComponent.new(form:, attribute: :start_time, label: item.class.human_attribute_name(:start_time), as: :time_field, hint: kind_t(item, "times_hint"), data: {time_offset_target: "source", action: "input->time-offset#fill change->time-offset#fill"}) %>
  <%= render Core::UI::FieldComponent.new(form:, attribute: :end_time, label: item.class.human_attribute_name(:end_time), as: :time_field, data: {time_offset_target: "target", action: "input->time-offset#markEdited"}) %>
<% end %>
```

The `time-offset` controller of chapter 5 moves into this partial, on a wrapper around the fields it fills. A form without time fields, such as a todo's, then has no controller looking for them. The class `contents` keeps the wrapper out of the layout: the fields are placed as if it were not there.

In `app/views/planner/items/_form.html.erb`, delete the comment about `time-offset` and the `data:` of `form_with`:

```erb
<%# app/views/planner/items/_form.html.erb (the first line) %>
<%= form_with model: item, id: "item-form" do |form| %>
```

`_fields` renders it:

```erb
<%# app/views/planner/items/_fields.html.erb %>
<%# Fields every item has. The day and times are in the schedule fields, which a type can override %>
<%= render Core::UI::FieldComponent.new(form:, attribute: :title, label: item.class.human_attribute_name(:title), required: true, autocomplete: "off") %>
<%= render "schedule_fields", form:, item: %>
<%= render Core::UI::FieldComponent.new(form:, attribute: :priority, label: item.class.human_attribute_name(:priority), as: :select, choices: priority_choices) %>
<%= render Core::UI::FieldComponent.new(form:, attribute: :notes, label: item.class.human_attribute_name(:notes), as: :text_area, rows: 4) %>
```

And the todo's own:

```erb
<%# app/views/planner/todos/_schedule_fields.html.erb %>
<%# A todo has no moment of its own: no day, no times %>
```

It works because of the lookup you met in chapter 7: a partial named without a path is looked up in the views of the controller and then of its parents. For the todos controller that is `planner/todos` first, so `planner/todos/_schedule_fields` wins over the one in `planner/items`.

The page of an item has a "When" row; a todo has nothing to say there. Wrap it in the new `timed?`:

```erb
<%# app/views/planner/items/_show_content.html.erb (the When row) %>
<% if item.timed? %>
  <dt class="font-semibold"><%= t("planner.items.show.when") %></dt>
  <dd>
    <%= format_date(item.day) %>
    <% if item.starts_at %>
      <br><%= format_time(item.starts_at, zone: item.time_zone) %>&ndash;<%= format_time(item.ends_at, zone: item.time_zone) %>
    <% else %>
      <br><%= t("core.ui.entry.all_day") %>
    <% end %>
  </dd>
<% end %>
```

This is why `timed?` is a method of the item and not a check of `day.nil?`: a todo that holds a dormant day must still show no "When" row.

### The list, for now

Create the page the sidebar will open, as a plain list of titles. Step 6 replaces it with the real list:

```erb
<%# app/views/planner/todos/index.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
  <%= render(Core::UI::PageToolbarComponent.new) do |toolbar| %>
    <% toolbar.with_leading do %>
      <%= new_item_button(Planner::Todo, t(".new")) %>
    <% end %>
  <% end %>
  <% if @todos.empty? %>
    <p><%= t(".empty") %></p>
  <% else %>
    <ul>
      <% @todos.each do |todo| %>
        <li><%= todo.title %></li>
      <% end %>
    </ul>
  <% end %>
  <%= item_dialog %>
</div>
```

`item_dialog` is the dialog the item pages open in, so "New todo" works already.

### The sidebar

Add the entry to the module manifest, after "Schedule":

```ruby
# app/models/planner/manifest.rb (in navigation)
Core::NavItem.new(label_key: "planner.nav.todos", route: :planner_todos_path, icon: :queue_list, group_key: "planner.nav.groups.planner")
```

The icon is new. Add it to `PATHS` in `app/components/core/ui/icon_component.rb`, above its last entry:

```ruby
# app/components/core/ui/icon_component.rb (in PATHS)
queue_list: "M3.75 12h16.5m-16.5 3.75h16.5M3.75 19.5h16.5M5.625 4.5h12.75a1.875 1.875 0 0 1 0 3.75H5.625a1.875 1.875 0 0 1 0-3.75Z",
```

### The texts

Merge into `config/locales/planner/en.yml`, inside `planner:`:

```yaml
items:
  back:
    todos: Back to todos
kinds:
  todo:
    back_to_item: Back to todo
    created: Todo created.
    delete: Delete todo
    delete_confirm: Delete todo
    delete_title: Delete this todo?
    delete_warning: "“%{title}” will be deleted for good."
    deleted: Todo deleted.
    edit: Edit todo
    edit_title: "Edit todo: %{title}"
    new_title: New todo
    show_title: "Todo: %{title}"
    state_abandoned: Abandoned
    state_cancelled: Cancelled
    submit: Save todo
    updated: Todo updated.
nav:
  todos: Todos
todos:
  index:
    empty: No todos. Add the first one.
    new: New todo
    title: Todos
```

The state words are there although a todo cannot be abandoned: an item turned into a todo by a later chapter may carry a state, and its entry must still be able to say it.

Add the Italian twins and normalize. In Italian a todo is "da fare", a masculine noun with no plural form: "Nuovo da fare", "Da fare creato.".

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

Start the server, open Todos in the sidebar and create a todo from "New todo". The form asks for a title, a priority and notes. There is no day and no time. Save it: the dialog closes, the title is in the list and a notice says it was created. Create one with priority "Urgent": it is the first in the list.

Optionally, run `bin/ci`. It passes.

Commit: `Add the todo pages`.

## 6. The list, with buttons

The real list. A todo row has the same entry as the calendar, without a time line, and next to it four buttons: up, down, to the top, to the bottom.

The list itself is a component of `Core::UI` and knows nothing about todos: it takes rows, a label and the words, and draws a labeled list in which every row can be moved. The todo page gives it the content.

Three parts: the component, the route that moves a todo, and a Stimulus controller that keeps the keyboard where it was after the page changes.

### The component

Copy the tests and the preview first:

- [`test/components/core/ui/reorderable_list_component_test.rb`](../files/08-todos/test/components/core/ui/reorderable_list_component_test.rb),
- [`test/components/previews/core/ui/reorderable_list_component_preview.rb`](../files/08-todos/test/components/previews/core/ui/reorderable_list_component_preview.rb).

The tests say that the list is a labeled `<ol>` with a row for each item; that each row has four buttons named after the row (so "Move up: Water the plants", not just "Move up"), in a group labeled "Move Water the plants"; that a move is a `PATCH` to the row's own address with one value for each button; that the buttons which cannot move the row are kept, as `aria-disabled` buttons that do nothing, and are not `disabled`; that the buttons are small squares with an icon and no visible text; that a row just moved is marked; and that an empty list says so.

The files are the state at the end of the chapter, and the component gains what dragging needs in step 7. Change your copies for now:

- in the test and the preview, delete the `item_id: ...` argument of `with_row`,
- in the test, delete the examples "is a sortable list, with a handle in each row that only a pointer uses" and "holds the form a drop is sent with: a PATCH with an empty after and before the drop fills".

Step 7 puts them back.

```ruby
# app/components/core/ui/reorderable_list_component.rb
# A vertical list that can be reordered by the user.
#
# Each row carries its own move buttons (up, down, to top, to bottom): real
# buttons, the accessible way to reorder.
#
# A button that cannot move the row (the first row's "up") stays in place as an
# inert, aria-disabled button, so focus has somewhere to stay after a move.
#
# Knows nothing of what the rows hold: the page gives the content, the address
# and the words.
class Core::UI::ReorderableListComponent < ApplicationComponent
  renders_many :rows, "Core::UI::ReorderableListComponent::Row"

  def initialize(label:, empty_text:)
    @label = label
    @empty_text = empty_text
  end

  def call
    return tag.p(@empty_text) if rows.empty?

    tag.ol(safe_join(rows), "aria-label": @label, class: "space-y-2")
  end

  # id: the element id.
  # move_url: where a move is PATCHed (param `move`: up, down, top, bottom).
  # first/last: the row's place.
  # labels: {group:, up:, down:, top:, bottom:}, already written in the user's
  # language.
  # highlight: this row was just moved.
  class Row < ApplicationComponent
    MOVES = {up: :chevron_up, down: :chevron_down, top: :chevron_double_up, bottom: :chevron_double_down}.freeze
    # What each move cannot do from the first row and from the last.
    BLOCKED_AT_FIRST = %i[up top].freeze
    BLOCKED_AT_LAST = %i[down bottom].freeze
    HIGHLIGHT = {controller: "highlight", highlight_on_class: "bg-primary/20", highlight_off_class: "bg-base-100"}.freeze

    def initialize(id:, move_url:, first:, last:, labels:, highlight: false)
      @id = id
      @move_url = move_url
      @first = first
      @last = last
      @labels = labels
      @highlight = highlight
    end

    def call
      tag.li(id: @id, class: "flex flex-wrap items-start gap-2 rounded border border-base-300 bg-base-100 p-2", data: (highlight_data if @highlight)) do
        safe_join([tag.div(content, class: "min-w-0 grow basis-40"), move_buttons])
      end
    end

    private

    # A new token each time the row is drawn, so a row that is still highlighted
    # from an earlier move starts over.
    def highlight_data = HIGHLIGHT.merge(highlight_token_value: SecureRandom.hex(4))

    def move_buttons
      tag.div(role: "group", "aria-label": @labels.fetch(:group), class: "shrink-0") do
        form_with(url: @move_url, method: :patch, class: "flex gap-1") do
          safe_join(MOVES.map { |move, icon| button(move, icon) })
        end
      end
    end

    def button(move, icon)
      label = @labels.fetch(move)
      options = {id: "#{@id}_#{move}", variant: :secondary, size: :xs, square: true, "aria-label": label, title: label, data: {move:}}
      options = blocked?(move) ? options.merge(type: :button, "aria-disabled": "true") : options.merge(type: :submit, name: "move", value: move)
      render(Core::UI::ButtonComponent.new(**options)) { render(Core::UI::IconComponent.new(name: icon, class: "size-4")) }
    end

    def blocked?(move) = (@first && BLOCKED_AT_FIRST.include?(move)) || (@last && BLOCKED_AT_LAST.include?(move))
  end
end
```

Read the buttons first. Each row is a `<li>` with the content (whatever the page gives), and a group of four buttons in one small form that sends a `PATCH` to the row's address. A button sends its own value as the `move` parameter. A button that cannot do its move (the first row's "up" and "top", the last row's "down" and "bottom") is still a button, but of type `button` with `aria-disabled="true"`: it submits nothing, and pressing it does nothing. It is not `disabled`, because a disabled button cannot take the focus, and after a move the focus has to stay on the button the user used, which may now be at an end of the list.

The accessible names include the row's title ("Move up: Water the plants"), because a screen reader user who jumps from button to button hears only the name. The words come from the page, in the user's language.

The buttons use four new icons. Add them to `PATHS` in `app/components/core/ui/icon_component.rb`, above its last entry:

```ruby
# app/components/core/ui/icon_component.rb (in PATHS)
chevron_up: "m4.5 15.75 7.5-7.5 7.5 7.5",
chevron_down: "m19.5 8.25-7.5 7.5-7.5-7.5",
chevron_double_up: "m4.5 18.75 7.5-7.5 7.5 7.5m-15-6 7.5-7.5 7.5 7.5",
chevron_double_down: "m4.5 5.25 7.5 7.5 7.5-7.5m-15 6 7.5 7.5 7.5-7.5",
```

Two details of the preview. The Theme page of the admin section shows every preview of every component at once, so no element id may repeat between examples: each example has its own prefix. And `render` inside a preview builds a preview request, so the content of the slot is rendered to a string with `ApplicationController.render`.

### Moving a todo

One route moves a todo. Nest it under the todos:

```ruby
# config/routes.rb (replaces resources :todos)
resources :todos do
  resource :position, only: :update
end
```

`planner_todo_position_path(todo)` is `PATCH /planner/todos/:todo_id/position`. It is a singular resource: a todo has one position.

Copy [`test/controllers/planner/positions_controller_test.rb`](../files/08-todos/test/controllers/planner/positions_controller_test.rb) and delete from your copy the whole `describe "next to another todo, as a drag leaves it"` block, which is step 7. What remains says that:

- anonymous visitors are sent to sign in,
- each of `up`, `down`, `top` and `bottom` reorders, goes back to the list, says where the todo went ("Call mom" moved to position 2 of 4.) and keeps the id of the todo in `flash[:moved_id]`,
- a move that goes nowhere says "already there" and changes nothing,
- a move it does not know, empty or in capitals, is refused with an alert,
- another user's todo, and an event or a task by that route, are a 404,
- an Italian user gets the notice in Italian.

```ruby
# app/controllers/planner/positions_controller.rb
# Moves a todo in the user's list.
#
# The rules are the model's (Todo#move); this reports what happened, and keeps
# the id of the todo that moved for the page to highlight.
class Planner::PositionsController < ApplicationController
  MOVES = %w[up down top bottom].freeze

  def update
    todo = Planner::Todo.owned_by(Current.user).find(params[:todo_id])
    if MOVES.exclude?(params[:move].to_s)
      flash[:alert] = t(".refused")
    elsif todo.move(params[:move].to_sym)
      flash[:notice] = t(".moved", title: todo.title, position: todo.position, count: Planner::Todo.owned_by(Current.user).count)
      flash[:moved_id] = todo.id
    else
      flash[:alert] = t(".unchanged", title: todo.title)
    end
    redirect_to planner_todos_path, status: :see_other
  end
end
```

The todo is found through the user's own todos, so another user's id, or the id of an event, is a 404 like on every other item page. The word is checked against a list before it becomes a symbol: `params[:move].to_sym` would otherwise turn anything the user types into a symbol. The answer is always a redirect to the list: a Turbo form follows it, and the page is refreshed.

The notice is the announcement. The layout shows a notice as a message with `role="status"`, which screen readers announce, so "Call mom moved to position 2 of 4." is announced without further work. `flash[:moved_id]` is not shown to anyone: the layout draws only the kinds of flash it knows, and the list reads this one to know which row to highlight.

### The list page

The helper that turns a todo into a row, and into an entry:

```ruby
# app/helpers/planner/todos_helper.rb
# The pieces of the todo list: a row's move buttons and words, and the entry a todo is drawn as
module Planner::TodosHelper
  def todo_row(todo, first:, last:, moved_id:)
    title = todo.title
    {
      id: "todo_#{todo.id}", move_url: planner_todo_position_path(todo), first:, last:, highlight: todo.id == moved_id,
      labels: %i[group up down top bottom].index_with { |key| t("planner.positions.labels.#{key}", title:) }
    }
  end

  # The same entry the calendar draws, without a time line (a todo has no moment of its own)
  def todo_entry(todo)
    attributes = entry_attributes(todo)
    render(Core::UI::EntryComponent.new(**attributes.except(:check, :from, :to), show_time: false)) do |entry|
      entry.with_check { attributes[:check] } if attributes[:check]
    end
  end
end
```

A todo row is the entry of chapters 6 and 7: the helper that builds it for events and tasks builds it for todos, and the done box, the title link that opens the dialog and the state words come with it.

It asks the item for clock times, which a todo does not have. Change `entry_attributes` so that it asks only items that have them:

```ruby
# app/helpers/planner/entries_helper.rb (in entry_attributes)
from: (clock_minutes(item.start_time) if item.timed?), to: (clock_minutes(item.end_time) if item.timed?),
```

The hash also holds keys that the entry component does not take: `from` and `to`, which the grids use, and `check`, the done box, which goes into the component's `check` slot. `todo_entry` takes them out of the hash and fills the slot.

Now the page:

```erb
<%# app/views/planner/todos/index.html.erb %>
<% content_for :title, t(".title") %>
<%# Refresh by morphing, so a tick or a move keeps the scroll position and the focus %>
<% turbo_refreshes_with method: :morph, scroll: :preserve %>
<div class="w-full" data-controller="focus-fallback">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
  <%= render(Core::UI::PageToolbarComponent.new) do |toolbar| %>
    <% toolbar.with_leading do %>
      <%= new_item_button(Planner::Todo, t(".new")) %>
    <% end %>
  <% end %>
  <%= render(Core::UI::ReorderableListComponent.new(label: t(".list"), empty_text: t(".empty"))) do |list| %>
    <% @todos.each_with_index do |todo, index| %>
      <% list.with_row(**todo_row(todo, first: index.zero?, last: index == @todos.size - 1, moved_id: @moved_id)) do %>
        <%= todo_entry(todo) %>
      <% end %>
    <% end %>
  <% end %>
  <%= item_dialog %>
</div>
```

`turbo_refreshes_with method: :morph, scroll: :preserve` is the instruction of chapter 6: when the page is refreshed after a move or a tick, Turbo morphs the new page into the old instead of replacing it. The scroll position stays, and so does the focus, when the element still exists.

The controller reads the id of the todo that moved:

```ruby
# app/controllers/planner/todos_controller.rb (index)
def index
  @todos = Planner::Todo.owned_by(Current.user).in_order
  @moved_id = flash[:moved_id]
end
```

### Highlighting the moved row

When a row moves, it jumps to another place in the list, and the person has to find it again. To help find it, we give it a tinted background for about two seconds:

```javascript
// app/javascript/controllers/highlight_controller.js
import { Controller } from "@hotwired/stimulus"

// Shows for a moment that an element is the one that just changed: swaps a class pair, then swaps it back. The
// classes come from the page (so Tailwind sees them); reduced motion needs no special case because the swap is
// instant, not an animation.
export default class extends Controller {
  static classes = ["on", "off"]
  static values = {
    duration: { type: Number, default: 2000 },
    token: String
  }

  connect() {
    this.connected = true
    this.start()
  }

  disconnect() {
    this.connected = false
    clearTimeout(this.timer)
  }

  // The page gives a new token each time it marks the element, so an element
  // that is still highlighted from an earlier change starts over.
  tokenValueChanged() {
    if (this.connected) this.start()
  }

  start() {
    clearTimeout(this.timer)
    this.element.classList.remove(...this.offClasses)
    this.element.classList.add(...this.onClasses)
    this.timer = setTimeout(() => this.clear(), this.durationValue)
  }

  clear() {
    this.element.classList.remove(...this.onClasses)
    this.element.classList.add(...this.offClasses)
    this.leave()
  }

  // Take this controller off the element when it is done. Otherwise the element
  // keeps the attribute, and when a later refresh marks it again the page sees
  // no change and the controller does not connect: there is no new highlight.
  leave() {
    const others = this.element
      .getAttribute("data-controller")
      .split(" ")
      .filter((name) => name !== this.identifier)
    if (others.length)
      this.element.setAttribute("data-controller", others.join(" "))
    else this.element.removeAttribute("data-controller")
  }
}
```

The classes are named by the page (`data-highlight-on-class`, `data-highlight-off-class`), because Tailwind generates only the classes it finds written in the source: they are written in the row component. The tint is a class swap, not an animation, so it needs no special case for people who asked for reduced motion.

When the two seconds are over, the controller takes itself off the element (`leave`). The morph that follows a move adds `data-controller="highlight"` to the row that moved. If the row kept the attribute from the last time, the page would see no change, the controller would stay as it was, and the row would not be highlighted again.

The same happens if the row is moved again while it is still highlighted: the attribute is there already. So the component gives the row a new random token (`data-highlight-token-value`) each time it draws it highlighted. When the token changes, the controller starts the two seconds over.

### Keeping the keyboard where it was

A person moves a todo with the keyboard: Tab to a button, Enter. The server answers with a redirect, Turbo refreshes the page, and the focus must still be on that button.

Turbo makes this hard. It disables the submit button of a form while the request is in flight, and a disabled element loses the focus, which falls back to `<body>`. The user would start again from the top of the page after every move.

A small controller remembers the control that was used and gives the focus back:

```javascript
// app/javascript/controllers/focus_fallback_controller.js
import { Controller } from "@hotwired/stimulus"

// Keeps the keyboard focus on the control the user just used after the page
// refreshes. If that control is gone, focus goes to the page heading.
//
// A refresh can remove or move the focused element, and the browser then puts
// focus on <body>: a keyboard user would start again from the top of the page.
// Turbo also disables a submit button while its request runs, which drops focus
// too, so the control is noted when its form is submitted.
export default class extends Controller {
  connect() {
    this.check = () => requestAnimationFrame(() => this.restore())
    // Note the control used (the submitter, else the focused element) before
    // Turbo disables it.
    this.remember = (event) =>
      (this.focusedId =
        event.submitter?.id || document.activeElement?.id || null)
    document.addEventListener("submit", this.remember, true)
    document.addEventListener("turbo:morph", this.check)
    document.addEventListener("turbo:render", this.check)
    // `close` does not bubble: listen while it travels down
    document.addEventListener("close", this.check, true)
  }

  disconnect() {
    document.removeEventListener("submit", this.remember, true)
    document.removeEventListener("turbo:morph", this.check)
    document.removeEventListener("turbo:render", this.check)
    document.removeEventListener("close", this.check, true)
  }

  restore() {
    const active = document.activeElement
    const lost =
      !active ||
      active === document.body ||
      active.closest("dialog:not([open])")
    // The noted control is for this refresh only.
    const remembered = this.focusedId
    this.focusedId = null
    if (!lost) return

    const same = remembered && document.getElementById(remembered)
    if (same) return same.focus({ preventScroll: true })

    const heading = document.querySelector("main h1")
    if (!heading) return
    if (!heading.hasAttribute("tabindex"))
      heading.setAttribute("tabindex", "-1")
    heading.classList.add("focus:outline-none")
    // Do not scroll: the morph already kept the scroll position.
    heading.focus({ preventScroll: true })
  }
}
```

In order:

1. When any form is submitted, the controller notes the id of the button that submitted it (`event.submitter`), or of the focused element. It does this on the `submit` event, in the capture phase, before Turbo disables the button.
2. When the page was morphed or rendered, or a dialog closed, it waits for the next frame and checks whether the focus is lost: on nothing, on `<body>`, or inside a dialog that is no longer open.
3. If it is lost and the noted element is still on the page, that element takes the focus, without scrolling. That is the move button the user pressed. The ids of the buttons are stable (`todo_12_up`) exactly to allow for this.
4. If the element is gone, the focus goes to the page heading. A heading is not focusable, so the controller gives it `tabindex="-1"`, which lets a script focus it without adding it to the Tab order.

The noted id is cleared at every check. Without that, a later loss of focus with no form behind it, such as a dialog closing, could send the focus to a row the user touched a minute ago.

The same controller serves any list that changes under the keyboard. The page of the next chapter uses it too.

### The texts

Merge into `config/locales/planner/en.yml`, inside `planner:`:

```yaml
positions:
  labels:
    bottom: "Move to bottom: %{title}"
    down: "Move down: %{title}"
    group: Move %{title}
    top: "Move to top: %{title}"
    up: "Move up: %{title}"
  update:
    moved: "“%{title}” moved to position %{position} of %{count}."
    refused: That move is not possible.
    unchanged: "“%{title}” is already there."
todos:
  index:
    list: Todo list
```

(`list` goes next to the `empty`, `new` and `title` that are already in `todos.index`.)

Add the Italian twins and normalize.

### The tests of the list

Copy [`test/controllers/planner/todos_controller_test.rb`](../files/08-todos/test/controllers/planner/todos_controller_test.rb) again, this time keeping every example.

The new ones say that the list shows the user's todos in their own order and nobody else's, that a move shows when the page is loaded again, that a priority pill and a done todo show with no time line, that each todo has a tick box, that the todo just moved is highlighted once, and that a todo opens in the dialog and comes back to this page.

Copy [`test/system/planner/todos_test.rb`](../files/08-todos/test/system/planner/todos_test.rb) and delete from your copy the `describe "by dragging"` block, which is step 7.

The examples that remain are the ones that need a browser:

- a move up says where the todo went, and the focus is still on the button that was used,
- the same with "to top" and "to bottom" one after the other,
- a button at the end of the list does nothing and keeps the focus,
- the keyboard alone: Enter on a move button,
- the highlight shows and goes, also with reduced motion emulated,
- ticking keeps the focus on the box,
- a todo created in the dialog with the priority urgent is the first,
- an empty list says so,
- axe in both themes with a todo open in the dialog, the edit form and the new form, at 1400 and at 320 pixels,
- a 255-character title and the buttons stay inside a 320 pixel window,
- the todo pages fit a 320 pixel window.

An example that guards the focus:

```ruby
# test/system/planner/todos_test.rb (one example)
it "moves a todo up, says where it went, and leaves focus on the button that was used" do
  visit planner_todos_path
  click_button "Move up: Third"
  assert_text "“Third” moved to position 2 of 3."
  assert_equal %w[First Third Second], titles
  assert_selector "button[aria-label='Move up: Third']:focus"
end
```

To see that it guards something, comment out `data-controller="focus-fallback"` in `app/views/planner/todos/index.html.erb` and run the file: the focus falls to the page and the example fails. Put it back.

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

Start the server and open Lookbook. Look at the examples of the reorderable list: `default`, `just_moved` (the second row is tinted for two seconds, reload to see it), `one_row`, `long_title` and `empty`. Every button of the one-row list is inert. The long title wraps and the buttons stay inside the row.

Then open Todos with a few todos in it. Click "Move up" on the third one: it goes to the second place, a notice says where it went, the row is tinted for a moment, and the focus is still on that button. Press the "Move up" of the first todo: nothing happens. Do the same with only the keyboard.

Optionally, run `bin/ci`. It passes.

Commit: `Add the todo list with move buttons`.

## 7. Drag and drop

Dragging is a shortcut for people with a pointer. It sends the same thing as the buttons: "this todo now follows that one". The library that does the dragging is [SortableJS](https://github.com/SortableJS/Sortable).

Pin it. The project uses import maps, so the file is downloaded into the project and served from there:

```bash
bin/importmap pin sortablejs
```

This downloads `vendor/javascript/sortablejs.js` and adds a line to `config/importmap.rb`:

```ruby
# config/importmap.rb
pin "sortablejs" # @1.15.7
```

If you prefer not to download it, copy [`sortablejs.js`](../files/08-todos/vendor/javascript/sortablejs.js) and the line above. Keep the license comment at the top of the file: it is MIT licensed and the header must stay.

The pin has no remote address, so the application serves the library itself. That matters for the Content Security Policy of chapter 4: the page loads no script from another site. The importmap test of chapter 1 fails if a pin ever points to one.

### The markup of the list

The list needs three things for the library: a wrapper that carries the controller, a handle to grab, and a hidden form for the drop to submit. The rows also need to say who they are, because a drop is sent as "after this todo".

The handle uses a new icon. Add it to `PATHS` in `app/components/core/ui/icon_component.rb`, above its last entry:

```ruby
# app/components/core/ui/icon_component.rb (in PATHS)
grip: "M8.25 6.75h.008v.008H8.25V6.75Zm0 5.25h.008v.008H8.25V12Zm0 5.25h.008v.008H8.25v-.008Zm7.5-10.5h.008v.008h-.008V6.75Zm0 5.25h.008v.008h-.008V12Zm0 5.25h.008v.008h-.008v-.008Z",
```

In the component, the list is wrapped, and gets the form:

```ruby
# app/components/core/ui/reorderable_list_component.rb (replaces the ol in call, and adds drop_form)
def call
  return tag.p(@empty_text) if rows.empty?

  tag.div(data: {controller: "sortable", sortable_handle_value: "[data-sortable-handle]"}) do
    safe_join([tag.ol(safe_join(rows), "aria-label": @label, class: "space-y-2", data: {sortable_target: "list"}), drop_form])
  end
end

# What a drop sends: the sortable controller aims this form at the dropped
# row's address and fills in the neighbor the row now follows (`after`) or, at
# the top, precedes (`before`).
def drop_form
  form_with(url: "#", method: :patch, hidden: true, data: {sortable_target: "form"}) do
    safe_join([hidden_field_tag(:after, nil, id: nil, data: {sortable_target: "after"}), hidden_field_tag(:before, nil, id: nil, data: {sortable_target: "before"})])
  end
end
```

The row takes the id the server knows it by, carries its own address, and draws the handle:

```ruby
# app/components/core/ui/reorderable_list_component.rb (in Row)
# item_id: what the server knows the row by (sent as the neighbor of a drop).
def initialize(id:, item_id:, move_url:, first:, last:, labels:, highlight: false)
  @id = id
  @item_id = item_id
  @move_url = move_url
  # ... the rest as before
end

def call
  data = {sortable_url: @move_url, sortable_item_id: @item_id}.merge(@highlight ? highlight_data : {})
  tag.li(id: @id, class: "flex flex-wrap items-start gap-2 rounded border border-base-300 bg-base-100 p-2", data:) do
    safe_join([handle, tag.div(content, class: "min-w-0 grow basis-40"), move_buttons])
  end
end

private

# Only a pointer uses it: the buttons are the way for everyone else, so it
# is hidden from assistive technology.
def handle
  tag.span(render(Core::UI::IconComponent.new(name: :grip, class: "size-5", "stroke-width": "3")), "aria-hidden": "true", data: {sortable_handle: true},
    class: "flex size-6 shrink-0 cursor-grab touch-none items-center justify-center text-base-content/70")
end
```

The todo helper gives each row its id:

```ruby
# app/helpers/planner/todos_helper.rb (in todo_row)
id: "todo_#{todo.id}", item_id: todo.id, move_url: planner_todo_position_path(todo), first:, last:, highlight: todo.id == moved_id,
```

Now put back what you left out in step 6. In the component test and the preview, restore the `item_id:` argument as in the files ([test](../files/08-todos/test/components/core/ui/reorderable_list_component_test.rb), [preview](../files/08-todos/test/components/previews/core/ui/reorderable_list_component_preview.rb)), and add the two examples: the list is a sortable list with a handle that only a pointer uses (the handle is `aria-hidden`, has no `tabindex` and holds no button), and it holds the form a drop is sent with.

### The server side

A drop says "after this todo", or "before this one" when the row went to the top. The controller of step 6 takes `after` and `before` as well, and refuses anything that is not exactly one of the three.

Copy [`test/controllers/planner/positions_controller_test.rb`](../files/08-todos/test/controllers/planner/positions_controller_test.rb) again, this time keeping the block `describe "next to another todo, as a drag leaves it"`. It says that:

- `after` puts a todo after the neighbor, and `before` before it,
- a neighbor that is another user's todo, an event or a task, or junk, is refused with an alert and changes nothing,
- a neighbor that is the todo itself, or a drop that leaves the order as it was, says "already there",
- a request that asks for two things at once, or for none, is refused,
- an empty `before` next to a full `after` counts as not given, which is how the list's own form sends it.

Replace the controller:

```ruby
# app/controllers/planner/positions_controller.rb
# Moves a todo in the user's list, by a button (`move`: up, down, top, bottom) or
# by a drop (`after` or `before`: the todo it now sits next to).
#
# The rules are the model's (Todo#move); this reports what happened, and keeps
# the id of the todo that moved for the page to highlight.
class Planner::PositionsController < ApplicationController
  MOVES = %w[up down top bottom].freeze

  def update
    todo = Planner::Todo.owned_by(Current.user).find(params[:todo_id])
    move = requested_move
    if move.nil?
      flash[:alert] = t(".refused")
    elsif todo.move(move)
      flash[:notice] = t(".moved", title: todo.title, position: todo.position, count: Planner::Todo.owned_by(Current.user).count)
      flash[:moved_id] = todo.id
    else
      flash[:alert] = t(".unchanged", title: todo.title)
    end
    redirect_to planner_todos_path, status: :see_other
  end

  private

  # Returns the move asked for: a symbol (:up), a hash ({after: todo}) or nil
  # when the request is not exactly one valid move. A neighbor must be one of
  # the user's own todos.
  def requested_move
    given = params.permit(:move, :after, :before).to_h.compact_blank
    return unless given.size == 1

    key, value = given.first
    return MOVES.include?(value) ? value.to_sym : nil if key == "move"

    neighbor = Planner::Todo.owned_by(Current.user).find_by(id: value)
    {key.to_sym => neighbor} if neighbor
  end
end
```

`requested_move` answers a symbol (`:up`), a hash (`{after: todo}`) or `nil` for "not a move". `compact_blank` drops the empty fields, so the list's hidden form can send both `after` and `before` with one of them empty. A neighbor is found through the user's own todos; one that does not exist, or belongs to someone else, or is an event, is `nil`, and the request is refused with the alert. Here a foreign neighbor is an alert and not a 404 because the todo being moved is the one that was authorized: the neighbor is only a hint about where it goes.

### The Stimulus controller

```javascript
// app/javascript/controllers/sortable_controller.js
import { Controller } from "@hotwired/stimulus"
import Sortable from "sortablejs"

// Lets the user reorder a list by dragging a row by its handle.
//
// A drop is sent to the server as "this row now follows that row" (or "precedes
// that row", at the top) through the list's hidden form, so Turbo handles the
// answer like any other form submission. Dragging is a shortcut: the move
// buttons do the same.
export default class extends Controller {
  static targets = ["list", "form", "after", "before"]
  static values = { handle: String }

  connect() {
    const reduced = window.matchMedia(
      "(prefers-reduced-motion: reduce)"
    ).matches
    this.sortable = Sortable.create(this.listTarget, {
      handle: this.handleValue,
      draggable: "li",
      animation: reduced ? 0 : 150,
      onEnd: (event) => this.drop(event)
    })
  }

  disconnect() {
    // Turbo may restore the page from its cache: destroy the instance so the
    // list is not made sortable twice.
    this.sortable?.destroy()
    this.sortable = null
  }

  drop({ item, oldIndex, newIndex }) {
    if (oldIndex === newIndex) return

    const previous = item.previousElementSibling
    const next = item.nextElementSibling
    this.afterTarget.value = previous ? previous.dataset.sortableItemId : ""
    this.beforeTarget.value = previous ? "" : next.dataset.sortableItemId
    this.formTarget.action = item.dataset.sortableUrl
    this.formTarget.requestSubmit()
  }
}
```

The library does the dragging and calls `onEnd` when the row is dropped.

The controller then looks at the DOM: the row that now sits above the dropped row is its new predecessor, and if there is none, the row has gone to the top and its successor is what it precedes.

It writes that id into the hidden form that the component rendered, points the form at the dropped row's own address (`data-sortable-url`) and submits it with `requestSubmit()`. This is a normal Turbo form submission: the CSRF token is in the form, the answer is the same redirect, and the notice, the highlight and the morph work as for a button.

Three more details. `handle` limits the drag to the grip: pressing on the title opens the todo, as before. `animation` is 0 for people who asked for reduced motion. And `disconnect` destroys the library's instance, because Turbo may keep the page in its cache and bring it back, and the list must not be made sortable twice.

SortableJS writes inline `style` attributes on the row while it drags. The Content Security Policy forbids `style` attributes in the HTML, but not styles set from a script through the DOM, so it works. Every system test since chapter 4 records the policy's violations and fails on one, so the drag tests cover it.

### The browser tests

Copy [`test/system/planner/todos_test.rb`](../files/08-todos/test/system/planner/todos_test.rb) again, this time keeping `describe "by dragging"`.

It has:

- a drop sent to the server: the test moves the row in the page by script and calls the controller's `drop` as the library would, and the server order changes and the notice shows,
- a drop where the row was does not ask the server,
- a real drag with the mouse, from the handle to another row,
- the handle is `aria-hidden` and never takes the focus.

The third one drives a real pointer with Selenium's action API:

```ruby
# test/system/planner/todos_test.rb (one example)
it "can be dragged with a mouse by its handle" do
  visit planner_todos_path
  handle = find("##{row_id("Third")} [data-sortable-handle]")
  target = find("##{row_id("First")}")
  page.driver.browser.action.move_to(handle.native).click_and_hold.move_to(target.native, 0, -10).move_by(0, -5).release.perform
  assert_text "“Third” moved to position 1 of 3."
  assert_equal %w[Third First Second], titles
end
```

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

Start the server, open Todos and drag a todo by its grip: it moves, the notice says where it went, and the row is tinted. Drag one to the top. Drag one and drop it where it was: nothing is sent. Try it on a narrow window as well.

Optionally, run `bin/ci`. It passes.

Commit: `Add drag and drop to the todo list`.

## 8. Demo todos

Add demo todos to `db/seeds.rb`.

The seeds already wipe the demo user's items and recreate them with fresh dates, and the wipe covers todos too. The todos are created below the tasks:

```ruby
# db/seeds.rb (below the tasks)
# Todos: the urgent and high ones are put on top of the list as they are created, the rest at the bottom
[
  {title: "Water the plants"},
  {title: "Call mom", priority: :high},
  {title: "Finish the book", done: true},
  {title: "Renew the license", priority: :low},
  {title: "Fix the leaking tap", priority: :urgent},
  {title: "Sort the photos", notes: "From the summer trip."}
].each do |attrs|
  Planner::Todo.create!(user: demo_user, title: attrs[:title]) do |todo|
    todo.assign_attributes(attrs.slice(:priority, :notes))
    todo.mark_done(true) if attrs[:done]
  end
end

# A few priorities on the events and tasks too, so the lists show the markers
{Planner::Event => {"Dentist" => :high, "Planning" => :urgent, "Code review" => :urgent}, Planner::Task => {"Write the report" => :high, "Renew the passport" => :urgent}}.each do |type, priorities|
  priorities.each { |title, priority| type.owned_by(demo_user).find_by(title:)&.update!(priority:) }
end
```

The order in the list is not the order here.

"Call mom" is high, so it goes to the top when created. "Fix the leaking tap" is urgent and is created after it, so it goes above it. The list reads: the tap, "Call mom", "Water the plants", "Finish the book", "Renew the license", "Sort the photos".

The second block puts a priority on five existing events and tasks, so the markers show in the calendar, the agenda and the schedule too.

One of them is the worst case for a card. "Code review" is 30 minutes long, overlaps two other events, and now it is also abandoned and urgent: two statuses and a title, in the smallest card the grid draws. It tracks done, but an abandoned item has no box. Give the events a state, so it can be abandoned:

```ruby
# db/seeds.rb (in the events)
{title: "Code review", days: 0, times: %w[10:30 11:00], tracks_done: true, state: "abandoned"},
```

```ruby
# db/seeds.rb (in the loop that creates the events)
event.assign_attributes(day: Date.current + attrs[:days], tracks_done: attrs.fetch(:tracks_done, 0), state: attrs.fetch(:state, "active"))
```

Copy [`test/seeds_test.rb`](../files/08-todos/test/seeds_test.rb). It gains two examples:

```ruby
# test/seeds_test.rb (the new examples)
it "gives the demo user a todo list in order, with a priority mix and one done, one set however often it runs" do
  load_seed_as_development
  load_seed_as_development
  demo = User.find_by!(email_address: "demo-user@example.com")
  todos = Planner::Todo.owned_by(demo).in_order
  _(todos.map(&:position)).must_equal (1..6).to_a
  _(todos.first.title).must_equal "Fix the leaking tap"
  _(todos.map(&:priority).uniq).must_include "urgent"
  _(todos.count(&:done?)).must_equal 1
end

it "marks a few demo events and tasks with a priority" do
  load_seed_as_development
  demo = User.find_by!(email_address: "demo-user@example.com")
  _(Planner::Item.owned_by(demo).where.not(priority: 1).count).must_be :>=, 4
end
```

The positions are checked as 1 to 6 after two runs: the wipe and the gem leave no gap and no leftover.

Run `bin/rails test test/seeds_test.rb`, then `bin/rails db:seed`. Sign in as `demo-user@example.com` and open Todos. Then open the week and the day view of the calendar, and look at today: "Code review" is the card to check. Its icons and its title must be visible and the whole card must open the event when clicked.

Optionally, run `bin/ci`. It passes.

Commit: `Add demo todos`.

## 9. Final checks

Run `bin/ci`, then do what the tests cannot:

- Run `bin/rails db:seed`, sign in as `demo-user@example.com` and open Todos. The tap is first, with the red pill, then "Call mom" with the amber one. "Finish the book" is ticked and subdued. "Renew the license" has the green pill.
- Look at the pills of the four levels in Lookbook, in both themes. Are the three colors distinct from each other and from the neutral one? Can you tell low from urgent with the colors out of the picture? Count the bars.
- Create a todo from "New todo" with priority "High": it is at the top. Create one with "Low": it is at the bottom. Edit the priority of one in the middle: it does not move.
- Move a todo with each of the four buttons, with the mouse and then only with the keyboard (Tab to a button, Enter). The focus stays on the button used, also at the ends of the list. The notice says where the todo went. The row is tinted for a moment.
- Press a move button that cannot move: the first row's "up". Nothing happens, and nothing is said.
- Drag a todo by its grip to the middle of the list, to the top and to the bottom. Drag with a touch screen, or with the browser's touch emulation, if you can.
- Open two tabs on the list. Move a todo in the first, then try to move it again in the second, whose page is stale. The order stays whole: no todo disappears, none is twice in the list.
- Tick a todo with the space bar: the focus stays on the box.
- Open a todo: no day, no time, no "When" row, and no abandon button. Open its address with `/edit`: no day and no time fields either.
- Delete the last todo: the list says there are none, and offers to add the first one. You can then add some back manually or run `bin/rails db:seed` again.
- Copy the address of one of your todos and open it as another user: a not-found page.
- Change the language to Italian: the list is "Da fare", the buttons read "Sposta su: ..." and the notice is Italian.
- Open the calendar and the agenda: the priorities set by the seeds show as pills, and there are no todos there.
- Look at the cards where space is scarce, in the week and in the day view, in both themes: the short, overlapping "Code review" (two status icons and a title), "Dentist", "Planning", and an event with a very long title. The box and the icons of a card are on one line. The title is visible, or at least its link is: click anywhere on the card and the event opens. The lines are together at the top of a tall card. Hover the cards: the tooltip has the title, the time and the statuses. Do the same at 320 pixels.
- Tick an event from its card with the keyboard and with the mouse: the card-wide link does not take the click.
- Switch to the dark theme and look at the list, a todo page and the dialog.
- Use only the keyboard on the list. Each row has a checkbox, a title link and four buttons: about six stops. Each has a visible focus ring. The grip is never a stop.
- Zoom the page to 200% in a window 640 pixels wide, which leaves 320 CSS pixels: the buttons wrap under the title, and nothing is cut off or scrolls sideways.
- Open the browser's console on the list and drag a row: no Content Security Policy errors.

## Checkpoint

Where you are: [`files/08-todos/`](../files/08-todos/) holds the 68 files of this chapter.

`bin/ci` passes.

A user keeps a list of todos with a priority and an order of their own. They move a todo with four buttons or by dragging it, the move is announced and the moved row is highlighted, and the keyboard stays where it was. Priority shows on events and tasks too. Events, tasks and todos share one controller, one set of pages and one dialog.

Next: [Chapter 9](09-trash.md) adds the trash: deleting an item no longer destroys it.
