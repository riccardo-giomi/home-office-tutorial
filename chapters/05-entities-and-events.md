# 5 - Entities and events

This chapter adds the first record of the planner, the event, and the shared identity that every record will have, the entity.

An event is something that happens on a day, with or without start and end times: a dentist appointment, a bank holiday, the day the rent is due. The chapter builds the tables, the rules that keep an event's times consistent, a paginated list, and the forms to create, show, edit and delete events.

At the end, a signed-in user finds "Events" in the sidebar, sees their upcoming and past events, adds and changes them, and ticks the ones that have a "done" checkbox. Nobody can reach another user's events.

## What you will have at the end

- `Core::Entity` and `Core::EntityRecord`: a row in `core_entities` for every user-facing record, and the concern that a record class includes to get one.
- `planner_items`, one table for all kinds of planner items, with `Planner::Item` and `Planner::Event` on top of it, and check constraints for the rules the database can enforce.
- The rules for an event's times: the form speaks local "HH:MM" strings, the model stores UTC instants and the event's own time zone, and an event with a start and no end gets one 30 minutes later.
- A paginated list of upcoming and past events, with an "Events" entry in the sidebar, and a `Core::UI::PaginationComponent` for it.
- Forms to create and edit an event, a page that shows it, deletion after a confirmation, and an optional "done" checkbox, a `Core::UI::CheckboxComponent`, that saves as soon as it is ticked.
- Demo events in the development seeds.
- Tests for all of it, including accessibility checks in both themes and a check at 320 pixels.

## The files for this chapter

Every file this chapter adds or changes is in [`files/05-entities-and-events/`](../files/05-entities-and-events/), at the same path it has in the application: 45 files. The text shows the parts that teach something and links the locale files and most tests. When in doubt, compare your file with the copy there.

The migration file names in the directory carry the timestamps of the original application. Yours will have the timestamps of the day you generate them.

A few files grow over several steps, such as the locale files, the routes and the controller test. The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter.

---

## 1. The entity

Every record a user sees and owns will have a row in `core_entities`: an event now, a task and a todo in later chapters, and whatever a future module adds.

The entity holds only identity: who owns it and what kind of record it is. Anything the user sees or edits, such as a title or a date, stays in the record's own table.

What hangs from the entity is everything that works the same for every kind of record: ownership, the trash (chapter 9) and the links between records (chapter 11). A module gets those features by including one concern, and Core never has to know the module.

The record's table shares the entity's primary key. The event with id 7 is the record of the entity with id 7.

Rails has a similar pattern, [`delegated_type`](https://api.rubyonrails.org/classes/ActiveRecord/DelegatedType.html).
There the entity holds the record's type and id, and the id is a number of its own: the event with id 7 may belong to the entity with id 3.
The database cannot check that pointer with a foreign key, because the table it points at depends on the type, and deleting one side needs callbacks to remove the other.
With a shared id there is one number, and the database enforces the relation with foreign keys and cascades.

The price is one thing SQLite cannot check: that every entity still has its record. Step 2 adds a test that looks for stray entities.

Start with the test, which talks to the database directly, as the constraint tests of chapters 3 and 4 do. Copy [`test/db/core_entities_constraints_test.rb`](../files/05-entities-and-events/test/db/core_entities_constraints_test.rb). It checks that:

- the three unique indexes exist,
- an entity needs an owner and a record type, and the owner must exist,
- deleting a user deletes their entities,
- `PRAGMA foreign_key_check` finds nothing wrong.

Run it with `bin/rails test test/db/core_entities_constraints_test.rb`. It fails, because the table does not exist.

Generate the migration:

```bash
bin/rails generate migration CreateCoreEntities
```

Then replace its contents:

```ruby
# db/migrate/20261009153106_create_core_entities.rb
class CreateCoreEntities < ActiveRecord::Migration[8.1]
  def change
    create_table :core_entities do |t|
      t.references :user, null: false, foreign_key: {on_delete: :cascade}, index: false
      t.string :record_type, null: false

      t.timestamps
    end
    # What the records of every module and the links reference: ownership travels with the key
    add_index :core_entities, [:id, :user_id], unique: true
    add_index :core_entities, [:id, :record_type], unique: true
    add_index :core_entities, [:id, :user_id, :record_type], unique: true
  end
end
```

- `on_delete: :cascade` makes the database delete a user's entities with the user. Rails turns on SQLite's foreign key enforcement for every connection, so the constraint is always active.
- `index: false` skips the index on `user_id` alone. Nothing looks entities up by owner until the trash does, in chapter 9, and that chapter adds the index it needs.
- SQLite lets a foreign key point only at columns that are the primary key or have a unique index together (see [Foreign key constraints](https://www.sqlite.org/foreignkeys.html), section 3). Step 2 points at `(id, user_id, record_type)`. The other two indexes are for tables that will point at entities later, the links of chapter 11, and a foreign key cannot target a column set without its own unique index.

Run `bin/rails db:migrate`, then the test again, all but one should pass: we are still missing the `Core::Entity` model, we'll get there next.

Now the classes. `Core` becomes a module with a table name prefix, so `Core::Entity` uses the table `core_entities`:

```ruby
# app/models/core.rb
module Core
  def self.table_name_prefix = "core_"
end
```

Only Active Record models read the prefix. The other classes in `Core`, such as `Core::UI` and the manifests, are not affected. `Planner` has the same file since chapter 4, with `"planner_"`.

The entity:

```ruby
# app/models/core/entity.rb
# The identity every user-facing record shares, whatever its module: owner, kind and,
# once records can be trashed, whether it is in the trash. A record's table shares its primary key.
class Core::Entity < ApplicationRecord
  belongs_to :user
  belongs_to :record, polymorphic: true, foreign_key: :id, foreign_type: :record_type, optional: true
end
```

`belongs_to :record` is a plain polymorphic association, with one twist: the foreign key is the entity's own `id`. Rails' `delegated_type` is not used because it wants a list of record classes inside Core, and Core never names a module's class.

`bin/rails test test/db/core_entities_constraints_test` is now all green.

Finally, create a concern that will be included in any model to qualify as an entity:

```ruby
# app/models/core/entity_record.rb
# What a module's record class includes to be an entity's record. The including table keeps its own
# `user_id` (a `belongs_to :user`), guarded by the composite key to the entity.
module Core::EntityRecord
  extend ActiveSupport::Concern

  def self.record_classes = (@record_classes ||= Set.new)

  included do
    Core::EntityRecord.record_classes << base_class
    # optional: the foreign key guarantees the entity, and a presence check would load it (strict loading)
    belongs_to :entity, class_name: "Core::Entity", foreign_key: :id, autosave: true, optional: true
    before_validation :hand_owner_to_entity, on: :create

    # A new record builds its entity on first use
    def entity = super || (build_entity(record_type: self.class.base_class.name) if new_record?)
  end

  private

  def hand_owner_to_entity = entity.user_id = user_id
end
```

- The record's `belongs_to :entity` uses its own `id` as the foreign key. With `autosave: true`, saving a new record saves its new entity first and then takes the entity's id as its own. Nobody creates an entity by hand.
- `entity` builds the entity the first time a new record asks for it, and the record's base class name goes into `record_type`. For a class that uses single table inheritance, the base class is the one that owns the table, so a later `Planner::Event` and `Planner::Task` share the same `record_type`. Converting one into the other changes `type` and never touches the entity.
- `hand_owner_to_entity` copies the record's `user_id` to the entity before the record is validated, so the owner is written once, by the form's controller, and the entity follows.
- `optional: true` is there because of strict loading, which chapter 1 turned on. A required `belongs_to` validates that its target exists by loading it, and strict loading refuses that. The foreign key already guarantees the entity exists.
- `record_classes` collects the base class of every class that includes the concern. The integrity test of step 2 walks it.

Run `bin/rails test`. Nothing includes the concern yet, so the concern gets its tests in step 2.

Optionally, run `bin/ci`. It passes.

Commit: `Add entities`.

## 2. The planner items table

The planner keeps events, tasks and todos in one table, `planner_items`, with single table inheritance on the `type` column: `Planner::Event` now, `Planner::Task` and `Planner::Todo` in chapters 7 and 8. They share most columns and are listed together, and one table lets the database enforce the same rules for all of them. `Planner::Item` is the base class and the record of an entity.

Tests first again. Copy [`test/db/planner_items_constraints_test.rb`](../files/05-entities-and-events/test/db/planner_items_constraints_test.rb).
Two helpers carry the file:

```ruby
# test/db/planner_items_constraints_test.rb (the helpers)
def insert_item(type: "Planner::Event", title: "Dentist", day: "'2026-10-07'", starts_at: "NULL", ends_at: "NULL",
  time_zone: "NULL", state: "active", tracks_done: false, done_at: "NULL", user_id: user.id, id: nil, record_type: "Planner::Item")
  id ||= insert_entity(user_id:)
  connection.execute(<<~SQL)
    INSERT INTO planner_items (id, user_id, record_type, type, title, day, starts_at, ends_at, time_zone, state, tracks_done, done_at, created_at, updated_at)
    VALUES (#{id}, #{user_id}, '#{record_type}', '#{type}', '#{title}', #{day}, #{starts_at}, #{ends_at}, #{time_zone}, '#{state}', #{tracks_done}, #{done_at}, '2026-01-01', '2026-01-01')
  SQL
end

def rejects(constraint, **attrs)
  error = _ { insert_item(**attrs) }.must_raise ActiveRecord::StatementInvalid
  _(error.message).must_include constraint
end
```

Every example then reads like a sentence:

```ruby
it "needs the end strictly after the start" do
  rejects "chk_planner_items_window_order", starts_at: "'2026-10-07 07:30:00'", ends_at: "'2026-10-07 07:30:00'", time_zone: "'Europe/Rome'"
  rejects "chk_planner_items_window_order", starts_at: "'2026-10-07 07:30:00'", ends_at: "'2026-10-07 07:00:00'", time_zone: "'Europe/Rome'"
end
```

As in chapter 4, the SQL is written by hand on purpose: the model must not be what rejects the row. The values are literals in the test file and never come from input. Because an item cannot exist without its entity, `insert_item` creates the entity first.

Copy the entity tests too:

- [`test/models/core/entity_test.rb`](../files/05-entities-and-events/test/models/core/entity_test.rb), without its last example, "goes when its record is destroyed". Step 7 adds that one. The other examples check that creating an event creates one entity with the same id, owner and base class, that the entity gives back an event when the record is preloaded, that changing an item's `type` leaves the entity alone, and that creating, finding and updating an event never load its entity, which strict loading would not allow.
- [`test/integration/entities_integrity_test.rb`](../files/05-entities-and-events/test/integration/entities_integrity_test.rb), the test that looks for the one thing the database cannot refuse, an entity without its record:

```ruby
# test/integration/entities_integrity_test.rb
# SQLite cannot check across tables without triggers: an entity whose record is missing is found here
describe "entities and their records" do
  it "has no entity without its record" do
    Rails.application.eager_load!
    _(Core::EntityRecord.record_classes).wont_be_empty
    Core::EntityRecord.record_classes.each do |record_class|
      strays = Core::Entity.where(record_type: record_class.name).where.not(id: record_class.select(:id))
      _(strays.pluck(:id)).must_be_empty
    end
  end
end
```

`eager_load!` loads every class, so every record class has included the concern and is in the set. Every module that adds a record class is covered by this test without editing it.

Then the fixtures. Copy [`test/fixtures/planner/items.yml`](../files/05-entities-and-events/test/fixtures/planner/items.yml) and [`test/fixtures/core/entities.yml`](../files/05-entities-and-events/test/fixtures/core/entities.yml). The items:

- `dentist`: a timed event, 09:30 to 10:00 in Rome on 2026-10-07 (the instants are in UTC, 07:30 to 08:00),
- `holiday`: an all-day event,
- `rent_paid` and `rent_open`: events that track done, one done and one not,
- `other_users_event`: an event of another user.

There is one entity per item, with the same label. Rails turns a fixture's label into its id, so `dentist` in `entities.yml` and `dentist` in `items.yml` get the same id, which is how each item finds its entity.
Fixtures bypass the model and its callbacks, so every column that the database requires and has no default for is written in the files.

Run `bin/rails test`. The whole suite fails, because Rails loads every fixture file and the `planner_items` table does not exist yet.

Generate the migration and replace its contents:

```bash
bin/rails generate migration CreatePlannerItems
```

```ruby
# db/migrate/20261009153151_create_planner_items.rb
class CreatePlannerItems < ActiveRecord::Migration[8.1]
  def change
    # Class-table inheritance: the item's id is the id of its entity, which supplies it when the item is saved
    create_table :planner_items do |t|
      t.integer :user_id, null: false
      t.string :record_type, null: false, default: "Planner::Item"
      t.string :type, null: false
      t.string :title, null: false
      t.text :notes
      t.date :day
      t.datetime :starts_at
      t.datetime :ends_at
      t.string :time_zone
      t.string :state, null: false, default: "active"
      t.integer :tracks_done, null: false, default: 0
      t.datetime :done_at
      t.timestamps

      t.foreign_key :core_entities, column: [:id, :user_id, :record_type], primary_key: [:id, :user_id, :record_type], on_delete: :cascade
      t.check_constraint "record_type = 'Planner::Item'", name: "chk_planner_items_record_type"
      t.check_constraint "type IN ('Planner::Event')", name: "chk_planner_items_type"
      t.check_constraint "length(trim(title)) BETWEEN 1 AND 255", name: "chk_planner_items_title"
      t.check_constraint "day IS NULL OR day = date(day)", name: "chk_planner_items_day_format"
      t.check_constraint "day IS NOT NULL OR type = 'Planner::Todo'", name: "chk_planner_items_day_required"
      t.check_constraint "(starts_at IS NULL) = (ends_at IS NULL) AND (starts_at IS NULL) = (time_zone IS NULL)", name: "chk_planner_items_times_paired"
      t.check_constraint "ends_at > starts_at", name: "chk_planner_items_window_order"
      t.check_constraint "state IN ('active', 'abandoned', 'cancelled')", name: "chk_planner_items_state"
      t.check_constraint "state <> 'cancelled' OR type = 'Planner::Event'", name: "chk_planner_items_cancelled_events"
      t.check_constraint "tracks_done IN (0, 1)", name: "chk_planner_items_tracks_done"
      t.check_constraint "done_at IS NULL OR tracks_done = 1", name: "chk_planner_items_done_tracked"
    end
    add_index :planner_items, [:user_id, :type, :day, :starts_at], name: "index_planner_items_on_day"
  end
end
```

The table, column by column:

- `create_table` still makes an `id` column, but the application never lets the table generate it: the entity supplies it. The composite foreign key `(id, user_id, record_type)` to `core_entities` does the main work. The database refuses an item without an entity, an item whose `user_id` differs from its entity's, and a second item on one entity. Deleting the entity, or the user, deletes the item.
- `user_id` is a plain integer with no foreign key of its own: the composite key carries both the ownership and the cascade. It has no index of its own either; the index at the end starts with it.
- `record_type` is fixed to the base class name. It exists so that the composite key can match the entity's `record_type`.
- `day` is a date, the local day on which the event happens. A timed event also has `starts_at` and `ends_at`, instants stored in UTC, and the `time_zone` they were typed in. Step 3 explains why the day is a column of its own.
- `tracks_done` is an on/off setting of the event, so it is an integer that holds 0 or 1 and not a boolean column. A fact, such as "done", is a timestamp: `done_at` holds the moment, which the interface shows.

The checks, in the order of the migration. Each one passes for `NULL`, as in chapter 4, unless the rule says otherwise:

- `type` lists the kinds that exist so far. Each new kind adds itself to the list.
- `title` has between 1 and 255 characters once trimmed.
- `day` is a plain date: `date(day)` turns `'2026-10-07 10:00:00'` into `'2026-10-07'`, which differs from the string, so a datetime is refused. It is required for every type except the todo of chapter 8.
- `times_paired` keeps the start, the end and the zone together: all three are set or all three are `NULL`.
- `window_order` needs the end strictly after the start.
- `state` is one of three values, and only an event may be cancelled. Every item is an event for now, so no test can reach that second rule yet; chapter 7 does.
- `tracks_done` is 0 or 1, and `done_at` can only be set when the event tracks done.

The index serves the list of step 4: the owner, the type, then the day and the start, in the order the list sorts.

Run `bin/rails db:migrate`. Then the classes:

```ruby
# app/models/planner/item.rb
class Planner::Item < ApplicationRecord
  include Core::EntityRecord

  belongs_to :user
  enum :state, {active: "active", abandoned: "abandoned", cancelled: "cancelled"}, default: :active, validate: true

  normalizes :title, with: ->(title) { title.strip }

  validates :title, presence: true, length: {maximum: 255}
  validates :day, presence: true

  scope :owned_by, ->(user) { where(user:) }
end
```

```ruby
# app/models/planner/event.rb
class Planner::Event < Planner::Item
end
```

- `validate: true` on the enum makes an unknown state an ordinary validation error and not an exception.
- `normalizes :title` trims the title when it is assigned, so the database check on the trimmed length is never the first line of defense.
- A `day` such as `2026-02-30` is not a date, so Rails casts it to `nil`, and the presence validation reports it.
- `owned_by` is the scope every controller of the planner will start from. It is how a request reaches only its user's records.

Run `bin/rails test`. All of it passes, including the entity and integrity tests.

Optionally, run `bin/ci`. It passes.

Commit: `Add the planner items table`.

## 3. The time rules of an event

An event may be all day, or timed. A timed event has a start, an end and a time zone, and the form for it has to be easy: the user types a day and two clock times, such as `09:30` and `10:15`, and nothing else.

The model turns those into what the table stores:

- `day` is the local date the user typed. It is a column of its own so that listing and sorting by day needs no time zone arithmetic.
- `starts_at` and `ends_at` are UTC instants.
- `time_zone` is the IANA name of the zone the times were typed in. An event keeps it: a meeting at 09:30 in Rome is still at 09:30 in Rome if the user later moves to Tokyo. A new timed event takes the zone of the request, the effective zone chapter 4 sets, and the form has no zone field. An all-day event that becomes timed takes the zone of the request at that moment.

The rules, as examples. Copy [`test/models/planner/event_test.rb`](../files/05-entities-and-events/test/models/planner/event_test.rb), without its `describe "tracks_done"` block, which belongs to step 7. A few of the examples:

```ruby
# test/models/planner/event_test.rb (some of the examples)
it "stores UTC instants and the zone of the request" do
  Time.use_zone("Europe/Rome") do
    event = build(start_time: "09:30", end_time: "10:15")
    event.save!
    _(event.starts_at.utc.iso8601).must_equal "2026-10-07T07:30:00Z"
    _(event.ends_at.utc.iso8601).must_equal "2026-10-07T08:15:00Z"
    _(event.time_zone).must_equal "Europe/Rome"
    _([event.start_time, event.end_time]).must_equal %w[09:30 10:15]
  end
end

it "fills a blank end 30 minutes after the start" do
  Time.use_zone("Europe/Rome") do
    event = build(start_time: "09:30", end_time: "").tap(&:save!)
    _(event.end_time).must_equal "10:00"
  end
end

it "keeps the stored zone when edited in another zone" do
  event = planner_items(:dentist)
  Time.use_zone("Asia/Tokyo") { event.update!(start_time: "10:00", end_time: "11:00") }
  _(event.time_zone).must_equal "Europe/Rome"
  _(event.starts_at.utc.iso8601).must_equal "2026-10-07T08:00:00Z"
end
```

The file also covers the cases where clocks and calendars misbehave: a time inside the hour skipped when daylight saving time starts, a time inside the hour repeated when it ends, a user so far ahead of UTC that their midnight is yesterday in UTC, a malformed time, and an end before the start. Each of them must produce a field error or a sensible value, never an exception.

Run it. It fails, because the model has no times yet.

The locale file first, because the model's errors need texts. Create `config/locales/planner/en.yml`, the planner module's own file, like `config/locales/core/en.yml`:

```yaml
en:
  activerecord:
    attributes:
      planner/event:
        day: Day
        end_time: End time
        notes: Notes
        start_time: Start time
        title: Title
        tracks_done: Show a done checkbox
    errors:
      models:
        planner/event:
          attributes:
            day:
              not_start_day: must be the day the event starts
            end_time:
              after_start: must be after the start time
              same_day: must be on the same day as the start
```

Every key needs its Italian twin, and you do not have to write Italian: create `config/locales/planner/it.yml` and copy into it the keys of this step from this chapter's [`it.yml`](../files/05-entities-and-events/config/locales/planner/it.yml). Do the same for the keys of steps 4 and 5.

Now run `bundle exec i18n-tasks normalize`, which also writes the leading `---` that the new files need.

The error messages of the other rules (`blank`, `invalid`, `inclusion`) come from the `rails-i18n` gem of chapter 1.

Now the model:

```ruby
# app/models/planner/event.rb
class Planner::Event < Planner::Item
  DEFAULT_DURATION = 30.minutes
  CLOCK_TIME = /\A([01]\d|2[0-3]):[0-5]\d\z/

  # The form speaks local "HH:MM" strings; before_validation turns them into UTC instants
  attr_writer :start_time, :end_time

  before_validation :assemble_times, if: :times_given?
  before_validation :fill_end
  before_validation :forget_done_without_tracking

  validate :times_are_consistent

  def start_time = defined?(@start_time) ? @start_time : clock_time(starts_at)

  def end_time = defined?(@end_time) ? @end_time : clock_time(ends_at)

  def done? = done_at.present?

  def mark_done(done)
    self.done_at = (Time.current if done && tracks_done?)
  end

  # ... Continues in the next code block
```

- `start_time` and `end_time` are not columns. The writers keep what the form sent; the readers give that back, so that a form rejected with an error shows exactly what the user typed, and otherwise they format the stored instants in the event's own zone.
- Three callbacks run before validation, in order. The first builds the instants from the typed times. The second gives an event with a start and no end its default end. The third clears `done_at` when the event does not track done, so the database check `chk_planner_items_done_tracked` is never the first to object.
- `mark_done` only assigns, and it sets the moment only on an event that tracks done. The controller saves.

The rest of the class is private:

```ruby
# app/models/planner/event.rb (the private part)
  private

  def times_given? = defined?(@start_time) || defined?(@end_time) || (persisted? && day_changed? && starts_at.present?)

  def clock_time(instant)
    instant&.in_time_zone(time_zone)&.strftime("%H:%M") if Core::EffectivePreferences.valid_time_zone?(time_zone)
  end

  def assemble_times
    @time_errors = {}
    start = read_clock(:start_time, start_time)
    stop = read_clock(:end_time, end_time)
    if start.blank? && stop.blank?
      self.starts_at = self.ends_at = self.time_zone = nil unless @time_errors.any?
    elsif start.blank?
      @time_errors[:start_time] = :blank
    elsif day && !@time_errors.key?(:start_time)
      zone = time_zone || Time.zone.name
      self.time_zone = zone
      self.starts_at = local_instant(zone, start)
      self.ends_at = stop.present? ? local_instant(zone, stop) : nil
    end
  end

  def read_clock(attribute, value)
    return if value.blank?
    return value if CLOCK_TIME.match?(value.to_s)

    @time_errors[attribute] = :invalid
    nil
  end

  def local_instant(zone, clock) = ActiveSupport::TimeZone[zone].parse("#{day} #{clock}")

  def fill_end
    return if ends_at || !starts_at

    self.ends_at = [starts_at + DEFAULT_DURATION, end_of_start_day].compact.min
    @end_time = clock_time(ends_at) if defined?(@end_time)
  end

  # The default end never spills into the next day; one the user typed is left for validation to judge
  def end_of_start_day
    starts_at.in_time_zone(time_zone).end_of_day.change(usec: 0) if Core::EffectivePreferences.valid_time_zone?(time_zone)
  end

  def forget_done_without_tracking
    self.done_at = nil unless tracks_done?
  end

  def times_are_consistent
    (@time_errors || {}).each { |attribute, error| errors.add(attribute, error) }
    return if @time_errors&.any? || (starts_at.nil? && ends_at.nil?)

    errors.add(:start_time, :blank) if starts_at.nil?
    return errors.add(:time_zone, :inclusion) unless Core::EffectivePreferences.valid_time_zone?(time_zone)
    return if starts_at.nil? || ends_at.nil?

    errors.add(:end_time, :after_start) unless ends_at > starts_at
    errors.add(:end_time, :same_day) unless local_date(ends_at) == day
    errors.add(:day, :not_start_day) unless local_date(starts_at) == day
  end

  def local_date(instant) = instant.in_time_zone(time_zone).to_date
end
```

- `times_given?` decides whether the instants have to be built. They do when the form sent a time, and also when an existing timed event only changes its day: the stored wall-clock times, such as 09:30, are then rebuilt on the new day. Without that, a day-only edit would leave `starts_at` on the old day and fail the check that the day matches.
- `assemble_times` has three outcomes. With both times blank, the event becomes all day: the start, the end and the zone are cleared together, which is what the paired check demands. With only an end, the start is reported as blank. With a start, the zone is the event's own, or the request's if it has none, and the instants are built in it.
- `read_clock` accepts only `HH:MM` with two digits and a valid hour and minute. Anything else is recorded in `@time_errors`. `times_are_consistent` turns the recorded errors into errors on the right attribute, so reading the times and judging them are separate jobs.
- `local_instant` parses `"2026-10-07 09:30"` in the event's zone. For a time that does not exist (the hour skipped when daylight saving time starts) or exists twice (the hour repeated when it ends), Rails picks an instant and does not raise.
- `fill_end` gives an event with a start and no end the default end: 30 minutes later, but never past the end of the start's day. A start at 23:45 ends at 23:59:59. An end the user typed is never changed; `times_are_consistent` checks it.
- The checks at the end say that the end is after the start, that it is on the same day (an event does not span days), and that `day` is the local date of the start. The last one only matters when someone assigns the instants directly, because the form always builds them from the day.
- `Core::EffectivePreferences.valid_time_zone?` is the check of chapter 4, here guarding against a stored zone that is not an IANA name.

Run `bin/rails test test/models/planner/event_test.rb`. It passes. Then run `bundle exec i18n-tasks normalize` and `bin/rails test`.

Optionally, run `bin/ci`. It passes.

Commit: `Add event time rules`.

## 4. Listing events with pagination

The first page of the planner lists a user's events. Upcoming events (from today on, the earliest first) are the default, `?when=past` shows the earlier ones, latest first, and the list shows 25 at a time.

Pagination comes from the [pagy](https://github.com/ddnexus/pagy) gem ([documentation](https://ddnexus.github.io/pagy)). It is small and fast, and its `series_nav` helper already produces a labeled `<nav>` with `aria-current="page"` on the current page.

Add it:

```bash
bundle add pagy --version "~> 43.8"
```

Pagy has its own way of translating its labels.

Make it use Rails' i18n, so that they follow the language of the request:

```ruby
# config/initializers/pagy.rb
# Labels come from Rails I18n (pagy's own locale files), so they follow the request locale
Pagy.translate_with_the_slower_i18n_gem!
```

Start with the tests.

Copy [`test/controllers/planner/events_controller_test.rb`](../files/05-entities-and-events/test/controllers/planner/events_controller_test.rb). It holds the examples of this step and the next, and the next ones are not ready yet.

Keep its first two blocks, `describe "index"` and `describe "navigation"`, and delete everything from `describe "showing"` to the end of the file, except the last `end`. Step 5 puts them back. Some of the examples:

```ruby
# test/controllers/planner/events_controller_test.rb (some of the examples)
before do
  admin.update!(time_zone: "Europe/Rome", time_format: "24h", locale: "en")
  travel_to Time.utc(2026, 10, 5, 12)
end

it "lists the upcoming events of the signed-in user only, earliest first" do
  sign_in_as admin
  get planner_events_path
  assert_response :success
  assert_select "title", "Events | Home Office"
  titles = css_select("tbody tr").map { |row| row.text.squish }
  assert_equal ["Dentist", "Bank holiday", "Rent November"], titles.map { |t| t[/Dentist|Bank holiday|Rent November/] }
  assert_no_match(/Rent October|Someone else/, response.body)
end

it "keeps the page tolerant of junk page numbers" do
  sign_in_as admin
  ["99", "abc", "-1", "0"].each do |page|
    get planner_events_path(page:)
    assert_response :success, "page=#{page}"
  end
end
```

`travel_to` fixes the clock at 2026-10-05, so "upcoming" and "past" mean the same thing on every day the test runs. The junk page numbers are a promise: pagy clamps a page number that is out of range or not a number, and the list never answers with an error.

A time is shown in the zone of the event, which the viewer may not share.

Add an example to [`test/helpers/core/date_time_helper_test.rb`](../files/05-entities-and-events/test/helpers/core/date_time_helper_test.rb), after the one that formats a time in the user's zone:

```ruby
# test/helpers/core/date_time_helper_test.rb (a new example)
it "formats a time in a given zone when the time belongs to that zone, not to the viewer" do
  time = Time.utc(2026, 10, 6, 22, 30)
  with_preferences(time_zone: "America/Los_Angeles", time_format: "24h") do
    assert_dom_equal %(<time datetime="2026-10-07T00:30:00+02:00">00:30</time>), format_time(time, zone: "Europe/Rome")
    assert_dom_equal %(<time datetime="2026-10-06T15:30:00-07:00">15:30</time>), format_time(time)
  end
end
```

The sidebar gains an entry, so two existing tests change.

In `test/integration/sidebar_navigation_test.rb`, the member's links become `["Home", "Events", "Preferences"]` and the administrator's `["Home", "Events", "Users", "Theme", "Preferences"]`, and the first test's name says "Home, Events, then Preferences, ...".
Compare with the [tutorial file](../files/05-entities-and-events/test/integration/sidebar_navigation_test.rb) if in doubt.

In `test/models/core/modules_test.rb`, the test that lays the sidebar out expects `%i[root_path planner_events_path]` for a plain user and `%i[root_path planner_events_path admin_users_path admin_theme_path]` for an administrator, and its name says "Home, the Planner, then Admin".
Compare with the [tutorial file](../files/05-entities-and-events/test/models/core/modules_test.rb) if in doubt.

For the pagination component, copy [`test/components/core/ui/pagination_component_test.rb`](../files/05-entities-and-events/test/components/core/ui/pagination_component_test.rb) and [`test/components/previews/core/ui/pagination_component_preview.rb`](../files/05-entities-and-events/test/components/previews/core/ui/pagination_component_preview.rb).

Both build a pagy object by hand, with `require "pagy/classes/request"`, because pagy only loads its request class when a controller includes its mixin. The test checks that the nav is labeled and the current page is marked, that the other query parameters (`when=past`) stay in the links, that a single page renders nothing, and that at most five page links show.

Run `bin/rails test`. The new examples fail.

Now the pagination component:

```ruby
# app/components/core/ui/pagination_component.rb
# pagy's series nav (labeled <nav>, aria-current on the current page) dressed as daisyUI buttons.
# Everything is styled from here, so views never carry raw classes.
class Core::UI::PaginationComponent < ApplicationComponent
  # Five page links and two arrows still fit a 320 px screen
  SLOTS = 5

  CLASSES = [
    "mt-4",
    "[&_nav]:join",
    "[&_a]:join-item [&_a]:btn [&_a]:btn-sm [&_a]:min-w-8",
    "[&_a[aria-current=page]]:btn-active [&_a[aria-current=page]]:text-base-content [&_a[aria-current=page]]:underline",
    "[&_a[aria-disabled=true]:not([aria-current])]:btn-disabled"
  ].join(" ").freeze

  def initialize(pagy:, label:)
    @pagy = pagy
    @label = label
  end

  def render? = @pagy.last > 1

  def call
    tag.div(@pagy.series_nav(aria_label: @label, slots: SLOTS).html_safe, class: CLASSES)
  end
end
```

- pagy writes plain `<a>` tags, and a view cannot give them classes. The wrapper does it with Tailwind's arbitrary variants: `[&_a]:btn` means "give `btn` to every `a` inside this element". Tailwind finds the classes because they are written out in full in this file.
- The current page is `btn-active`, underlined, in the normal text color. pagy marks it `aria-disabled`, and daisyUI draws disabled links faintly, at 20% opacity, and axe leaves them out of its contrast check. The component restores the full color, and the underline keeps the current page from being marked by color alone. The previous and next links look disabled only when there is nowhere to go.
- `min-w-8` makes every link at least 32 pixels wide, over the 24-pixel minimum for touch targets (WCAG 2.2, criterion 2.5.8).
- `slots: 5` limits the page links to five, besides the previous and next links. With the default number, the nav is wider than a 320-pixel screen.
- `render?` returns false for a single page, so the component renders nothing.
- `series_nav` returns a string of HTML that pagy builds from the page numbers and the label we pass in, which is our own translated text. The component marks it as safe. Never pass it a label that came from a user.

The routes, the controller and the page. Add the planner's namespace to `config/routes.rb`, after the theme route:

```ruby
# config/routes.rb (after resource :theme, only: :update)
namespace :planner do
  resources :events, only: :index
end
```

The controller:

```ruby
# app/controllers/planner/events_controller.rb
class Planner::EventsController < ApplicationController
  include Pagy::Method

  PAGE_SIZE = 25

  def index
    @when = (params[:when] == "past") ? :past : :upcoming
    @pagy, @events = pagy(:offset, listing, limit: PAGE_SIZE)
  end

  private

  def events = Planner::Event.owned_by(Current.user)

  # Both orders walk index_planner_items_on_day, forwards or backwards
  def listing
    if @when == :past
      events.where(day: ...Date.current).order(day: :desc, starts_at: :desc)
    else
      events.where(day: Date.current..).order(:day, :starts_at)
    end
  end
end
```

- `events` is the only way the controller reaches events, and it starts from the current user. Every action of this chapter goes through it.
- An unknown `when` is the same as upcoming. Anything but `"past"` falls into the default, so a made-up value cannot break the page.
- The two orders use `index_planner_items_on_day`: the owner, the type, the day, then the start. SQLite reads the index forwards for upcoming events and backwards for past ones, and the rows come out already in order.
- `pagy(:offset, scope, limit:)` returns the pagy object and the records of the current page.

An event's time belongs to the event's zone, so the helper of chapter 4 learns to format a time in a given zone. Edit `format_time` in `app/helpers/core/date_time_helper.rb`:

```ruby
# app/helpers/core/date_time_helper.rb (format_time)
# zone: for a time that belongs to a place (an event keeps its own zone), not to the viewer
def format_time(time, zone: nil)
  local = time.in_time_zone(zone || Time.zone)
  tag.time(local.strftime(time_pattern), datetime: local.iso8601)
end
```

The view lists the day and the time as the event has them, with the viewer's date and time formats:

```erb
<%# app/views/planner/events/index.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
  <%= render(Core::UI::PageToolbarComponent.new) do |toolbar| %>
    <% toolbar.with_trailing do %>
      <%= render Core::UI::TabsComponent.new(label: t(".views"), items: [
            [t(".upcoming"), planner_events_path, @when == :upcoming],
            [t(".past"), planner_events_path(when: "past"), @when == :past]
          ]) %>
    <% end %>
  <% end %>
  <% if @events.empty? %>
    <p><%= (@when == :past) ? t(".none_past") : t(".none_upcoming") %></p>
  <% else %>
    <%# Scaffolding until the calendar's agenda list replaces it: plain table markup %>
    <table class="w-full text-left">
      <caption class="sr-only"><%= (@when == :past) ? t(".caption_past") : t(".caption_upcoming") %></caption>
      <thead>
        <tr>
          <th scope="col" class="py-2 pe-2"><%= t(".when") %></th>
          <th scope="col" class="py-2"><%= Planner::Event.human_attribute_name(:title) %></th>
        </tr>
      </thead>
      <tbody>
        <% @events.each do |event| %>
          <tr class="border-t border-base-300">
            <td class="py-2 pe-2">
              <%= format_date(event.day) %><br>
              <% if event.starts_at %>
                <%= format_time(event.starts_at, zone: event.time_zone) %>&ndash;<%= format_time(event.ends_at, zone: event.time_zone) %>
              <% else %>
                <%= t(".all_day") %>
              <% end %>
            </td>
            <td class="py-2 break-words">
              <% if event.done? %>
                <s class="opacity-70"><%= event.title %></s><span class="sr-only"> <%= t(".done") %></span>
              <% else %>
                <%= event.title %>
              <% end %>
            </td>
          </tr>
        <% end %>
      </tbody>
    </table>
    <%= render Core::UI::PaginationComponent.new(pagy: @pagy, label: t(".pages")) %>
  <% end %>
</div>
```

- The `TabsComponent` and `PageToolbarComponent` are from chapter 2. The tabs are links, so each view has an address of its own and the back button works.
- The table is plain markup with a caption for screen readers and `scope="col"` on the headings. It is scaffolding: chapter 6 builds the calendar and an agenda list that replaces it.
- A time always comes with its event's zone (`zone: event.time_zone`), so the day and the time on one row always agree, whatever zone the viewer is in.
- A done event shows its title struck through, a little paler, and has the word "Done" for screen readers. The state is never shown by color or style alone. Nothing marks an event done yet, because the checkbox comes in step 5.
- The page asks for no associations, so strict loading has nothing to complain about.

The texts. Add this to `config/locales/planner/en.yml`, inside the `en:` key, next to `activerecord:`:

```yaml
planner:
  events:
    index:
      all_day: All day
      caption_past: Past events, latest first
      caption_upcoming: Upcoming events, earliest first
      done: Done
      none_past: No past events.
      none_upcoming: No upcoming events.
      pages: Pages of events
      past: Past
      title: Events
      upcoming: Upcoming
      views: Choose which events to list
      when: When
  nav:
    events: Events
```

Copy the Italian twins from `it.yml`.

Now the navigation entry. The planner's manifest, from chapter 4, gets its first entry:

```ruby
# app/models/planner/manifest.rb
# Previews and setup steps arrive with the features that build them
Planner::Manifest = Core::ModuleManifest.new(
  name: "planner",
  navigation: [Core::NavItem.new(label_key: "planner.nav.events", route: :planner_events_path, icon: :calendar)]
)
```

The scanner of chapter 4 finds the key in `label_key:`.

Run `bundle exec i18n-tasks normalize` and `bin/rails test`. Everything passes.

Start the server, sign in as `demo-user@example.com` and open Events in the sidebar. The list is empty: "No upcoming events." Step 8 adds demo data. Until then you can add an event in the console, with `bin/rails console`:

```ruby
Planner::Event.create!(user: User.find_by!(email_address: "demo-user@example.com"), title: "Dentist", day: Date.current + 2, start_time: "09:30")
```

Reload the page: the event is listed with its day and its time, 09:30 to 10:00. Click Past: nothing there.

Optionally, run `bin/ci`. It passes.

Commit: `List events with pagination`.

## 5. Create, show, edit and delete

Now the pages that change events. The user can create an event, open its page, edit it, delete it, and tick the done checkbox of the events that track done.

We will also implement the following rules:

- Another user's event does not exist for you. Every action finds its event through `owned_by(Current.user)`, so someone else's id answers 404 and changes nothing.
- The request never chooses the owner, the state, the zone or `done_at`. The permitted parameters are the title, notes, day, the two times and `tracks_done`.
- Deleting is permanent for now. Chapter 9 turns it into moving to the trash.
- An event shows a done checkbox in the list only if its `tracks_done` is on, a "Show a done checkbox" option in the form. Ticking it saves at once, through a route of its own.

Tests first. Copy the whole [`test/controllers/planner/events_controller_test.rb`](../files/05-entities-and-events/test/controllers/planner/events_controller_test.rb) again, now with the examples for showing, creating, editing, other users' events and ticking.

The one that matters most is this:

```ruby
# test/controllers/planner/events_controller_test.rb (someone else's event)
describe "someone else's event" do
  before { sign_in_as admin }

  let(:foreign) { planner_items(:other_users_event) }

  it "is not found to edit, update, delete or tick" do
    get edit_planner_event_path(foreign)
    assert_response :not_found
    patch planner_event_path(foreign), params: {planner_event: {title: "Mine now"}}
    assert_response :not_found
    patch planner_event_completion_path(foreign), params: {done: "1"}
    assert_response :not_found
    assert_no_difference "Planner::Event.count" do
      delete planner_event_path(foreign)
    end
    assert_response :not_found
    assert_equal "Someone else's secret", foreign.reload.title
  end
end
```

Another test tries to choose the owner, the state, the zone and `done_at` in the request, and checks that none of it works:

```ruby
# test/controllers/planner/events_controller_test.rb (the permitted parameters)
it "never lets the request choose the owner, the state or the zone" do
  post planner_events_path, params: event_params.deep_merge(planner_event: {user_id: users(:other_admin).id, state: "cancelled", time_zone: "Asia/Tokyo", done_at: "2026-01-01"})
  event = Planner::Event.order(:id).last
  assert_equal [admin.id, "active", nil, nil], [event.user_id, event.state, event.time_zone, event.done_at]
end
```

Then the system tests, [`test/system/planner/events_test.rb`](../files/05-entities-and-events/test/system/planner/events_test.rb), the tests of the checkbox component: [`checkbox_component_test.rb`](../files/05-entities-and-events/test/components/core/ui/checkbox_component_test.rb) and its preview: [`test/components/previews/core/ui/checkbox_component_preview.rb`](../files/05-entities-and-events/test/components/previews/core/ui/checkbox_component_preview.rb).

The system tests drive a real browser: they create an event, check that the day field writes its date in the user's format, check that the end time follows the start, tick done with the keyboard, delete after a confirmation, check the error summary, run the accessibility checks in both themes on every page, and check the pages at 320 pixels. Copy all of them and run `bin/rails test`: it fails.

The routes. Replace the planner's block in `config/routes.rb`:

```ruby
# config/routes.rb (the planner block)
namespace :planner do
  resources :events do
    resource :completion, only: :update
  end
end
```

`resource :completion` is a singular resource nested in an event: `PATCH /planner/events/:event_id/completion`, handled by `Planner::CompletionsController#update`. Ticking and unticking are one action on one thing, the event's completion, and not a custom `done` action on the events controller.

The events controller grows to all the actions:

```ruby
# app/controllers/planner/events_controller.rb
class Planner::EventsController < ApplicationController
  include Pagy::Method

  PAGE_SIZE = 25

  before_action :set_event, only: %i[show edit update destroy]

  def index
    @when = (params[:when] == "past") ? :past : :upcoming
    @pagy, @events = pagy(:offset, listing, limit: PAGE_SIZE)
  end

  def show
  end

  def new
    @event = Planner::Event.new(day: Date.current)
  end

  def create
    @event = Planner::Event.new(event_params.merge(user: Current.user))
    if @event.save
      redirect_to planner_events_path, notice: t(".created")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @event.update(event_params)
      redirect_to planner_events_path, notice: t(".updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  # Permanent until the trash exists
  def destroy
    @event.destroy!
    redirect_to planner_events_path, notice: t(".deleted"), status: :see_other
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

  # Both orders walk index_planner_items_on_day, forwards or backwards
  def listing
    if @when == :past
      events.where(day: ...Date.current).order(day: :desc, starts_at: :desc)
    else
      events.where(day: Date.current..).order(:day, :starts_at)
    end
  end
end
```

- `set_event` finds the event through `events`, so another user's id raises `ActiveRecord::RecordNotFound`, which Rails answers with a 404.
- `create` takes the owner from the session, `Current.user`, and merges it after the permitted parameters.
- A rejected form renders the page again with status 422 (`:unprocessable_content`). Turbo needs it to show the page again, and the typed values stay in the form.
- `destroy` answers `303 See Other`, so the browser follows the redirect with a GET.
- `params.expect` is the Rails 8 way to permit parameters. It answers 400 when the `planner_event` key is missing and not an exception.

The completion:

```ruby
# app/controllers/planner/completions_controller.rb
class Planner::CompletionsController < ApplicationController
  def update
    event = Planner::Event.owned_by(Current.user).find(params[:event_id])
    if event.tracks_done?
      event.mark_done(params[:done] == "1")
      event.save!
      flash[:notice] = event.done? ? t(".done", title: event.title) : t(".not_done", title: event.title)
    end
    redirect_back_or_to planner_events_path, status: :see_other
  end
end
```

- An event that does not track done is left alone, even if a crafted request tries to tick it.
- The flash message is rendered by the `FlashComponent`, with `role="status"`, so a screen reader announces "Marked done: Pay the rent" when the page changes.
- `redirect_back_or_to` returns to the page the tick came from, the list on its page or the event's own page.

Two small pieces of JavaScript. The first submits a form when a checkbox changes, so that ticking needs no button:

```javascript
// app/javascript/controllers/auto_submit_controller.js
import { Controller } from "@hotwired/stimulus"

// A form whose only control is a checkbox saves as soon as it changes
export default class extends Controller {
  submit() {
    this.element.requestSubmit()
  }
}
```

The second fills the end time of the form. The user types a start, and the end follows, 30 minutes later, until the user types an end of their own:

```javascript
// app/javascript/controllers/time_offset_controller.js
import { Controller } from "@hotwired/stimulus"

// Keeps a "to" time a fixed number of minutes after a "from" time until the person types their own
export default class extends Controller {
  static targets = ["source", "target"]
  static values = { minutes: { type: Number, default: 30 } }

  connect() {
    this.edited = this.targetTarget.value !== ""
  }

  markEdited() {
    this.edited = true
  }

  fill() {
    if (this.edited) return

    const [hours, minutes] = this.sourceTarget.value.split(":").map(Number)
    const total = hours * 60 + minutes + this.minutesValue
    if (Number.isNaN(total)) return void (this.targetTarget.value = "")

    // The suggestion stops at the end of the day; from 23:59 there is nothing left to suggest
    const last = 24 * 60 - 1
    this.targetTarget.value =
      hours * 60 + minutes >= last ? "" : this.clock(Math.min(total, last))
  }

  clock(total) {
    const pad = (number) => String(number).padStart(2, "0")
    return `${pad(Math.floor(total / 60))}:${pad(total % 60)}`
  }
}
```

- Stimulus loads every file in `app/javascript/controllers` by its name: `time_offset_controller.js` is the `time-offset` controller.
- `connect` treats an end that already has a value as typed by the user, so editing an event never overwrites its end.
- Clearing the start clears the suggestion (`NaN`), and a start at 23:59 or later suggests nothing, like the model's default end.
- The form passes the duration in as the `minutes` value, so the server and the browser use the same 30.

The checkbox component:

```ruby
# app/components/core/ui/checkbox_component.rb
# A checkbox with no visible label of its own (a row's "done" box); the name comes from aria-label. Round: a circle that fills
# with a check says "done", where a square box looks like a selection (the rows also have a Select button).
class Core::UI::CheckboxComponent < ApplicationComponent
  def initialize(name:, checked:, label:, **html_options)
    @name = name
    @checked = checked
    @label = label
    @html_options = html_options
  end

  def call
    tag.input(type: :checkbox, name: @name, value: 1, checked: @checked, "aria-label": @label, class: "checkbox rounded-full", **@html_options)
  end
end
```

The checkbox has no visible label, because the row's title is next to it. Its accessible name is "Done: " and the title, the same whether it is ticked or not: a name that changed with the state would be read twice.

The form, shared by the new and edit pages:

```erb
<%# app/views/planner/events/_form.html.erb %>
<%# time-offset: typing a start fills the end 30 minutes later until the end is typed by hand %>
<%= form_with model: event, id: "event-form", data: {controller: "time-offset", time_offset_minutes_value: Planner::Event::DEFAULT_DURATION.in_minutes.to_i} do |form| %>
  <%= render Core::UI::ErrorSummaryComponent.new(record: event) %>
  <%= render Core::UI::FieldComponent.new(form:, attribute: :title, label: Planner::Event.human_attribute_name(:title), required: true, autocomplete: "off") %>
  <%= render Core::UI::DateFieldComponent.new(form:, attribute: :day, label: Planner::Event.human_attribute_name(:day), required: true) %>
  <%= render Core::UI::FieldComponent.new(form:, attribute: :start_time, label: Planner::Event.human_attribute_name(:start_time), as: :time_field, hint: t(".times_hint"), data: {time_offset_target: "source", action: "input->time-offset#fill change->time-offset#fill"}) %>
  <%= render Core::UI::FieldComponent.new(form:, attribute: :end_time, label: Planner::Event.human_attribute_name(:end_time), as: :time_field, data: {time_offset_target: "target", action: "input->time-offset#markEdited"}) %>
  <%= render Core::UI::FieldComponent.new(form:, attribute: :notes, label: Planner::Event.human_attribute_name(:notes), as: :text_area, rows: 4) %>
  <%= render Core::UI::FieldComponent.new(form:, attribute: :tracks_done, label: Planner::Event.human_attribute_name(:tracks_done), as: :check_box) %>
<% end %>
```

- The day is a `DateFieldComponent` from step 7 of chapter 4: it writes the date in the user's format above the field, which the browser's own date input cannot show.
- `form_with model: event` is enough: the model is `Planner::Event`, so its route key is already `planner_events`. `[:planner, event]` would give `planner_planner_events_path`.
- The form has an id, and the submit button sits outside of it, in `FormActionsComponent`, with the `form` attribute pointing at that id, as in chapter 3.
- `FieldComponent` and `ErrorSummaryComponent` are from chapter 2. The check box branch of `FieldComponent` puts the label beside the box. The error summary takes focus on a rejected submit, and its links go to the fields.
- The hint under the start time tells the user that leaving both times empty makes an all-day event.
- Rails' check box sends a hidden `0` and a `1` when ticked, which is what `tracks_done` accepts.

The new page:

```erb
<%# app/views/planner/events/new.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full max-w-md">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title"), back_href: planner_events_path, back_label: t("planner.events.back")) %>
  <%= render "form", event: @event %>
  <%= render(Core::UI::FormActionsComponent.new) do |actions| %>
    <% actions.with_primary do %>
      <%= render(Core::UI::ButtonComponent.new(type: :submit, form: "event-form")) { t("planner.events.form.submit") } %>
    <% end %>
  <% end %>
</div>
```

The edit page adds the delete button, which opens a confirmation in a modal dialog:

```erb
<%# app/views/planner/events/edit.html.erb %>
<% content_for :title, t(".title", title: @event.title_was) %>
<div class="w-full max-w-md">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title", title: @event.title_was), back_href: planner_event_path(@event), back_label: t("planner.events.back_to_event")) %>
  <%= render "form", event: @event %>
  <%= render(Core::UI::FormActionsComponent.new) do |actions| %>
    <% actions.with_primary do %>
      <%= render(Core::UI::ButtonComponent.new(type: :submit, form: "event-form")) { t("planner.events.form.submit") } %>
    <% end %>
    <% actions.with_danger do %>
      <%= render(Core::UI::ModalComponent.new(id: "delete-event", title: t(".delete_title"), trigger: t(".delete"), trigger_variant: :danger)) do %>
        <p class="mb-4"><%= t(".delete_warning", title: @event.title_was) %></p>
        <%= form_with url: planner_event_path(@event), method: :delete do %>
          <%= render(Core::UI::ButtonComponent.new(type: :submit, variant: :danger)) { t(".delete_confirm") } %>
        <% end %>
      <% end %>
    <% end %>
  <% end %>
</div>
```

`title_was` is the title that is saved, not the one the user just typed. If an update fails, the heading and the page title must not turn into the rejected text. The `FormActionsComponent` keeps the dangerous action at the opposite end of the line from the main one, and the modal asks for the confirmation.

The page that shows an event:

```erb
<%# app/views/planner/events/show.html.erb %>
<% content_for :title, @event.title %>
<div class="w-full max-w-2xl">
  <%= render Core::UI::PageHeaderComponent.new(title: @event.title, back_href: planner_events_path, back_label: t("planner.events.back")) %>
  <dl class="grid gap-x-6 gap-y-4 sm:grid-cols-[8rem_1fr]">
    <dt class="font-semibold"><%= t(".when") %></dt>
    <dd>
      <%= format_date(@event.day) %>
      <% if @event.starts_at %>
        <br><%= format_time(@event.starts_at, zone: @event.time_zone) %>&ndash;<%= format_time(@event.ends_at, zone: @event.time_zone) %>
      <% else %>
        <br><%= t("planner.events.index.all_day") %>
      <% end %>
    </dd>
    <% if @event.tracks_done? %>
      <dt class="font-semibold"><%= t(".done") %></dt>
      <dd class="flex items-center gap-2">
        <%= form_with url: planner_event_completion_path(@event), method: :patch, data: {controller: "auto-submit"} do %>
          <%= render Core::UI::CheckboxComponent.new(name: "done", checked: @event.done?, label: t("planner.events.index.done_label", title: @event.title), id: "done_event_#{@event.id}", data: {action: "auto-submit#submit"}) %>
        <% end %>
        <% if @event.done? %><span><%= t(".done_at_html", time: format_datetime(@event.done_at)) %></span><% end %>
      </dd>
    <% end %>
    <% if @event.notes.present? %>
      <dt class="font-semibold"><%= t(".notes") %></dt>
      <dd class="whitespace-pre-line wrap-anywhere"><%= @event.notes %></dd>
    <% end %>
  </dl>
  <div class="mt-8 flex flex-wrap gap-2">
    <%= render(Core::UI::ButtonComponent.new(href: edit_planner_event_path(@event))) { t(".edit") } %>
  </div>
</div>
```

- A description list (`dl`) pairs each label with its value, which is how assistive technology reads "When: ..., Notes: ...".
- Notes keep the user's line breaks (`whitespace-pre-line`) and long words wrap (`wrap-anywhere`). The text is escaped by ERB as always, so notes cannot inject markup.
- When the event is done, the moment appears in the user's date and time format: `format_datetime`, from chapter 4.

The list gets the new button, the done column, and links to the event and to its edit page. Replace `app/views/planner/events/index.html.erb`:

```erb
<%# app/views/planner/events/index.html.erb %>
<% content_for :title, t(".title") %>
<%# A tick saves and redirects here: morphing keeps focus on the checkbox %>
<% turbo_refreshes_with method: :morph, scroll: :preserve %>
<div class="w-full">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
  <%= render(Core::UI::PageToolbarComponent.new) do |toolbar| %>
    <% toolbar.with_leading do %>
      <%= render(Core::UI::ButtonComponent.new(href: new_planner_event_path)) { t(".new") } %>
    <% end %>
    <% toolbar.with_trailing do %>
      <%= render Core::UI::TabsComponent.new(label: t(".views"), items: [
            [t(".upcoming"), planner_events_path, @when == :upcoming],
            [t(".past"), planner_events_path(when: "past"), @when == :past]
          ]) %>
    <% end %>
  <% end %>
  <% if @events.empty? %>
    <p><%= (@when == :past) ? t(".none_past") : t(".none_upcoming") %></p>
  <% else %>
    <%# Scaffolding until the calendar's agenda list replaces it: plain table markup %>
    <table class="w-full text-left">
      <caption class="sr-only"><%= (@when == :past) ? t(".caption_past") : t(".caption_upcoming") %></caption>
      <thead>
        <tr>
          <th scope="col" class="py-2 pe-2"><%= t(".when") %></th>
          <th scope="col" class="py-2 pe-2"><%= t(".done") %></th>
          <th scope="col" class="py-2"><%= Planner::Event.human_attribute_name(:title) %></th>
        </tr>
      </thead>
      <tbody>
        <% @events.each do |event| %>
          <tr class="border-t border-base-300">
            <td class="py-2 pe-2">
              <%= format_date(event.day) %><br>
              <% if event.starts_at %>
                <%= format_time(event.starts_at, zone: event.time_zone) %>&ndash;<%= format_time(event.ends_at, zone: event.time_zone) %>
              <% else %>
                <%= t(".all_day") %>
              <% end %>
            </td>
            <td class="py-2 pe-2">
              <% if event.tracks_done? %>
                <%= form_with url: planner_event_completion_path(event), method: :patch, data: {controller: "auto-submit"} do %>
                  <%= render Core::UI::CheckboxComponent.new(name: "done", checked: event.done?, label: t(".done_label", title: event.title), id: "done_event_#{event.id}", data: {action: "auto-submit#submit"}) %>
                <% end %>
              <% end %>
            </td>
            <td class="py-2 break-words">
              <%= render(Core::UI::LinkComponent.new(href: planner_event_path(event))) do %>
                <% if event.done? %><s class="opacity-70"><%= event.title %></s><span class="sr-only"> <%= t(".done") %></span><% else %><%= event.title %><% end %>
              <% end %>
              <br>
              <%= render(Core::UI::LinkComponent.new(href: edit_planner_event_path(event))) do %><%= t(".edit") %><span class="sr-only"> <%= event.title %></span><% end %>
            </td>
          </tr>
        <% end %>
      </tbody>
    </table>
    <%= render Core::UI::PaginationComponent.new(pagy: @pagy, label: t(".pages")) %>
  <% end %>
</div>
```

- The table has three columns: when, done, and the title with its Edit link below. More columns overflow a 320-pixel screen.
- The Edit link's text is "Edit" and, for screen readers, the title (`sr-only`), so a list of links reads "Edit Dentist", "Edit Team lunch" and not "Edit, Edit".
- `turbo_refreshes_with method: :morph, scroll: :preserve` makes Turbo update the page in place when it is refreshed. After a tick, the server redirects to the same list, Turbo morphs the new page into the old one, and the checkbox that has focus is the same element before and after, so focus stays on it and the page does not jump. Without it, Turbo replaces the page, focus drops to the body and the scroll position is lost after every tick. The checkbox has an `id` of its own for the same reason: morphing matches elements by id. [Turbo's handbook](https://turbo.hotwired.dev/handbook/page_refreshes) explains page refreshes.

The texts. Merge these keys into the `planner:` key of `config/locales/planner/en.yml`. The `index:` key already exists and gets three more keys:

```yaml
planner:
  completions:
    update:
      done: "Marked done: %{title}"
      not_done: "Marked not done: %{title}"
  events:
    back: Back to events
    back_to_event: Back to the event
    create:
      created: Event created.
    destroy:
      deleted: Event deleted.
    edit:
      delete: Delete event
      delete_confirm: Delete event
      delete_title: Delete this event?
      delete_warning: "\u201C%{title}\u201D will be deleted for good."
      title: "Edit event: %{title}"
    form:
      submit: Save event
      times_hint: Leave both times empty for an all-day event.
    index:
      done_label: "Done: %{title}"
      edit: Edit
      new: New event
    new:
      title: New event
    show:
      done: Done
      done_at_html: Done at %{time}
      edit: Edit event
      notes: Notes
      when: When
    update:
      updated: Event updated.
```

The `\u201C` and `\u201D` in `delete_warning` are the curly quotes that the [finished file](../files/05-entities-and-events/config/locales/planner/en.yml) has as plain characters, and `i18n-tasks normalize` writes them that way too.

Copy the Italian twins, run `bundle exec i18n-tasks normalize`, and `bin/rails test` and `bin/rails test:system`.

To see that the scoping test guards something, change `set_event` in the events controller to `@event = Planner::Event.find(params[:id])` and run the controller test. The examples about someone else's event fail. Put the line back.

Start the server. As a user, create an all-day event and a timed one. Type a start time and watch the end fill in. Make an end earlier than the start and read the error summary. Create an event with the "Show a done checkbox" option, tick it in the list with the keyboard, and open it.

Optionally, run `bin/ci`. It passes.

Commit: `Create, show, edit and delete events`.

## 6. The tabs in a helper

The list builds the array of tabs inside the template: for each tab a label, an address and whether it is the current one. A template should show data and not assemble it.

Move the array to a helper. The `app/helpers/planner/` directory does not exist yet; create it:

```bash
mkdir -p app/helpers/planner
```

```ruby
# app/helpers/planner/events_helper.rb
module Planner::EventsHelper
  # The choice of events to list, as the tabs component wants it: [label, href, current?]
  def event_views
    [
      [t("planner.events.index.upcoming"), planner_events_path, @when == :upcoming],
      [t("planner.events.index.past"), planner_events_path(when: "past"), @when == :past]
    ]
  end
end
```

In `app/views/planner/events/index.html.erb`, replace the four lines of the array with the helper:

```erb
<%# app/views/planner/events/index.html.erb (the tabs) %>
<%= render Core::UI::TabsComponent.new(label: t(".views"), items: event_views) %>
```

The helper uses the full key, `planner.events.index.upcoming`, because the relative `.upcoming` works only in the template. There is no new test. The tests of step 4 and 5 already check the tabs, and a refactoring is correct if they still pass.

Run `bin/rails test` and `bin/rails test:system`.

Optionally, run `bin/ci`. It passes.

Commit: `Keep the list's tabs out of the template`.

## 7. Two gaps

The chapter works, and it still has two gaps that a review of the code found. Each one gets a test first.

**The entity outlives its event.** The database cascades from the entity to the record: delete an entity and the event goes with it. Deleting an event does not go the other way, so `destroy` leaves an entity with no record, which is the stray that the integrity test looks for.

Add an example to `test/models/core/entity_test.rb`, at the end. It is the one you left out in step 2:

```ruby
# test/models/core/entity_test.rb (the last example)
it "goes when its record is destroyed, so no entity is left without a record" do
  event = new_event.tap(&:save!)
  assert_difference "Core::Entity.count", -1 do
    event.destroy!
  end
  _(Core::Entity.where(id: event.id)).must_be_empty
end
```

Run it. It fails: the entity count does not change. Add one line to the concern, after `before_validation`:

```ruby
# app/models/core/entity_record.rb (inside the included block)
# The cascade runs from the entity to the record, not back: a record that goes takes its entity along
after_destroy { Core::Entity.where(id:).delete_all }
```

`delete_all` is a single `DELETE`, which needs no loading of the entity, and strict loading stays quiet. The test passes.

**A `tracks_done` of 2.** The check box can only send 0 or 1, but a request can send anything, and `tracks_done` is a permitted parameter. The value 2 reaches the database, which refuses it with `chk_planner_items_tracks_done`, and the user sees a server error. The database check is the last line of defense, not the first.

Add the example you left out in step 3, a new block in `test/models/planner/event_test.rb`, after `describe "timed events"`:

```ruby
# test/models/planner/event_test.rb (a new block)
describe "tracks_done" do
  it "is 0 or 1, never another number (the database check is not the first line of defense)" do
    [2, -1, 5].each do |value|
      event = Planner::Event.new(user:, title: "Rent", day: Date.new(2026, 10, 7), tracks_done: value)
      _(event).wont_be :valid?
      _(event.errors[:tracks_done]).wont_be :empty?
    end
  end
end
```

Run it. It fails. Add the validation to `Planner::Item`, after the `day` validation:

```ruby
# app/models/planner/item.rb (after validates :day)
validates :tracks_done, inclusion: {in: [0, 1]}
```

Run `bin/rails test`.

Optionally, run `bin/ci`. It passes.

Commit: `Remove the entity with its record and refuse a tracks_done that is not 0 or 1`.

## 8. Demo events

A new development database should show something. Add events for the demo user, to `db/seeds.rb` after the demo users:

```ruby
# db/seeds.rb (after the demo users)
demo_user = User.find_by!(email_address: "demo-user@example.com")
# The demo records are made again on every run, so their dates stay around today. Anything else the demo user made goes too.
Planner::Event.owned_by(demo_user).destroy_all

# A few events around today so the list has something to show
[
  {title: "Dentist", days: 2, times: %w[09:30 10:15]},
  {title: "Team lunch", days: 5, times: %w[12:30 14:00]},
  {title: "Pay the rent", days: 9, tracks_done: true},
  {title: "Rent paid last month", days: -20, tracks_done: true, done: true}
].each do |attrs|
  Planner::Event.create!(user: demo_user, title: attrs[:title]) do |event|
    event.assign_attributes(day: Date.current + attrs[:days], tracks_done: attrs.fetch(:tracks_done, 0))
    event.start_time, event.end_time = attrs[:times] if attrs[:times]
    event.mark_done(true) if attrs[:done]
  end
end
```

- The days are relative to today. The seeds delete the demo user's events and make them again on every run, so running `bin/rails db:seed` once in a while moves them back around today. The seeds still leave the same number of records, as chapter 1's test requires.
- The seeds delete only the demo user's events. The other users, and the admin's records, are not touched. Anything you add as `demo-user@example.com` is deleted by the next run.
- `destroy_all` runs the callbacks of every event, so the `after_destroy` of step 7 removes the entities too. `delete_all` would leave them behind.
- `mark_done` comes after `tracks_done`, because it does nothing for an event that does not track done.
- The seeds run only in development, as the guard at the top of the file says.

Add two examples to `test/seeds_test.rb`:

```ruby
# test/seeds_test.rb (two new examples)
it "puts the demo events around the day it runs, however long ago the data was made" do
  load_seed_as_development
  travel_to 10.days.from_now do
    load_seed_as_development
    demo = User.find_by!(email_address: "demo-user@example.com")
    _(Planner::Event.owned_by(demo).find_by!(title: "Dentist").day).must_equal Date.current + 2
  end
end

it "creates demo events for the demo user only, one set however often it runs" do
  load_seed_as_development
  load_seed_as_development
  demo = User.find_by!(email_address: "demo-user@example.com")
  _(Planner::Event.owned_by(demo).count).must_equal 4
  _(Planner::Event.owned_by(demo).where.not(starts_at: nil)).wont_be_empty
  _(Planner::Event.owned_by(demo).where(tracks_done: true)).wont_be_empty
  _(Planner::Event.where.not(user: demo).count).must_equal Planner::Event.where(user_id: users(:admin).id).count + Planner::Event.where(user_id: users(:other_admin).id).count
end
```

Run `bin/rails test`, then `bin/rails db:seed` twice and open the list as `demo-user@example.com`: three upcoming events, one past.

Optionally, run `bin/ci`. It passes.

Commit: `Seed demo events`.

## 9. Final checks

Run `bin/ci`.

The checks below create events and change the time zone of the demo user. They give the same results from a development database in its seeded state, so it is a good idea to reset it first. Stop the server if it is running: the reset replaces the database file, and a running server keeps using the old one. The reset deletes every record, so skip it if you want to keep your data, and expect that some checks need adjusting.

```bash
bin/rails db:reset
```

Start the server again, then do what the tests cannot:

- Sign in as `demo-user@example.com` and open Events. Three events are upcoming; Past shows one, struck through, with its checkbox ticked.
- Tick "Pay the rent" with the keyboard: Tab to its checkbox and press Space. The row is struck through, the message "Marked done: Pay the rent" appears, and focus stays on the checkbox. Press Space again to untick it.
- Create a timed event. Type the start and watch the end follow 30 minutes later. Type an end of your own, change the start, and check that the end stays.
- Enter an end before the start and save. The error summary takes focus, and its link goes to the field.
- Open an event, edit it, press Delete event and then Escape in the confirmation. Focus returns to the Delete event button. Press the button again and confirm: the event is gone.
- Open the page of one of your events, copy its address, sign out, sign in as `demo-admin@example.com` and open the address. You get a not-found page, not another user's event.
- In Preferences, change your time zone to a distant one and open the list: an existing event still shows the time it was created with, in its own zone.
- Create enough events to get a second page, and move between pages with the keyboard. The console does it in one line: `26.times { |i| Planner::Event.create!(user: User.find_by!(email_address: "demo-user@example.com"), title: "Bulk #{i}", day: Date.current + 10 + i) }`. The current page is underlined.
- Narrow the window to a phone's width: the table fits, and so do the forms and the pagination.
- Open the browser's console on every page: no Content Security Policy errors.

Those checks created events and changed a preference. Reset the development database again if you want the next chapter to start from the seeded state. Stop the server first, and start it again when you need it:

```bash
bin/rails db:reset
```

## Checkpoint

Where you are: [`files/05-entities-and-events/`](../files/05-entities-and-events/) holds the 45 files of this chapter.

`bin/ci` passes. Every event has an entity that shares its id, and the database refuses an event on someone else's entity. A user lists, creates, shows, edits and deletes their own events, in their own formats, with times that keep the zone they were typed in.

Next: [Chapter 6](06-calendar.md) adds the calendar: the month, week and day views, and the agenda that replaces the table.
