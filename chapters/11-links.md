# 11 - Links

An event, a task and a todo often belong together: the dentist appointment, the task of calling the insurance, the todo of finding the old X-rays. Until now the application keeps them apart.

This chapter lets a user link any two of their records. A link has no direction, no data and no behavior: it says that two things go together. It can be made from the page or the dialog of either record, from a selection of two records, or by creating a new record that is linked to the one on screen. Links show on the record, and their number shows on every entry of the calendar, the agenda, the schedule and the todo list.

Core owns everything about links. A module only declares which of its records can be linked, and Core does the rest.

## What you will have at the end

- A `core_links` table, a link being two entities of one user, with the rules in the database and not only in the model, and `Core::Link`.
- `Core::LinkableKind`, a new part of the module manifest, and the three Planner kinds (event, task, todo) declared in it. A record answers one small question for the Links pages, `for_links`, with a `Core::LinkedEntityFacts` that holds its kind, label, status and day.
- `Core::LinkIndex`, which reads the links of any number of records in three queries.
- `LinksController` and a picker that searches the records of one kind by title.
- A Links section on the page and in the dialog of every item: the linked records, with show, change and remove, the picker, and a status line that says what has just been done.
- A selection of up to two records, kept in the session, with a bar at the top of every page, a "Link to selected" button and a "Link these two" button.
- "New linked" buttons, which open the normal new form with the source's title and save the new record and its link together.
- The number of links as a chip in the status strip of every entry, and a pin button at the end of the strip of the entries that have room, which selects the record. An entry narrower than 26rem has no pin: the statuses keep the room.
- A "Show in" button and link that lead to the page and the view that hold a record, and a selection bar whose titles open the record in its dialog.
- Tests for all of it, including accessibility checks in both themes and checks at 320 pixels.

## The files for this chapter

Every file this chapter adds or changes is in [`files/11-links/`](../files/11-links/), at the same path it has in the application: 85 files. The text shows the parts that teach something and links the locale files and most tests. When in doubt, compare your file with the copy there.

The migration file name in the directory carries the timestamp of the original application. Yours will have the timestamp of the day you generate it.

Many files grow over two or more steps: the locale files, the links controller, the links helper, the Links section component and the tests that cover them. The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter. Where a test file in `files/` has examples for a later step, the text says which ones to leave out for now and in which step they come back.

The Italian texts: the first time a step adds texts, copy their Italian twins from [`core/it.yml`](../files/11-links/config/locales/core/it.yml) (or [`planner/it.yml`](../files/11-links/config/locales/planner/it.yml), where the step says so) into your own file, and run `bundle exec i18n-tasks normalize`.

The twins have the same names as the English keys.

## Decisions of this chapter

- A link joins two entities of the same user, so it works for any record that has an entity, not only for items. It has no direction, no data and no limit per record. Two records of the same kind can be linked. It is stored once, with the lower id first, which makes the pair unique whichever way round it was made.
- The rules are in the database. Two composite foreign keys, `(first_entity_id, user_id)` and `(second_entity_id, user_id)`, refuse an end that belongs to someone else, and cascade, so purging a record or deleting a user takes the links with it and no callback is needed. A check constraint refuses an unordered pair, which also refuses a link to itself, and a unique index refuses a duplicate. The model checks the same things first, to give a message, and never raises for a mistake a user can make.
- Removing a link is immediate, with no confirmation and no trash: nothing is lost but the link, and making it again takes seconds. A link to a record that is in the trash cannot be made, but one that exists survives the trashing: the Links section lists it last, struck through and in words ("in the trash"), with a way to the trash, and restoring the record brings it back unchanged. Purging removes it.
- Core never names a module's class. A module declares its linkable kinds in its manifest, and a key that arrives from a request is looked up in that registry, never turned into a class.
- Every entity id that arrives in a request, the record's, the other end's, a link's, the selection's, the source of a new linked record, is looked up through the current user. Anyone else's is a 404 and creates nothing.
- The picker chooses the kind with the tabs of chapter 2, which are plain links: the state is in the address, and the back button works. The search is by title, so every kind's records have a `title`.
- The mutations answer with Turbo Streams that draw the Links section again, so the page and the dialog behave alike. They also refresh the page behind, whose link counts and selection bar may have changed, and hand focus to the section's heading. The section carries a status line with what was done, because the dialog hides the page's own notice.
- The selection is up to two records, kept in the session: nothing to store, and it lasts as long as the browser session cookie. A third is refused with a notice. A record that went to the trash or was purged is dropped from it whenever it is read. After "Link to selected" the selection stays, so one record can be linked to several; "Link these two" empties it.
- The number of links is a chip in the status strip, so it is on every entry of every view. The pin button that selects a record is only on the entries that have room: the agenda, the todo rows, the untimed strip of the schedule's day and its boxes of three rows or more, and only where the entry is at least 26rem wide. A box cut to the duration of its entry would clip the button, and a clipped button would still take the keyboard focus. Below 26rem the statuses come first: they are information, and the pin is a control that the record's own page also has. The week and the month have none.
- The kind words are `event`, `task` and `todo`, unique across modules: registering a duplicate raises. A link's status is a word or nothing: "Done", "Abandoned" or "Cancelled", and nothing for an active item.

---

## 1. The links table and `Core::Link`

A link is a row with the two entities it joins, the user they belong to and the time it was made. Everything else the chapter builds reads and writes these rows, so this step is the data and nothing more.

Start with the tests.

Copy [`test/db/core_links_constraints_test.rb`](../files/11-links/test/db/core_links_constraints_test.rb).

It inserts rows with `insert_all!`, which skips the model, so that only the database can say no: an unordered pair, a link to itself, an end that belongs to another user and a duplicate each raise their own error. It also checks the two cascades, the purge of an entity and the deletion of a user.

The tests need links to look at.

Copy [`test/fixtures/core/links.yml`](../files/11-links/test/fixtures/core/links.yml): four links of the admin (one between an event and a task, one between two tasks, one between an event and a todo, one to a task in the trash) and one of the other user. The pair is stored lower id first, and fixture ids come from the labels, so the file works out the order in a small ERB helper.

Copy [`test/models/core/link_test.rb`](../files/11-links/test/models/core/link_test.rb). Its last block, `describe "when two requests make the same link at once"`, simulates a race between two requests and is explained with the model below.

Three tests that exist already gain an example each.

In `test/integration/entities_integrity_test.rb`, at the end of the `describe`:

```ruby
# test/integration/entities_integrity_test.rb (new example)
it "has no link whose ends belong to another user than the link" do
  strays = Core::Link.joins("JOIN core_entities first ON first.id = core_links.first_entity_id JOIN core_entities second ON second.id = core_links.second_entity_id")
    .where("first.user_id <> core_links.user_id OR second.user_id <> core_links.user_id")
  _(strays.pluck(:id)).must_be_empty
end
```

In `test/jobs/core/purge_trash_job_test.rb`, before the example "does nothing the second time":

```ruby
# test/jobs/core/purge_trash_job_test.rb (new example)
it "takes the links of what it deletes, and leaves the other end alone" do
  expired = planner_items(:expired_event)
  other = planner_items(:holiday)
  Core::Link.connect(users(:admin), expired.id, other.id)
  kept_link = core_links(:dentist_and_pay_rent)
  Core::PurgeTrashJob.perform_now
  _(Core::Link.involving(expired.id)).must_be_empty
  _(Core::Link.exists?(kept_link.id)).must_equal true
  _(Planner::Item.exists?(other.id)).must_equal true
end
```

In `test/models/user_deletion_test.rb`, two lines before the deletion and two after:

```ruby
# test/models/user_deletion_test.rb (before the user is deleted)
Core::Link.connect(member, Planner::Todo.where(user_id: member.id).first.id, Planner::Event.where(user_id: member.id).first.id)
other_links = Core::Link.where.not(user_id: member.id).count
```

```ruby
# test/models/user_deletion_test.rb (after the user is deleted)
_(Core::Link.where(user_id: member.id).count).must_equal 0
_(Core::Link.where.not(user_id: member.id).count).must_equal other_links
```

The purge job needs no change: its `delete_all` of the entities already cascades. The same goes for deleting a user.

Run the new tests:

```bash
bin/rails test test/db/core_links_constraints_test.rb test/models/core/link_test.rb
```

They fail: there is no model and no table yet.

Generate the migration:

```bash
bin/rails generate migration CreateCoreLinks
```

Replace its contents:

```ruby
# db/migrate/20261010090000_create_core_links.rb
class CreateCoreLinks < ActiveRecord::Migration[8.1]
  def change
    # Two entities of one user, stored once with the lower id first. A link
    # has no data of its own.
    create_table :core_links do |t|
      t.integer :first_entity_id, null: false
      t.integer :second_entity_id, null: false
      t.integer :user_id, null: false
      t.datetime :created_at, null: false

      t.foreign_key :core_entities, column: [:first_entity_id, :user_id], primary_key: [:id, :user_id], on_delete: :cascade
      t.foreign_key :core_entities, column: [:second_entity_id, :user_id], primary_key: [:id, :user_id], on_delete: :cascade
      t.check_constraint "first_entity_id < second_entity_id", name: "chk_core_links_ordered"
    end
    add_index :core_links, [:first_entity_id, :second_entity_id], unique: true, name: "index_core_links_pair"
    add_index :core_links, :second_entity_id
  end
end
```

Each foreign key names two columns: the end, and the user the link belongs to. They point at the pair `(id, user_id)` of `core_entities`, which is unique since chapter 5. That is how the database knows that both ends belong to the user of the link, without a trigger. The unique index starts with the first end, so it also serves the queries that look for the links of an entity from the first side. The second index serves the other side.

Run `bin/rails db:migrate`, then `bin/rails db:rollback` and `bin/rails db:migrate` again. `db/schema.rb` must be the same as after the first migration.

Run `bin/rails standard:fix`: the generator leaves a file that the linter wants changed.

Now the model:

```ruby
# app/models/core/link.rb
# A link between two entities of one user.
#
# It has no direction and no data. It is stored once, with the lower id first,
# so the pair of ends is unique whichever way round it was made.
#
# The ends are optional associations because the composite foreign keys
# guarantee them, and a presence check would load them (strict loading).
class Core::Link < ApplicationRecord
  belongs_to :user
  belongs_to :first_entity, class_name: "Core::Entity", optional: true
  belongs_to :second_entity, class_name: "Core::Entity", optional: true

  before_validation :put_ends_in_order
  validate :ends_are_two_kept_entities_of_the_user

  scope :involving, ->(ids) { where(first_entity_id: ids).or(where(second_entity_id: ids)) }

  # The link between the two records, made if it is not there yet.
  #
  # `previously_new_record?` on the result tells which. When an end is missing,
  # in the trash, the same as the other or someone else's, the result is not
  # saved and its errors say why; nothing is raised.
  def self.connect(user, a_id, b_id)
    existing(user.id, a_id, b_id) || create(user:, first_entity_id: a_id, second_entity_id: b_id)
  rescue ActiveRecord::RecordNotUnique
    # Another request made it between the look and the write: a double click,
    # a second session or a script.
    existing(user.id, a_id, b_id)
  end

  def self.existing(user_id, a_id, b_id)
    first, second = [a_id.to_i, b_id.to_i].sort
    find_by(user_id:, first_entity_id: first, second_entity_id: second)
  end

  def other_id(entity_id) = (first_entity_id == entity_id) ? second_entity_id : first_entity_id

  # Replaces the end opposite `entity_id` with `to_id`.
  #
  # When the new pair is a link already, that link is returned and nothing
  # changes.
  def reconnect(entity_id, to_id)
    found = self.class.existing(user_id, entity_id, to_id)
    return found if found

    self.first_entity_id = entity_id
    self.second_entity_id = to_id.to_i
    save
    self
  rescue ActiveRecord::RecordNotUnique
    self.class.existing(user_id, entity_id, to_id)
  end

  private

  def put_ends_in_order
    return unless first_entity_id && second_entity_id

    self.first_entity_id, self.second_entity_id = [first_entity_id, second_entity_id].sort
  end

  # One query for both ends, with no association reads (strict loading).
  def ends_are_two_kept_entities_of_the_user
    return errors.add(:base, :self_link) if first_entity_id && first_entity_id == second_entity_id

    found = Core::Entity.kept.where(id: [first_entity_id, second_entity_id], user_id:).count
    errors.add(:base, :unavailable) unless found == 2
  end
end
```

The model checks what the database would refuse, to answer with a message instead of an exception: `connect` returns an unsaved link with errors when an end is missing, in the trash, the same as the other or someone else's. Both ends are checked with one `count`, which reads no association, because the application loads nothing lazily.

`connect` is the way in for the controllers of this chapter. It returns the link that exists when there is one, and `previously_new_record?` tells the caller which of the two happened. `reconnect` is what "Change" will use: it replaces one end of a link and keeps the other, and when the new pair exists already it hands back that link and changes nothing.

Looking first and writing after is not enough, because nothing stops two requests from looking at the same moment: a double click, two sessions of the same account, a scheduled job or an agent working on the same records. Both find nothing, both try to write, and the unique index lets one through and refuses the other with `ActiveRecord::RecordNotUnique`. Left alone, that is an error page for a request that did nothing wrong. So both methods rescue it and answer with the link that is there, which is what the request wanted. The last block of the test simulates the race: it replaces the method that looks for the link with one that finds nothing the first time it is called, and checks that `connect` and `reconnect` answer with the link the other request made, and that nothing is raised or duplicated.

The two messages are in `config/locales/core/en.yml`, under `activerecord.errors.models`:

```yaml
# config/locales/core/en.yml (under activerecord.errors.models)
core/link:
  attributes:
    base:
      self_link: You cannot link a record to itself.
      unavailable: Both ends of a link must be your own records, and not in the trash.
```

Copy the Italian twins and normalize.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Commit: `Core links table and model`.

## 2. Linkable kinds in the manifest

Core knows nothing of events or tasks. A module tells it, in its manifest, which of its records can be linked, and how to find them.

`Core::LinkableKind` is one more small value, like `Core::TrashSource` in chapter 9:

```ruby
# app/models/core/linkable_kind.rb
# What a module tells Core about one kind of record that can be linked.
#
# key: unique across modules, the word that travels in requests.
# label_key: the locale key of the kind's name, with one/other forms.
# scope: user -> the user's kept records of the kind. Its table has a `title`
# column, which is what the picker searches.
# new_route: the path helper of the kind's new form, or nil when the kind
# cannot be created from a record.
Core::LinkableKind = Data.define(:key, :label_key, :scope, :new_route)
```

The manifest takes a list of them:

```ruby
# app/models/core/module_manifest.rb
# What a module tells Core about itself, so Core never edits to add a module.
Core::ModuleManifest = Data.define(:name, :navigation, :setup_steps, :trash, :linkable_kinds) do
  # trash: a Core::TrashSource, when the module keeps things in a trash.
  # linkable_kinds: Core::LinkableKind entries, one for each kind of record
  # the module lets a user link.
  def initialize(name:, navigation: [], setup_steps: [], trash: nil, linkable_kinds: []) = super
end
```

Start with the tests.

In `test/models/core/modules_test.rb`, add the block `describe "linkable kinds"` (it lists the kinds in registration order, answers `nil` for a key it does not know, whatever it looks like, and refuses a key another module has), and the example "offers the Planner's three kinds to link".

Copy both from [`modules_test.rb`](../files/11-links/test/models/core/modules_test.rb). The file also has two examples about where kinds live, "tells where each kind lives" and "tells in which dialog each kind opens": leave them out, they come in step 10.

In `test/models/planner/item_test.rb`, copy the block `describe "as a record to link"` from [`item_test.rb`](../files/11-links/test/models/planner/item_test.rb).

The tests fail. Teach the registry:

```ruby
# app/models/core/modules.rb (the changed and the new methods)
def register(manifest)
  return manifest if @manifests.any? { |known| known.name == manifest.name }

  clash = manifest.linkable_kinds.map(&:key) & linkable_kinds.map(&:key)
  raise ArgumentError, "linkable kind keys already taken: #{clash.join(", ")}" if clash.any?

  @manifests << manifest
  manifest
end

def linkable_kinds = all.flat_map(&:linkable_kinds)

# A hash lookup: a key from a request is never turned into a class.
def linkable_kind(key) = linkable_kinds.find { |kind| kind.key == key }
```

`linkable_kind` is a lookup in a list of values, with `find`. A key such as `"Kernel"` finds nothing, and the code never calls `constantize` on what a request sends.

What a record says about itself on the Links pages is one small value, with four facts:

```ruby
# app/models/core/linked_entity_facts.rb
# What a record says about itself on the Links pages.
#
# kind: the record's kind, a key of the manifest.
# label: the record's name in a list or a sentence.
# status: a word for what the record is not plain "active", or nil.
# day: the day the record belongs to, when it has one of its own, or nil.
Core::LinkedEntityFacts = Data.define(:kind, :label, :status, :day)
```

Every record answers `for_links`, and that is all the Links pages ask of it. In `Core::EntityRecord`, after the `included` block and before `private`:

```ruby
# app/models/core/entity_record.rb (after the included block)
# What the Links pages ask of any record.
#
# The default is for a record with a title and nothing else: its kind is
# a key of the manifest, its label is its title, and it has no status and no
# day. A record that knows more overrides this and changes only what differs
# (`super.with(status: ...)`). A record's page is `polymorphic_path(record)`.
def for_links
  Core::LinkedEntityFacts.new(kind: self.class.model_name.element, label: title, status: nil, day: nil)
end
```

The default fits a record with a title and no state. Planner items have states and days, so they say more. `Data#with` copies the facts and changes only the ones named. In `Planner::Item`, before `state_changes`:

```ruby
# app/models/planner/item.rb (before state_changes)
# What the Links pages show of an item: the state in words, or else "done",
# and the day when the item has one of its own.
def for_links
  status =
    if !active? then I18n.t("planner.link_status.#{state}")
    elsif done? then I18n.t("planner.link_status.done")
    end
  super.with(status:, day: (day if timed?))
end
```

A todo is not timed, so it has no day here even though it may keep a dormant one.

Declare the three kinds in the Planner's manifest. After the `trash:` entry:

```ruby
# app/models/planner/manifest.rb (after trash:)
  ),
  linkable_kinds: %w[event task todo].map do |key|
    klass = Planner::Item.sti_class_for("Planner::#{key.camelize}")
    Core::LinkableKind.new(
      key:,
      # i18n-tasks-use t("planner.link_kinds.event")
      # i18n-tasks-use t("planner.link_kinds.task")
      # i18n-tasks-use t("planner.link_kinds.todo")
      label_key: "planner.link_kinds.#{key}",
      scope: ->(user) { klass.owned_by(user).kept },
      new_route: :"new_planner_#{key}_path"
    )
  end
)
```

Mind the comma after the closing parenthesis of `Core::TrashSource.new(...)`.

The texts, in `config/locales/planner/en.yml`, under `planner`:

```yaml
# config/locales/planner/en.yml (under planner)
link_kinds:
  event:
    one: Event
    other: Events
  task:
    one: Task
    other: Tasks
  todo:
    one: Todo
    other: Todos
link_status:
  abandoned: Abandoned
  cancelled: Cancelled
  done: Done
```

Copy the Italian twins (from `planner/it.yml`) and normalize.

The key of each kind is built from its `key`, outside `t()`, and Core translates it later: the three hints above `label_key:` in the manifest mark the keys as used.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Commit: `Linkable kinds in the manifest`.

## 3. The read model: `Core::LinkIndex`

A page shows links for one record, or for every row of a list. Asking for them one record at a time would grow with the page. `Core::LinkIndex` asks for the links of a set of entities at once, and a page of sixty linked records costs the same queries as a page of three.

Start with the tests.

Copy [`test/models/core/link_index_test.rb`](../files/11-links/test/models/core/link_index_test.rb).

It checks that the other end is found from either side, with its typed record (a `Planner::Task`, not a bare entity), that kept ends come first and ends in the trash last, that only kept ends are counted, that an unknown id gives an empty list, that another user's links never appear, and that the index asks exactly three questions for one record and for all the records of the user.

To count the questions, add a method to `test/test_helpers/query_counting.rb`:

```ruby
# test/test_helpers/query_counting.rb (inside the module, after its last method and a blank line)
# Every reading query a block asks.
#
# Repeats answered by the query cache and the schema and transaction
# statements are not counted.
def selects(&block)
  queries = []
  callback = ->(*, payload) { queries << payload[:sql] if !payload[:cached] && payload[:name] != "SCHEMA" && payload[:sql].start_with?("SELECT") }
  ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &block)
  queries
end
```

The tests fail. Create the class:

```ruby
# app/models/core/link_index.rb
# The links of a set of entities, read at once.
#
# The links, the entities at their ends and those entities' records are three
# queries however many links there are. A page asks for the ids it shows, then
# reads the ends of each.
class Core::LinkIndex
  # The other end of a link, as seen from one entity.
  End = Data.define(:link, :entity, :record) do
    def trashed? = entity.trashed?

    def facts = record.for_links

    def kind_key = facts.kind

    def label = facts.label

    def status = facts.status

    def day = facts.day
  end

  def initialize(entity_ids)
    @ends = Hash.new { |hash, id| hash[id] = [] }
    ids = Array(entity_ids)
    return if ids.empty?

    Core::Link.involving(ids).includes(first_entity: :record, second_entity: :record).order(:created_at, :id).each do |link|
      add(link, link.first_entity, link.second_entity) if ids.include?(link.first_entity_id)
      add(link, link.second_entity, link.first_entity) if ids.include?(link.second_entity_id)
    end
    # sort_by! without a block returns an enumerator, and with_index adds each
    # end's position as a tie-breaker.
    @ends.each_value { |ends| ends.sort_by!.with_index { |link_end, position| [link_end.trashed? ? 1 : 0, position] } }
  end

  # Kept ends first, then those in the trash, each group oldest link first.
  def ends_of(entity_id) = @ends.fetch(entity_id, [])

  def kept_count(entity_id) = ends_of(entity_id).count { |link_end| !link_end.trashed? }

  private

  def add(link, own, other)
    @ends[own.id] << End.new(link:, entity: other, record: other.record)
  end
end
```

`Core::Link.involving(ids)` finds the links that have any of the ids at either end, and `includes` loads both entities and their records: the links, the entities and the records are the three queries. The query plan uses the unique index for the first end and the second index for the other one, so no index is needed beyond step 1.

A link is seen from each of its ends, so when both ends are in the set, as on a list where two rows are linked to each other, the link is added twice, once for each. Within each record's list, the kept ends come first and then the ones in the trash, each group by the age of the link, and `with_index` keeps the order of the first sort stable.

`End` is what a row of a Links section needs, with the words ready: the kind, the label, the status and the day all come from the record's `for_links` of step 2. It does not know what a task is.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Commit: `Link index`.

## 4. The links controller and the picker

To make a link, a user first finds the other record. The picker shows the records of one kind at a time, with a search by title, and a button on each result. This step has the controller that makes, changes and removes links, and the picker. No page shows it yet; the next step puts it in a section on the record.

The mutations are three requests, all about a record: `POST /links` makes a link from this record to another, `PATCH /links/:id` replaces the other end of a link, `DELETE /links/:id` removes it. `GET /links/new` is the picker. Every request names the record it is about, `entity_id`, and every id is looked up through the current user.

Start with the tests.

Copy [`test/models/core/link_candidates_test.rb`](../files/11-links/test/models/core/link_candidates_test.rb). The search is by a part of the title, case does not matter, the characters `%`, `_` and `\` are searched for as they are, the record itself is left out, trashed records and other users' records are absent, and ten results at most, with `more?` saying there were others.

Copy [`test/controllers/links_controller_test.rb`](../files/11-links/test/controllers/links_controller_test.rb). Leave out five examples for now, they come back later:

- "only refreshes the page behind when the request did not come from a Links section" and "redraws the Links section with the notice, and hands focus to its heading" in `describe "POST create"`, and "redraws the section without the link, naming it in the status" in the destroy block, in step 5;
- "empties the selection when asked to, after the link was made (the bar's 'Link these two')" and "keeps the selection when the link could not be made", in step 6.

The rest of the file checks that a link is made and announced, that a repeat says "Already linked" and adds nothing, that a link to itself, to a record in the trash or to another user's is refused (the last two with a 404), that a link of another user is a 404 too, that "Change" replaces only the other end, that removing is immediate, and that the picker offers a tab for each kind and takes an unknown kind as the first.

Copy [`test/components/core/ui/panel_component_test.rb`](../files/11-links/test/components/core/ui/panel_component_test.rb) and [`test/components/previews/core/ui/panel_component_preview.rb`](../files/11-links/test/components/previews/core/ui/panel_component_preview.rb) as well. The panel is the box the picker is drawn in.

Run the tests of the step:

```bash
bin/rails test test/models/core/link_candidates_test.rb test/controllers/links_controller_test.rb test/components/core/ui/panel_component_test.rb
```

They fail. The search comes first:

```ruby
# app/models/core/link_candidates.rb
# The records of one kind a user can pick to link, found by a part of the
# title.
#
# It returns ten at most and says when there were more, so the user narrows the
# search instead of paging.
class Core::LinkCandidates
  LIMIT = 10

  def initialize(user:, kind:, term:, except_id: nil)
    @user = user
    @kind = kind
    @term = term.to_s.strip
    @except_id = except_id
  end

  def results = found.first(LIMIT)

  def more? = found.size > LIMIT

  private

  def found
    @found ||= begin
      scope = @kind.scope.call(@user)
      scope = scope.where.not(id: @except_id) if @except_id
      scope = scope.where(scope.arel_table[:title].matches("%#{escaped}%", "\\")) if @term.present?
      scope.order(:title, :id).limit(LIMIT + 1).to_a
    end
  end

  # Escape what would pass for a LIKE wildcard or escape character in the
  # search term.
  def escaped = @term.gsub(/[\\%_]/) { |char| "\\#{char}" }
end
```

The scope comes from the kind, so this class does not know what a task is. `matches` with an escape character makes the Arel `LIKE ... ESCAPE '\'`, and `escaped` puts a backslash before the three characters that `LIKE` would take as wildcards or as the escape itself. SQLite scans for this, which is fine at the size of one user's records. The query asks for one more than the limit, which is how `more?` knows.

`arel_table` and `matches` belong to Arel, the query builder underneath Active Record. Arel is mostly undocumented and Rails does not promise to keep it stable, so a Rails upgrade could change this line.

It is still the better choice here. The scope comes from a kind and can be joined to other tables, so the column has to be qualified with its table, and Arel does that. It also binds the search term as a value, takes the escape character as an argument, and writes the SQL the database in use needs, such as `ILIKE` on PostgreSQL. The alternative is a `where` with a SQL string, which means writing the table name and the `ESCAPE` clause by hand.

The controller:

```ruby
# app/controllers/links_controller.rb
# Making, changing and removing links between two of the user's records, and
# the picker that finds the other end.
#
# Every id is looked up through the current user: someone else's record or link
# is a 404.
class LinksController < ApplicationController
  before_action :set_entity
  before_action :set_link, only: %i[update destroy]

  # The picker, drawn inside the frame the record's page holds: a kind at a
  # time, searched by title.
  def new
    @kind = Core::Modules.linkable_kind(params[:kind]) || Core::Modules.linkable_kinds.first
    @change = find_link(params[:change]) if params[:change].present?
    @term = params[:q].to_s
    @candidates = Core::LinkCandidates.new(user: Current.user, kind: @kind, term: @term, except_id: @entity.id)
    @linked_ids = Core::LinkIndex.new(@entity.id).ends_of(@entity.id).map { |link_end| link_end.entity.id }
  end

  def create
    other = find_entity(params[:other_id])
    link = Core::Link.connect(Current.user, @entity.id, other.id)
    if !link.persisted?
      answer :alert, link.errors.full_messages.to_sentence
    elsif link.previously_new_record?
      answer :notice, t(".created", title: other.record.for_links.label)
    else
      answer :notice, t("links.already", title: other.record.for_links.label)
    end
  end

  # Replaces the other end of a link, seen from this record.
  def update
    other = find_entity(params[:other_id])
    link = @link.reconnect(@entity.id, other.id)
    if link.errors.any?
      answer :alert, link.errors.full_messages.to_sentence
    elsif link.id == @link.id
      answer :notice, t(".changed", title: other.record.for_links.label)
    else
      answer :notice, t("links.already", title: other.record.for_links.label)
    end
  end

  # At once: no confirmation, and no trash for a link.
  def destroy
    title = other_end_label(@link)
    @link.destroy!
    answer :notice, t(".removed", title:)
  end

  private

  def set_entity = @entity = find_entity(params[:entity_id])

  def find_entity(id) = Core::Entity.kept.where(user_id: Current.user.id).includes(:record).find(id)

  def find_link(id)
    link = Core::Link.where(user_id: Current.user.id).find(id)
    raise ActiveRecord::RecordNotFound unless [link.first_entity_id, link.second_entity_id].include?(@entity.id)

    link
  end

  def set_link = @link = find_link(params[:id])

  # The other end may be in the trash, so its entity is read without the kept
  # filter.
  def other_end_label(link)
    Core::Entity.where(user_id: Current.user.id).includes(:record).find(link.other_id(@entity.id)).record.for_links.label
  end

  # Says what has been done: the message is a flash, shown after the page
  # behind refreshes.
  def answer(kind, message)
    flash[kind] = message
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.refresh(request_id: nil) }
      format.html { redirect_back_or_to polymorphic_path(@entity.record), status: :see_other }
    end
  end
end
```

`find_entity` is the one place an id becomes a record: it scopes to the user and to kept entities, so another user's id and an id in the trash raise `RecordNotFound`, which Rails answers with a 404. `find_link` does the same for a link, and also checks that the link has the record at one of its ends. Because the entity comes with its `record` (`includes(:record)`), a controller can ask for `for_links.label` without a second query.

The response of a mutation depends on who asked. A Turbo request gets a `refresh` stream, which makes the page behind reload in place, with the message in the flash. Anything else, such as a plain form post that Turbo did not make, is redirected back, to where it came from or to the record's page. In the next step the section on the page will draw the message itself.

Routes, in `config/routes.rb`, after `resource :trash, only: :show`:

```ruby
# config/routes.rb (after the trash)
resources :links, only: %i[new create update destroy]
```

The picker is a view, drawn inside a Turbo Frame so it can appear in the page of a record or in the dialog. It needs the panel first, a titled box:

```ruby
# app/components/core/ui/panel_component.rb
# A titled box that belongs to the page around it, such as the link picker: a
# section named by its own heading.
class Core::UI::PanelComponent < ApplicationComponent
  # data: the section's data attributes, such as a Stimulus controller.
  def initialize(title:, id:, data: {})
    @title = title
    @id = id
    @data = data
  end

  def call
    tag.section("aria-labelledby": "#{@id}-title", id: @id, data: @data, class: "mt-4 rounded border border-base-300 bg-base-100 p-3") do
      safe_join([tag.h3(@title, id: "#{@id}-title", class: "mb-2 font-semibold"), content])
    end
  end
end
```

The picker, in a new directory `app/views/links/`:

```erb
<%# app/views/links/new.html.erb %>
<%# The picker of the Links section: a kind at a time (tabs, each with an address), a search by title, a button on each result.
    In change mode the buttons patch the link being changed instead of making a new one. %>
<%= turbo_frame_tag(turbo_frame_request_id || "links-section-picker") do %>
  <% unless params[:close] %>
    <%= render(Core::UI::PanelComponent.new(id: "link-picker-panel", title: @change ? t(".title_change") : t(".title_add"), data: {controller: "scroll-into-view"})) do %>
      <nav aria-label="<%= t(".kinds") %>" class="mb-3">
        <%= render Core::UI::TabsComponent.new(items: Core::Modules.linkable_kinds.map { |kind| [t(kind.label_key, count: 2), new_link_path(entity_id: @entity.id, kind: kind.key, q: @term.presence, change: @change&.id), kind == @kind] }) %>
      </nav>
      <%= form_with url: new_link_path, method: :get, class: "mb-3 flex flex-wrap items-end gap-2" do |form| %>
        <%= hidden_field_tag :entity_id, @entity.id, id: nil %>
        <%= hidden_field_tag :kind, @kind.key, id: nil %>
        <%= hidden_field_tag :change, @change.id, id: nil if @change %>
        <div class="grow basis-48">
          <%= render Core::UI::FieldComponent.new(form:, attribute: :q, label: t(".search"), as: :search_field, value: @term, autocomplete: "off") %>
        </div>
        <div class="mb-4"><%= render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary)) { t(".go") } %></div>
      <% end %>
      <%= render(Core::UI::RowListComponent.new(label: t(".results"), empty_text: t(".none"))) do |list| %>
        <% @candidates.results.each do |record| %>
          <% list.with_row(id: "candidate_#{record.id}", detail: link_detail(record), actions: link_candidate_action(record)) { record.for_links.label } %>
        <% end %>
      <% end %>
      <% if @candidates.more? %><p class="mt-2 text-sm"><%= t(".more", count: Core::LinkCandidates::LIMIT) %></p><% end %>
      <p class="mt-3"><%= render(Core::UI::ButtonComponent.new(variant: :ghost, size: :sm, href: new_link_path(entity_id: @entity.id, close: 1))) { t(".close") } %></p>
    <% end %>
  <% end %>
<% end %>
```

The picker opens below the buttons that opened it. In a dialog that is short, or on a phone, that can be below the fold, and the button seems to do nothing. The panel brings itself into view with a small Stimulus controller, which scrolls whatever scrolls around it, the dialog or the page, until the panel's title is at the top:

```javascript
// app/javascript/controllers/scroll_into_view_controller.js
import { Controller } from "@hotwired/stimulus"

// Brings its element to the start of whatever scrolls around it, so that what
// has just opened below the fold, in a dialog for one, is not missed.
export default class extends Controller {
  connect() {
    this.element.scrollIntoView({ block: "start" })
  }
}
```

The controller connects each time the frame draws the panel, so changing the kind or searching brings the panel back to the top, which is where its tabs and field are.

The frame answers in the frame that asked (`turbo_frame_request_id`), so the same view serves a page and a dialog, each with its own frame. The tabs are the ones of chapter 2: each is a link with an address that carries the record, the kind, the search and, when a link is being changed, which. The state of the picker is in the address, and the back button works. "Close" is a link to the same address with `close`, which draws the frame empty.

The search field is a `FieldComponent`, with the form builder of a form that has no model. The field has a bottom margin of its own, so the button sits in a `div` with the same margin, to stay level with the input.

The buttons on the results come from a helper:

```ruby
# app/helpers/core/links_helper.rb
# The words and buttons of the Links pages that are not components.
module Core::LinksHelper
  # "Task · 07/10/2026 · Done": the kind, the day when it has one, and the
  # status when it has one.
  def link_detail(record)
    facts = record.for_links
    kind = Core::Modules.linkable_kind(facts.kind)
    parts = [(t(kind.label_key, count: 1) if kind), (format_date(facts.day) if facts.day), facts.status]
    safe_join(parts.compact, " · ")
  end

  # What a result of the picker offers: the button that makes the link, or
  # changes the one being changed, or a word that it is linked already.
  def link_candidate_action(record)
    return tag.span(t("links.new.linked"), class: "text-sm") if @linked_ids.include?(record.id)

    form_with(url: (@change ? link_path(@change) : links_path), method: (@change ? :patch : :post)) { candidate_fields(record) }
  end

  private

  def candidate_fields(record)
    safe_join([
      hidden_field_tag(:entity_id, @entity.id, id: nil),
      hidden_field_tag(:other_id, record.id, id: nil),
      render(Core::UI::ButtonComponent.new(type: :submit, size: :sm, variant: :secondary)) do
        safe_join([t("links.new.link"), tag.span(" #{record.for_links.label}", class: "sr-only")])
      end
    ])
  end
end
```

A button that says only "Link" is ten identical buttons for a screen reader, so each carries the title of its result in a visually hidden span: "Link Renew the passport".

The texts, in `config/locales/core/en.yml`, at the top level of `en`, in alphabetical order with the rest:

```yaml
# config/locales/core/en.yml (under en)
links:
  already: Already linked to %{title}.
  create:
    created: Linked to %{title}.
  destroy:
    removed: Link to %{title} removed.
  new:
    close: Close
    go: Search
    kinds: Kind of record
    link: Link
    linked: Already linked
    more: Showing the first %{count}. Narrow the search to see the others.
    none: Nothing found.
    results: Records you can link
    search: Search by title
    title_add: Add a link
    title_change: Change the link
  update:
    changed: Link changed to %{title}.
```

Copy the Italian twins and normalize.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Commit: `Links controller and picker search`.

## 5. The Links section on a record

There's no control to open the picker yet. This step adds the section that every record's page and dialog show: the heading with the count, the list of linked records, and the button that opens the picker. After a change, the server answers with the section drawn again, and the section says what was done.

A change reaches the user in two ways. The page behind refreshes, which shows the flash and updates anything that depends on links. But in a dialog the page's flash is hidden behind the backdrop, so the section carries a status line of its own, and the server hands focus to the section's heading, which is where a screen reader should continue.

Start with the tests.

Copy [`test/components/core/ui/links_section_component_test.rb`](../files/11-links/test/components/core/ui/links_section_component_test.rb).

Leave out, for now, the examples about selecting (`selected` and `other_selected`, step 6), about "New linked" (`creatable`, step 7) and about "Show in" (step 10). What stays: the rows, the count in the heading that counts only the ends that are not in the trash, an end in the trash said in words with its link to the trash, the name of the remove button, the empty state and a long unbroken title that wraps.

Copy the previews [`links_section_component_preview.rb`](../files/11-links/test/components/previews/core/ui/links_section_component_preview.rb).

It draws the section populated, with an end in the trash, with a long title, empty and with a notice. Leave out the two previews `with_selection` and `selected`, which use arguments of step 6: every preview is drawn by the tests of the Theme page, and a preview that fails fails them. We'll put them back in step 6.

In `test/controllers/links_controller_test.rb`, put back the three examples that step 4 left out for this step.

In `test/controllers/planner/shared_item_pages.rb`, the page of an item must now be free of the frame of the dialog, not of every frame, because the section holds one for the picker. Two assertions change, in the example "keeps the full page free of the frame, so its own forms and links behave as usual":

```ruby
# test/controllers/planner/shared_item_pages.rb (both assertions in that example)
assert_select "turbo-frame#item-dialog-frame", count: 0
```

Copy [`test/system/links_test.rb`](../files/11-links/test/system/links_test.rb).

It has four `describe` blocks at its end: "the selection", "a new linked record", "in the strip of the entries" and "going to the page that holds a record". Leave them out for now; they come back, one in each of steps 6, 7, 9 and 10.

What stays is the Links section as seen by a user, the same for an event, a task and a todo: adding a link by searching, with the status line, the count and focus on the heading; seeing that a link is there already; removing at once; changing the other end; an end in the trash shown in words and coming back when the record is restored; adding and removing inside the dialog of the agenda, which stays open while the page behind keeps its place; axe in both themes at 1400 and 320 pixels with a 255-character title; and the whole thing with the keyboard alone.

Run the tests of the step:

```bash
bin/rails test test/components/core/ui/links_section_component_test.rb test/controllers
bin/rails test test/system/links_test.rb
```

They fail. Start with the component:

```ruby
# app/components/core/ui/links_section_component.rb
# The Links section of a record's page or dialog.
#
# It lists the other end of each link (kind, title, day, status) with a way to
# change or remove it, a button to add a link, and the frame the picker is
# drawn in. It knows nothing of what the records are: the ends come from
# Core::LinkIndex.
#
# A link to a record in the trash stays, last, struck through and said in
# words.
class Core::UI::LinksSectionComponent < ApplicationComponent
  # id: the section's element id, which the server's streams aim at. A page has
  # one section; the previews on the Theme page give each their own. The
  # heading and the picker's frame are named after it.
  #
  # notice: what has just been done, said in a status line. The dialog hides
  # the page's own notice.
  def initialize(entity_id:, ends:, notice: nil, id: "links-section")
    @id = id
    @entity_id = entity_id
    @ends = ends
    @notice = notice
  end

  def call
    tag.div(id: @id, role: "group", "aria-labelledby": heading_id, class: "mt-8") do
      safe_join([heading, status, list, buttons, tag.turbo_frame(id: picker_id)].compact)
    end
  end

  private

  def heading_id = "#{@id}-heading"

  def picker_id = "#{@id}-picker"

  # The count is of the links to records that are not in the trash.
  def heading
    count = @ends.count { |link_end| !link_end.trashed? }
    tag.h2(t("core.ui.links_section.heading", count:), id: heading_id, tabindex: -1, class: "mb-2 text-lg font-semibold focus:outline-none")
  end

  def status = (tag.p(@notice, role: "status", class: "mb-2 text-sm") if @notice)

  def list
    render(Core::UI::RowListComponent.new(label: t("core.ui.links_section.list"), empty_text: t("core.ui.links_section.none"))) do |rows|
      @ends.each do |link_end|
        rows.with_row(id: "link_#{link_end.link.id}", detail: detail(link_end), actions: actions(link_end)) { title(link_end) }
      end
    end
  end

  def title(link_end)
    return tag.s(link_end.label, class: "opacity-70 wrap-anywhere") if link_end.trashed?

    link_to(link_end.label, helpers.polymorphic_path(link_end.record), class: "link inline-flex items-center min-h-6 wrap-anywhere")
  end

  def detail(link_end)
    kind = Core::Modules.linkable_kind(link_end.kind_key)
    parts = [(t(kind.label_key, count: 1) if kind), (helpers.format_date(link_end.day) if link_end.day), link_end.status]
    parts << t("core.ui.links_section.in_trash") if link_end.trashed?
    safe_join([safe_join(parts.compact, " · "), (trash_link if link_end.trashed?)].compact, " ")
  end

  # Core cannot name the Planner's trash page: the link goes to the trash hub,
  # leaving the dialog when the section is in one.
  def trash_link = link_to(t("core.ui.links_section.to_trash"), helpers.trash_path, class: "link inline-flex items-center min-h-6", data: {turbo_frame: "_top"})

  def actions(link_end)
    tag.div(class: "flex shrink-0 flex-wrap items-center gap-2") do
      safe_join([change_button(link_end), remove_button(link_end)])
    end
  end

  def change_button(link_end)
    href = helpers.new_link_path(entity_id: @entity_id, kind: link_end.kind_key, change: link_end.link.id)
    render(Core::UI::ButtonComponent.new(variant: :secondary, size: :xs, href:, data: {turbo_frame: picker_id})) do
      safe_join([t("core.ui.links_section.change"), tag.span(" #{link_end.label}", class: "sr-only")])
    end
  end

  def remove_button(link_end)
    label = t("core.ui.links_section.remove", title: link_end.label)
    form_with(url: helpers.link_path(link_end.link), method: :delete) do
      safe_join([
        hidden_field_tag(:entity_id, @entity_id, id: nil),
        hidden_field_tag(:in_section, "1", id: nil),
        render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary, size: :xs, square: true, "aria-label": label, title: label)) do
          render(Core::UI::IconComponent.new(name: :x_mark, class: "size-4"))
        end
      ])
    end
  end

  def buttons
    tag.div(class: "mt-3 flex flex-wrap gap-2") do
      safe_join([add_link].compact)
    end
  end

  def add_link
    render(Core::UI::ButtonComponent.new(variant: :secondary, href: helpers.new_link_path(entity_id: @entity_id), data: {turbo_frame: picker_id})) do
      t("core.ui.links_section.add")
    end
  end
end
```

The section is one `div` with `role="group"` and the heading as its name, not a landmark: it is a part of the page, not one of its main regions, and a page with a landmark for every section has a list of landmarks that no one can use. The heading takes the focus after a change, so it has `tabindex="-1"` (focusable by a script, out of the tab order) and no outline of its own: the focus is a signal for a screen reader, not a control.

Each row is a `RowListComponent` row from chapter 9: the title as a link to the record's page (`polymorphic_path` of the record, whatever its kind), a detail line with the kind, the day and the status, and the actions. A record in the trash has no page to link to, so its title is struck through, the detail says "in the trash", and a link goes to the trash hub. Core cannot name the Planner's trash page. The buttons repeat the title in a hidden span, so each one has a name of its own.

"Change" is a link into the frame of the picker, with the link's id, so the picker knows it replaces an end. "Remove" is a form with the remove button, an icon with a name and a tooltip, 24 pixels square. Both the form and the buttons of the picker carry `in_section`, a hidden field that says the request came from a Links section.

The helper that builds the section from a record's entity id. In `Core::LinksHelper`, before `link_detail`:

```ruby
# app/helpers/core/links_helper.rb (before link_detail)
# The Links section of one record. The id of its entity is the record's own
# id.
def links_section(entity_id, notice: nil)
  ends = Core::LinkIndex.new(entity_id).ends_of(entity_id)
  render Core::UI::LinksSectionComponent.new(entity_id:, ends:, notice:)
end
```

The picker's buttons also say that they come from a section. In `candidate_fields`, after the `other_id` field:

```ruby
# app/helpers/core/links_helper.rb (in candidate_fields, after other_id)
hidden_field_tag(:in_section, "1", id: nil),
```

Draw it in the details of an item, for every kind, on the page and in the dialog. In `app/views/planner/items/_show_content.html.erb`, as the last element of the outer `div`, after the `div` with the buttons:

```erb
<%# app/views/planner/items/_show_content.html.erb (after the div of the buttons) %>
  <%= links_section(item.id) %>
</div>
```

The controller now answers with the section. In `LinksController`, replace `answer`:

```ruby
# app/controllers/links_controller.rb (replace answer)
# Says what has been done, and shows it where the user is.
#
# A request from the Links section (`in_section`) gets the section drawn again
# with the message as a status, and focus on its heading. The dialog hides the
# page's own notice, which is why the section carries one. The page behind
# refreshes either way, so its link counts and bar are up to date.
#
# Other requests, such as the bar that links the two selected records, are not
# on the page of either: drawing a section there would put one record's
# section on another's page.
def answer(kind, message)
  flash[kind] = message
  respond_to do |format|
    format.turbo_stream do
      streams = []
      if params[:in_section].present?
        streams << turbo_stream.replace("links-section", helpers.links_section(@entity.id, notice: message))
        streams << turbo_stream.action(:focus, "links-section-heading")
      end
      render turbo_stream: streams << turbo_stream.refresh(request_id: nil)
    end
    format.html { redirect_back_or_to polymorphic_path(@entity.record), status: :see_other }
  end
end
```

Turbo has no stream action to move focus, so the application adds one, next to `close_dialog` of chapter 6.

In `app/javascript/stream_actions.js`:

```javascript
// app/javascript/stream_actions.js (after close_dialog)
// <turbo-stream action="focus" target="element-id">: the server hands focus to
// an element once a change is done.
//
// The page refresh that comes with such a change moves the dialog (a permanent
// element) about, and the browser drops focus to the body or to the link that
// opened the dialog. So for the next three seconds focus is given back after
// each render, but only when it has left the group the target belongs to.
Turbo.StreamActions.focus = function () {
  const id = this.getAttribute("target")
  const focus = () => document.getElementById(id)?.focus()
  focus()

  const lost = () =>
    !document
      .getElementById(id)
      ?.closest("[role=group]")
      ?.contains(document.activeElement)
  const again = () =>
    requestAnimationFrame(() => {
      if (lost()) focus()
    })
  document.addEventListener("turbo:render", again)
  setTimeout(() => document.removeEventListener("turbo:render", again), 3000)
}
```

The action focuses the heading at once. The refresh that follows moves the page about, and the browser may drop the focus meanwhile, to the body, or to the link that opened the dialog when the change was made in one. So for three seconds, after each render, it checks whether the focus is still inside the section's group (the heading's `role="group"` parent), and if not, puts it back. A user who moves on to something else within the section, such as the picker, is left alone.

The section also has to work in the dialog, and there is one thing left that stops it. The page behind the dialog refreshes after every change, and the dialog has to stay open through it. Turbo draws a cached copy of the page first when it has one, and tells the page it is about to be cached, with `turbo:before-cache`. The dialog closes on that event, so that a cached copy never comes back with an open dialog. The cached copy of a refresh closed it too: the dialog vanished in the middle of adding a link, and only when the machine was busy enough for the copy to show. The dialogs of earlier chapters, with a tick or an edit, had the same flaw and were only lucky.

So the dialog must close for a visit that leaves the page, and not for a refresh. Start with the tests.

In `test/system/planner/item_dialog_test.rb`, add a block after the setup, from the copy in [`files/`](../files/11-links/test/system/planner/item_dialog_test.rb): `describe "a refresh of the page behind"`. It visits a day of the agenda, goes to the next day and back twice so that Turbo has a copy of the page, opens an event in the dialog, asks Turbo for a refresh visit that does not cache the page, and checks that the dialog is still open a second later.

In `test/components/core/ui/frame_dialog_component_test.rb`, the example that checks the action of the dialog changes its expected action:

```ruby
# test/components/core/ui/frame_dialog_component_test.rb (replace the assertion about before-cache)
assert_selector "[data-action~='turbo:before-cache@document->frame-dialog#beforeCache']", visible: :all
```

Run them. They fail.

In `app/components/core/ui/frame_dialog_component.html.erb`, the first comment and the action:

```erb
<%# app/components/core/ui/frame_dialog_component.html.erb (the first lines) %>
<%# turbo:before-cache closes it, so a cached page never comes back with the dialog open but not modal. A refresh is not cached, and leaves it open. %>
<%# Permanent (data-turbo-permanent), so a refresh of the page behind (after a change made in the dialog) neither closes it nor empties its frame %>
<div id="<%= @id %>-host" data-turbo-permanent data-controller="frame-dialog" data-action="turbo:before-cache@document->frame-dialog#beforeCache">
```

In the controller, a method that decides:

```javascript
// app/javascript/controllers/frame_dialog_controller.js
import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// A dialog that shows what a link loads into its Turbo Frame.
//
// It opens once the frame has loaded something, empties the frame when it
// closes and closes on a click on the backdrop.
//
// The browser handles the focus trap, Escape and returning focus.
export default class extends Controller {
  static targets = ["dialog", "frame"]

  open() {
    if (!this.dialogTarget.open) this.dialogTarget.showModal()
  }

  close() {
    if (this.dialogTarget.open) this.dialogTarget.close()
  }

  // Closes the dialog when the page is about to be cached, so that the copy
  // never comes back with the dialog open but not modal.
  //
  // A refresh, which is what a change made in the dialog asks for, is not
  // cached (shouldCacheSnapshot is false), although Turbo still announces it
  // with turbo:before-cache. The dialog stays open then.
  beforeCache() {
    if (Turbo.session.navigator.currentVisit?.shouldCacheSnapshot === false)
      return

    this.close()
  }

  emptied() {
    this.frameTarget.removeAttribute("src")
    this.frameTarget.removeAttribute("complete")
    this.frameTarget.innerHTML = ""
  }

  // daisyUI's .modal fills the viewport, so a click on the dialog itself is a
  // click on the backdrop.
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }
}
```

A visit that leaves the page is cached and closes the dialog, as before. A refresh sets `shouldCacheSnapshot` to false, and the dialog stays. `close()` stays for anything else that wants to close it.

The texts, in `config/locales/core/en.yml`, under `core.ui`:

```yaml
# config/locales/core/en.yml (under core.ui)
links_section:
  add: Add link
  change: Change
  heading: Links (%{count})
  in_trash: in the trash
  list: Linked records
  none: Nothing linked yet.
  remove: Remove link to %{title}
  to_trash: See the trash
```

Copy the Italian twins and normalize.

Run the tests of the step again. They pass, the system tests included, and so do the tests of the three kinds of items, which now draw the section. Optionally, run `bin/ci`.

Open an event, a task and a todo.

Each has "Links (0)", "Nothing linked yet." and the button "Add link". Press it: the picker opens under the section, with a tab for each kind.

Search for a title and press the button on a result: the section is drawn again, "Linked to ..." appears (at the top of the page, or in the status line of the section when the record is open in the dialog), and the keyboard focus is on the heading.

Open the same event from the agenda: the section is in the dialog, and the same steps leave the dialog open.

Commit: `Links on a record`.

## 6. Select two records to link

The picker finds a record by searching.

Sometimes searching is not the quickest way to a record: users can get there by simply using the application in whatever way they find best.

The selection feature lets them set records aside while they navigate: up to two, shown in a bar at the top of every page. With one selected, another record's page offers "Link to selected: ...". With two, the bar offers "Link these two".

The selection is in the session, which needs no table, is the same in every tab of the browser, and goes away with the browser session.

Start with the tests.

Copy [`test/models/core/selection_test.rb`](../files/11-links/test/models/core/selection_test.rb): it starts empty and asks the database nothing for it, keeps up to two in the order they were chosen, takes the same record once, refuses a third, removes one or all, gives the entities with their records, drops what went to the trash, was purged or belongs to someone else, drops an entity whose record is missing so that a page never fails on it, and survives junk in the session.

Copy [`test/controllers/selections_controller_test.rb`](../files/11-links/test/controllers/selections_controller_test.rb), [`test/components/core/ui/selection_bar_component_test.rb`](../files/11-links/test/components/core/ui/selection_bar_component_test.rb) (leave out its two examples about where the links lead, "opens each record in the dialog of its kind, on a page that has it" and "leads to the page and view that hold each record, on a page without that dialog", which are for step 10) and [`test/components/core/ui/select_button_component_test.rb`](../files/11-links/test/components/core/ui/select_button_component_test.rb) (leave out its last two examples, about the button with only an icon, which are for step 9), and the previews [`selection_bar_component_preview.rb`](../files/11-links/test/components/previews/core/ui/selection_bar_component_preview.rb) and [`select_button_component_preview.rb`](../files/11-links/test/components/previews/core/ui/select_button_component_preview.rb) (leave out `icon_only` and `icon_only_selected`, also for step 9).

Put back the examples that earlier steps left out:

- In `test/controllers/links_controller_test.rb`, "empties the selection when asked to, after the link was made (the bar's 'Link these two')" and "keeps the selection when the link could not be made".
- In `test/components/core/ui/links_section_component_test.rb`, "offers to select the record, or to unselect it when it is selected", "offers to link to the other selected record by its title, only when there is one" and "lets the button for a long title shrink, cutting the text short on screen".
- In `test/system/links_test.rb`, the block `describe "the selection"`, from the copy in `files/`.
- In `test/components/previews/core/ui/links_section_component_preview.rb`, the previews `with_selection` and `selected`, before `empty`.

In `test/components/core/ui/button_component_test.rb`, a new example, at the end:

```ruby
# test/components/core/ui/button_component_test.rb (new example)
it "takes extra classes next to its own" do
  render_inline(Core::UI::ButtonComponent.new(class: "max-w-full")) { "Go" }
  assert_selector "button.btn.btn-primary.max-w-full", text: "Go"
end
```

Run the tests of the step. They fail.

The selection first:

```ruby
# app/models/core/selection.rb
# Up to two records the user has set aside, to link them or to link another
# record to one of them.
#
# It is kept in the session: nothing to store, and it lasts as long as the
# browser session cookie. What no longer resolves (trashed, purged) is dropped
# whenever it is read.
class Core::Selection
  LIMIT = 2
  KEY = :selected_entity_ids

  def initialize(session, user)
    @session = session
    @user = user
  end

  def ids = Array(@session[KEY]).filter_map { |id| Integer(id, exception: false) }.uniq.first(LIMIT)

  def include?(id) = ids.include?(id.to_i)

  def full? = ids.size >= LIMIT

  # False when two are selected already.
  def add(id)
    return true if include?(id)
    return false if full?

    save(ids + [id.to_i])
    true
  end

  def remove(id) = save(ids - [id.to_i])

  def clear = save([])

  # The entities with their records, in the order chosen: the user's own and
  # not in the trash. One query, none when nothing is selected.
  def entries
    @entries ||= begin
      chosen = ids
      found = chosen.empty? ? {} : Core::Entity.kept.where(user_id: @user.id, id: chosen).includes(:record).select(&:record).index_by(&:id)
      save(chosen & found.keys) if found.size != chosen.size
      found.values_at(*chosen).compact
    end
  end

  private

  def save(ids)
    @entries = nil
    @session[KEY] = ids
  end
end
```

The session holds ids, and `ids` reads them defensively: anything that is not an integer is dropped, repeated ids count once and only two are kept, because a cookie is something a user can edit. `entries` is where the ids become records, with the same `kept` and user scope as everywhere: an id that no longer resolves is removed from the session on the spot. `select(&:record)` drops an entity whose record row is gone, so that the layout, which draws the bar on every page, can never fail on a stale selection.

The controller:

```ruby
# app/controllers/selections_controller.rb
# Setting records aside to link them (Core::Selection).
#
# The buttons are in a record's Links section and in the strip of the entries. The
# bar that shows the selection is in the layout.
class SelectionsController < ApplicationController
  def create
    entity = Core::Entity.kept.where(user_id: Current.user.id).includes(:record).find(params[:entity_id])
    if current_selection.add(entity.id)
      answer(entity, :notice, t(".selected", title: entity.record.for_links.label))
    else
      answer(entity, :alert, t(".full"))
    end
  end

  # Unselects one record, or all of them when none is named.
  def destroy
    if params[:entity_id].present?
      current_selection.remove(params[:entity_id])
    else
      current_selection.clear
    end
    answer(Core::Entity.kept.where(user_id: Current.user.id).includes(:record).find_by(id: params[:entity_id]), :notice, t(".unselected"))
  end

  private

  # A request from a record's Links section gets the section drawn again,
  # because its buttons changed. The page behind refreshes, which draws the bar
  # and the rows again.
  def answer(entity, kind, message)
    flash[kind] = message
    respond_to do |format|
      format.turbo_stream do
        streams = []
        streams << turbo_stream.replace("links-section", helpers.links_section(entity.id)) if params[:in_section].present? && entity
        render turbo_stream: streams << turbo_stream.refresh(request_id: nil)
      end
      format.html { redirect_back_or_to root_path, status: :see_other }
    end
  end
end
```

`current_selection` is a method of the application controller, made available to the views too:

```ruby
# app/controllers/application_controller.rb (below the includes, after a blank line)
helper_method :current_selection
```

```ruby
# app/controllers/application_controller.rb (at the end of the class)
private

# The records set aside to link, for the bar in the layout and the Links
# sections.
def current_selection = @current_selection ||= Core::Selection.new(session, Current.user)
```

Routes, in `config/routes.rb`, after the trash:

```ruby
# config/routes.rb (after resource :trash, only: :show)
resource :selection, only: %i[create destroy]
```

A singular resource: there is one selection. `DELETE /selection` with an `entity_id` unselects that one, and without clears it.

The links controller learns the bar's request. "Link these two" posts to `/links` with `clear_selection`, and the selection empties when the link was made. In `LinksController#answer`, after `flash[kind] = message`:

```ruby
# app/controllers/links_controller.rb (in answer, after flash[kind] = message)
current_selection.clear if params[:clear_selection].present? && kind == :notice
```

A failed link keeps the selection, so the user can see what went wrong and try again.

The `class:` option of the button: a button never wraps its text, so one with a long title needs to be allowed to shrink. In `Core::UI::ButtonComponent`, a line in `initialize`, a line in `call`, and the comment:

```ruby
# app/components/core/ui/button_component.rb (the comment, initialize and call)
  # With href it is a link drawn as a button (it goes somewhere), without href
  # it really is a button (it does something).
  #
  # size: :xs and square: true make it small and icon-only (24 px, the least a
  # target may be).
  #
  # class: classes added to the button's own. A button with a long text needs
  # `max-w-full` to be able to shrink.
  def initialize(variant: :primary, type: :button, href: nil, size: nil, square: false, **html_options)
    @variant = variant
    @size = size
    @square = square
    @href = href
    @type = type
    @extra_classes = html_options.delete(:class)
    @html_options = html_options
  end

  def call
    classes = [
      "btn", VARIANTS.fetch(@variant),
      (SIZES.fetch(@size) if @size),
      ("btn-square" if @square),
      @extra_classes
    ].compact

    return link_to(content, @href, class: classes, **@html_options) if @href

    tag.button(content, type: @type, class: classes, **@html_options)
  end
```

`class` is a reserved word and a poor argument name, so it is taken from the options hash.

The select button. The Links section uses it in this step, and the strip of the entries will use it in step 9:

```ruby
# app/components/core/ui/select_button_component.rb
# Sets a record aside to link it (Core::Selection), or takes it back.
#
# title: the record's name, spoken after the label. A row's button says only
# "Select", and a screen reader adds which record.
#
# in_section: the request comes from a Links section, which is drawn again.
class Core::UI::SelectButtonComponent < ApplicationComponent
  def initialize(entity_id:, selected:, label:, title: nil, in_section: false, size: nil)
    @entity_id = entity_id
    @selected = selected
    @label = label
    @title = title
    @in_section = in_section
    @size = size
  end

  def call
    form_with(url: helpers.selection_path, method: (@selected ? :delete : :post)) do
      safe_join([
        hidden_field_tag(:entity_id, @entity_id, id: nil),
        (hidden_field_tag(:in_section, "1", id: nil) if @in_section),
        render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary, size: @size)) { text }
      ].compact)
    end
  end

  private

  def text = @title ? safe_join([@label, tag.span(" #{@title}", class: "sr-only")]) : @label
end
```

The bar:

```ruby
# app/components/core/ui/selection_bar_component.rb
# What the user has set aside to link, shown at the top of every page while
# there is something: each record (a link to it, a button to unselect it), a
# way to clear them and, with two, to link them.
#
# It is drawn from Core::Selection#entries and knows nothing of what the
# records are.
class Core::UI::SelectionBarComponent < ApplicationComponent
  def initialize(entries:)
    @entries = entries
  end

  def render? = @entries.any?

  def call
    tag.div(role: "group", "aria-label": t("core.ui.selection_bar.label"), class: "mb-4 flex flex-wrap items-center gap-2 rounded border border-base-300 bg-base-100 p-2") do
      safe_join([tag.span(t("core.ui.selection_bar.selected"), class: "font-semibold"), *@entries.map { |entity| item(entity) }, actions])
    end
  end

  private

  def item(entity)
    title = entity.record.for_links.label
    label = t("core.ui.selection_bar.unselect", title:)
    tag.span(class: "inline-flex min-w-0 items-center gap-1") do
      safe_join([
        link_to(title, helpers.polymorphic_path(entity.record), class: "link inline-flex items-center min-h-6 wrap-anywhere"),
        form_with(url: helpers.selection_path, method: :delete, class: "inline-flex") do
          safe_join([
            hidden_field_tag(:entity_id, entity.id, id: nil),
            render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary, size: :xs, square: true, "aria-label": label, title: label)) do
              render(Core::UI::IconComponent.new(name: :x_mark, class: "size-4"))
            end
          ])
        end
      ])
    end
  end

  def actions
    tag.span(class: "ms-auto inline-flex flex-wrap gap-2") do
      safe_join([link_these_two, clear].compact)
    end
  end

  def link_these_two
    return unless @entries.size == 2

    form_with(url: helpers.links_path, method: :post) do
      safe_join([
        hidden_field_tag(:entity_id, @entries.first.id, id: nil),
        hidden_field_tag(:other_id, @entries.last.id, id: nil),
        hidden_field_tag(:clear_selection, "1", id: nil),
        render(Core::UI::ButtonComponent.new(type: :submit, size: :sm)) { t("core.ui.selection_bar.link_these") }
      ])
    end
  end

  def clear
    form_with(url: helpers.selection_path, method: :delete) do
      render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary, size: :sm)) { t("core.ui.selection_bar.clear") }
    end
  end
end
```

The bar is a form for each action because each is a request: unselect one, link the two, clear. The titles are links to the records, and `wrap-anywhere` lets a very long one break instead of pushing the page sideways.

For now the titles lead to the record's own page, a full page in the body of the window. That is not how the rest of the application shows a record, which opens in a dialog over the page the user is on. The bar cannot do that yet: it is in the layout of every page, so it has to ask a kind where its dialog is and the page whether it has one, and a kind cannot say so until the manifest has a place for it. Step 10 adds both, together with the "Show in" buttons, and the titles then open the record in its dialog on the pages that have one.

It goes in the layout, at the top of `main`, before the flash.

In `app/views/layouts/application.html.erb`:

```erb
<%# app/views/layouts/application.html.erb (first line inside main) %>
<%= render Core::UI::SelectionBarComponent.new(entries: current_selection.entries) if authenticated? %>
```

The links section of an entity learns two things: whether its record is selected, and which other record is, when it can be linked to this one.

In `Core::LinksHelper`, replace `links_section`:

```ruby
# app/helpers/core/links_helper.rb (replace links_section)
# The Links section of one record. The id of its entity is the record's own
# id.
def links_section(entity_id, notice: nil)
  ends = Core::LinkIndex.new(entity_id).ends_of(entity_id)
  linked = ends.map { |link_end| link_end.entity.id }
  other = current_selection.entries.find { |entity| entity.id != entity_id && linked.exclude?(entity.id) }
  render Core::UI::LinksSectionComponent.new(
    entity_id:, ends:, notice:,
    selected: current_selection.include?(entity_id),
    other_selected: other && [other.id, other.record.for_links.label]
  )
end
```

In `Core::UI::LinksSectionComponent`, the new arguments and their comments:

```ruby
# app/components/core/ui/links_section_component.rb (the comment and initialize)
  # id: the section's element id, which the server's streams aim at. A page has
  # one section; the previews on the Theme page give each their own. The
  # heading and the picker's frame are named after it.
  #
  # notice: what has just been done, said in a status line. The dialog hides
  # the page's own notice.
  #
  # selected: this record is in the selection.
  #
  # other_selected: the other record in the selection, as [id, label], when it
  # can be linked to this one (it is not this record and not linked already).
  def initialize(entity_id:, ends:, notice: nil, id: "links-section", selected: false, other_selected: nil)
    @id = id
    @selected = selected
    @other_selected = other_selected
    @entity_id = entity_id
    @ends = ends
    @notice = notice
  end
```

`buttons` lists them, and the two new methods go after `add_link`:

```ruby
# app/components/core/ui/links_section_component.rb (replace buttons, add two methods)
  def buttons
    tag.div(class: "mt-3 flex flex-wrap gap-2") do
      safe_join([add_link, select_button, link_to_selected].compact)
    end
  end

  def select_button
    label = @selected ? t("core.ui.links_section.unselect") : t("core.ui.links_section.select")
    render(Core::UI::SelectButtonComponent.new(entity_id: @entity_id, selected: @selected, label:, in_section: true))
  end

  def link_to_selected
    return unless @other_selected

    id, label = @other_selected
    form_with(url: helpers.links_path, class: "max-w-full") do
      safe_join([
        hidden_field_tag(:entity_id, @entity_id, id: nil),
        hidden_field_tag(:other_id, id, id: nil),
        hidden_field_tag(:in_section, "1", id: nil),
        # A button does not wrap: a long title is cut short on screen, and the
        # whole of it is still the button's text.
        render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary, class: "max-w-full")) do
          tag.span(t("core.ui.links_section.link_to_selected", title: label), class: "truncate")
        end
      ])
    end
  end
```

After "Link to selected", the selection stays: the user may want to link the same record to several. This button posts with `in_section`, so the section is drawn again, and the bar behind refreshes.

The texts, in `config/locales/core/en.yml`. Under `core.ui.links_section`, merge in:

```yaml
# config/locales/core/en.yml (merge into core.ui.links_section)
link_to_selected: "Link to selected: %{title}"
select: Select this record
unselect: Unselect this record
```

Under `core.ui`:

```yaml
# config/locales/core/en.yml (under core.ui)
selection_bar:
  clear: Clear selection
  label: Selected records
  link_these: Link these two
  selected: "Selected:"
  unselect: Unselect %{title}
```

And at the top level of `en`:

```yaml
# config/locales/core/en.yml (under en)
selections:
  create:
    full: Two records are already selected. Unselect one first.
    selected: "Selected: %{title}."
  destroy:
    unselected: Selection updated.
```

Copy the Italian twins and normalize.

Run the tests of the step again. They pass, the system ones included. Optionally, run `bin/ci`.

Open a todo and press "Select this record": the bar appears at the top, with the title and a button named "Unselect ...".

Go to an event: "Link to selected: ..." is there. Press it, and the link is made, the selection stays.

Select the event too, and the bar offers "Link these two". Move a selected record to the trash, and reload: it is gone from the bar.

Commit: `Select two records to link`.

## 7. New linked records

The third way to make a link: while looking at a record, create a new one that is linked to it.

The section offers a button for each kind: "New linked: Task". It opens the usual new form with the title of the source already in it, and saving makes the record and the link together.

The form needs nothing new: every kind of item has shared the controller and the views since chapter 7, so one change serves all three.

Start with the tests. In `test/controllers/planner/shared_item_pages.rb`, the file the three controller tests share, add a block after the block `describe "creating"` and before `describe "priority"`:

```ruby
# test/controllers/planner/shared_item_pages.rb (after describe "creating")
describe "creating a record linked to another" do
  let(:source) { planner_items(:pay_rent_task) }

  before { sign_in_as admin }

  it "prefills the title with the source's and carries the source in the form" do
    get new_polymorphic_path(item_class, linked_to: source.id)
    assert_response :success
    assert_select "input[name='#{param_key}[title]'][value='#{source.title}']"
    assert_select "form#item-form input[name=linked_to][value='#{source.id}']"
  end

  it "saves the record and the link together" do
    assert_difference ["item_class.count", "Core::Link.count"], 1 do
      post collection_path, params: item_params(title: "Follow up").merge(linked_to: source.id)
    end
    item = item_class.order(:id).last
    _(Core::Link.existing(admin.id, item.id, source.id)).wont_be_nil
  end

  it "saves neither, and keeps the source, when the form is invalid" do
    assert_no_difference ["item_class.count", "Core::Link.count"] do
      post collection_path, params: item_params(title: " ").merge(linked_to: source.id)
    end
    assert_response :unprocessable_content
    assert_select "form#item-form input[name=linked_to][value='#{source.id}']"
  end

  it "saves no record, and says why, when the source went to the trash after the form was drawn" do
    get new_polymorphic_path(item_class, linked_to: source.id)
    source.trash
    assert_no_difference ["item_class.count", "Core::Link.count"] do
      post collection_path, params: item_params(title: "Follow up").merge(linked_to: source.id)
    end
    assert_response :not_found
  end

  it "saves no record, and shows the reason, when the link itself is refused" do
    # refused after the source was found: it went to the trash between the lookup and the link
    original = Core::Link.method(:connect)
    Core::Link.define_singleton_method(:connect) { |user, a, b| Core::Link.new(user:, first_entity_id: a, second_entity_id: a).tap(&:validate) }
    assert_no_difference ["item_class.count", "Core::Link.count"] do
      post collection_path, params: item_params(title: "Follow up").merge(linked_to: source.id)
    end
    assert_response :unprocessable_content
    assert_select "#error-summary", text: /itself/
  ensure
    Core::Link.define_singleton_method(:connect, original)
  end

  it "answers 404, on the form and on saving, for a source that is another user's, in the trash or not there" do
    [users(:other_admin).then { planner_items(:other_users_event).id }, planner_items(:trashed_event).id, 0].each do |id|
      get new_polymorphic_path(item_class, linked_to: id)
      assert_response :not_found
      assert_no_difference ["item_class.count", "Core::Link.count"] do
        post collection_path, params: item_params(title: "Follow up").merge(linked_to: id)
      end
      assert_response :not_found
    end
  end

  it "does nothing special without a source" do
    get new_polymorphic_path(item_class)
    assert_select "input[name=linked_to]", 0
  end
end
```

Because it is in the shared file, the event, task and todo controller tests each run it, with their own `item_class`, `param_key` and `collection_path`. The last two examples are about a link that cannot be made after the form was drawn. The first is a source that went to the trash meanwhile, which is a 404 when saving. The second replaces `connect` with one that refuses the link after the source was found: nothing may be left behind, and the form must say why.

In `test/components/core/ui/links_section_component_test.rb`, put back "offers a new linked record of each kind it is given, as a link to that form". In `test/system/links_test.rb`, put back the block `describe "a new linked record"` from the copy in `files/`.

Run the tests of the step. They fail.

A concern for the controllers that create records:

```ruby
# app/controllers/concerns/core/linked_creation.rb
# For a controller that creates records: "New linked" opens the normal new form
# with `linked_to`, the entity the new record will be linked to.
#
# The source is looked up through the current user and must be kept; anything
# else is a 404.
module Core::LinkedCreation
  extend ActiveSupport::Concern

  included do
    helper_method :linked_source
  end

  private

  def linked_source
    return if params[:linked_to].blank?

    @linked_source ||= Core::Entity.kept.where(user_id: Current.user.id).includes(:record).find(params[:linked_to])
  end

  # What a new record takes from its source.
  def linked_attributes = linked_source ? {title: linked_source.record.for_links.label} : {}

  # Saves the record and its link in one transaction: both, or neither.
  #
  # When the link is refused, its reasons are copied onto the record so the form
  # says why nothing was saved.
  def save_and_link(record)
    return record.save unless linked_source

    saved = false
    Core::Link.transaction do
      next unless record.save

      link = Core::Link.connect(Current.user, record.id, linked_source.id)
      saved = link.persisted?
      link.errors.full_messages.each { |message| record.errors.add(:base, message) } unless saved
      raise ActiveRecord::Rollback unless saved
    end
    saved
  end
end
```

Core owns the concern: it knows entities and links, and nothing about events or todos.

`linked_source` is the one place `linked_to` becomes a record, with the same scope as everywhere.

`record.save` clears the record's errors each time it runs, so the error message of the link are added after it, and the form is drawn with them.

The `Rollback` undoes the new record when the link could not be made.

Use it in `Planner::ItemsController`. Three changes:

```ruby
# app/controllers/planner/items_controller.rb
class Planner::ItemsController < ApplicationController
  include Planner::ItemPages
  include Core::LinkedCreation
```

```ruby
# app/controllers/planner/items_controller.rb (in new)
@item = item_class.new(initial_attributes.merge(linked_attributes))
```

```ruby
# app/controllers/planner/items_controller.rb (in create)
if save_and_link(@item)
```

The form carries the source. In `app/views/planner/items/_form.html.erb`, under the hidden `back` field:

```erb
<%# app/views/planner/items/_form.html.erb (after the hidden back field) %>
<%= hidden_field_tag :linked_to, linked_source.id if linked_source %>
```

When the form is invalid and drawn again, `linked_source` is found again from the parameter, so the source is not lost.

The section needs a button for each kind that has a form.

In `Core::LinksHelper`, before `private`:

```ruby
# app/helpers/core/links_helper.rb (before private)
# What "New linked" offers: each kind of every module that has a new form, as
# [its name, the form's address].
def creatable_kinds(entity_id)
  Core::Modules.linkable_kinds.select(&:new_route).map do |kind|
    [t(kind.label_key, count: 1), public_send(kind.new_route, linked_to: entity_id)]
  end
end
```

And `links_section` passes them, in the `LinksSectionComponent.new` call, after `other_selected:`:

```ruby
# app/helpers/core/links_helper.rb (in links_section)
other_selected: other && [other.id, other.record.for_links.label],
creatable: creatable_kinds(entity_id)
```

In the component, a new argument, with its comment, and the buttons:

```ruby
# app/components/core/ui/links_section_component.rb (the comment and initialize)
  # creatable: [[kind label, address of its new form]], what "New linked"
  # offers. The form takes `linked_to`.
  def initialize(entity_id:, ends:, notice: nil, id: "links-section", selected: false, other_selected: nil, creatable: [])
    @id = id
    @creatable = creatable
```

```ruby
# app/components/core/ui/links_section_component.rb (replace buttons, add new_linked)
  def buttons
    tag.div(class: "mt-3 flex flex-wrap gap-2") do
      safe_join([add_link, select_button, link_to_selected, *new_linked].compact)
    end
  end

  def new_linked
    @creatable.map do |label, href|
      render(Core::UI::ButtonComponent.new(variant: :secondary, href:)) { t("core.ui.links_section.new_linked", kind: label) }
    end
  end
```

These are plain links, to the new form of each kind. From the full page they go the form's page. From the dialog they are inside the dialog's frame, so the form loads into the dialog, and saving closes it.

The text, in `config/locales/core/en.yml`, merged into `core.ui.links_section`:

```yaml
# config/locales/core/en.yml (merge into core.ui.links_section)
new_linked: "New linked: %{kind}"
```

Copy the Italian twin and normalize.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Open a task and press "New linked: Todo". The form has the task's title. Change it, save, and the new todo is in the list. Open the task again: it is in its Links section. Do the same from the dialog of the agenda: the form replaces the details in the dialog, and saving closes it.

Commit: `New linked records`.

## 8. The status strip adapts to its width

The next step puts two more things on the line at the top of an entry, the one with the done check and the statuses: the number of links, and a button. That line is already crowded in a narrow place. Until now an entry is either compact or not because its caller says so: the grids pass `compact`, and a full entry in a narrow column shows words that do not fit and are clipped.

This step makes room first, with no new feature: the entry looks at its own width and decides what to show.

There are three levels.

With room, a status has its icon and its word, such as "Abandoned".

Narrower, only the icon: the word stays as its name for screen readers and as a tooltip.

Narrower still, only the first status, which is the most important because the statuses are in order of importance; the check stays.

The width that counts is the entry's, not the window's, because the same entry is drawn in a wide list, in a day column and in a cell of the month. CSS can do that now: a container query. An element marked as a container lets its children ask how wide it is, and Tailwind has the variants for it. We also take the chance to make the icons of the line as big as the done check, 24 pixels, so the line has the same height with or without a check.

Start with the tests.

In `test/components/core/ui/entry_component_test.rb`, in `describe "statuses"`, one example changes. The priority is now a pill of the regular size, in a compact entry too:

```ruby
# test/components/core/ui/entry_component_test.rb (replace the example about the pill)
it "shows the priority as a pill named by its label, whether compact or not" do
  [false, true].each do |compact|
    render_inline(entry(statuses: [urgent], compact:))
    assert_selector "span.badge.badge-md[role=img][aria-label='Urgent priority']"
  end
end
```

And three are new, after it:

```ruby
# test/components/core/ui/entry_component_test.rb (new examples)
it "is a container, so that its chips can follow its own width" do
  render_inline(entry)
  assert_selector "div[class~='@container']"
end

it "gives the word of a status only to an entry wide enough for it" do
  render_inline(entry(statuses: [abandoned]))
  assert_selector "span[role=img][aria-label=Abandoned] span.hidden[class~='@min-[14rem]:inline']", text: "Abandoned"
end

it "keeps only the first status in a very narrow entry" do
  render_inline(entry(statuses: [abandoned, urgent]))
  assert_selector "span[class~='@max-[9rem]:hidden']", count: 1
  assert_selector "span[class~='@max-[9rem]:hidden'] span.badge"
end
```

The tests can only look at the classes: the test browser of a component has no layout. The width itself is for you to see, in a preview of its own: a page with the same entry in several boxes of different widths. The Theme page draws every preview inside a section, one after the other, so it leaves this one out, as it does the month grid, with `page_level?`. In `test/components/previews/core/ui/entry_strip_preview.rb`:

```ruby
# test/components/previews/core/ui/entry_strip_preview.rb
class Core::UI::EntryStripPreview < ViewComponent::Preview
  # A page of several entries, which the Theme page cannot show inside its own
  # sections: it leaves it out
  def self.page_level? = true

  # The line at the top at several widths of the same entry: the words go
  # first, then every chip but the first
  def widths
    render_with_template(template: "core/ui/entry_strip_preview/widths", locals: {statuses: STATUSES, cases: WIDTHS})
  end

  STATUSES = [{icon: :minus_circle, label: "Abandoned"}, {priority: :urgent, label: "Urgent priority"}].freeze

  WIDTHS = [
    {name: "Wide (18rem)", size: "w-72", compact: false},
    {name: "Just wide enough for the words (14.5rem)", size: "w-60", compact: false},
    {name: "Just too narrow for the words (13.5rem)", size: "w-56", compact: false},
    {name: "Narrow (9.5rem)", size: "w-40", compact: false},
    {name: "Very narrow (7.5rem): only the first status", size: "w-32", compact: false},
    {name: "Compact (9.5rem)", size: "w-40", compact: true}
  ].freeze
end
```

Copy [`widths.html.erb`](../files/11-links/test/components/previews/core/ui/entry_strip_preview/widths.html.erb) to `test/components/previews/core/ui/entry_strip_preview/`. It has six boxes, from 18 rem to 7.5 rem and one compact. The boxes have `max-w-full`, so on a phone they shrink to the screen and do not make the page wider.

Run the tests of the step. The four of them fail.

In `Core::UI::EntryComponent`, the description of the statuses:

```ruby
# app/components/core/ui/entry_component.rb (the comment of statuses)
# statuses: what is worth knowing at a glance, most important first. Each one is
# {icon:, label:} or {priority:, label:}, where priority is the level of the
# priority pill. A compact entry shows icons only; the others add the word when
# they are wide enough.
```

A constant for the size, after `renders_one :check`:

```ruby
# app/components/core/ui/entry_component.rb (after renders_one :check)

# The size of the icons and controls of the line at the top.
STRIP_ICON = "size-6"
```

The entry is the container:

```ruby
# app/components/core/ui/entry_component.rb (in call)
tag.div(class: "@container relative h-full min-w-0", title: tooltip) do
```

And the two methods of the strip:

```ruby
# app/components/core/ui/entry_component.rb (replace status_strip and status_chip)
def status_strip
  return if @statuses.empty?

  chips = @statuses.each_with_index.map { |status, index| status_chip(status, index) }
  tag.div(safe_join(chips), class: "flex shrink-0 flex-nowrap items-center gap-1 overflow-hidden")
end

# The entry is a container and decides by its own width what to show. Wide
# enough, a chip has its words; narrower, only the icon; narrower still, only
# the first chip, the most important.
def status_chip(status, index)
  narrowest_hides = ("@max-[9rem]:hidden" if index.positive?)
  if status[:priority]
    pill = render(Core::UI::PriorityComponent.new(level: status[:priority], label: status[:label], compact: false))
    return tag.span(pill, class: narrowest_hides)
  end

  icon = render(Core::UI::IconComponent.new(name: status[:icon], class: "#{STRIP_ICON} shrink-0"))
  word = tag.span(status[:label], class: "hidden @min-[14rem]:inline") unless @compact
  tag.span(safe_join([icon, word].compact), role: "img", "aria-label": status[:label], title: status[:label],
    class: ["inline-flex shrink-0 items-center gap-0.5 text-xs text-base-content/80", narrowest_hides])
end
```

`@container` makes the entry the element that the variants can query.

`@min-[14rem]:inline` on the word reads "from 14rem of container up, show", and the word is `hidden` otherwise; `@max-[9rem]:hidden` on every chip after the first reads "up to 9rem, hide". The numbers are the width of the entry itself, in `rem`, so they follow the user's font size.

And every chip is a `role="img"` with its label as name, in every width, so the word is there for a screen reader even when it is not drawn.

A container needs a width that comes from outside, from its parent, never from its content. The entries are in blocks of a list, cells of a table and boxes with a width of their own, so they have one.

The priority pill moves to the regular size so that it matches the 24-pixel icons. The pill component keeps its small size for other uses.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Open Lookbook and look at **Entry Strip**. In the first box the statuses have their words. In the box of 14.5 rem they still do, and 1 rem less takes them away, leaving the icons. At 9.5 rem both icons and the pill are there, and at 7.5 rem only the first. The compact box never has words.

Entries look a little larger now in the calendar, the agenda and the lists. Check the shortest and the narrowest cards of the week and the month in the browser.

Commit: `Status strip adapts to its width`.

## 9. Links and the pin in the strip

A list is where a user wants to see, without opening anything, which entries are linked to something, and to set one aside for linking. The strip of step 8 is the place. This step adds to it a chip with a link icon and the number of links, on every entry of every page and view, and, at the end of the line, a small button with a pin that selects the record.

The number is on all the entries because a chip is small enough for any of them, a short box and a cell of the month included. The button is only on the entries that have room: those of the agenda, the rows of the todo list, the untimed strip of the schedule's day and its boxes tall enough to have the time above the title. A box cut to the duration of its entry would clip the button, and a clipped button still takes the keyboard focus. An entry narrower than 26rem leaves the button out too, so that its statuses keep their words: every status, the check and the pin need about 21rem in English and 25rem in Italian. The week and the month have none. A user who wants to select a record from there opens it, and the dialog has "Select this record".

The names of the linked records are not on the entry: they are in the dialog, one click away.

Start with the tests.

In `test/components/core/ui/entry_component_test.rb`, in `describe "statuses"`, a status to work with:

```ruby
# test/components/core/ui/entry_component_test.rb (in describe "statuses", after urgent)
let(:links) { {icon: :link, label: "2 links", count: 2} }
```

And two examples, before the one about the very narrow entry:

```ruby
# test/components/core/ui/entry_component_test.rb (new examples in describe "statuses")
it "puts the number of a status that has one next to its icon, and the word when there is room" do
  render_inline(entry(statuses: [links]))
  assert_selector "span[role=img][aria-label='2 links'] span[class~='@min-[14rem]:hidden']", text: "2"
  assert_selector "span[role=img][aria-label='2 links'] span.hidden[class~='@min-[14rem]:inline']", text: "2 links"
end

it "shows only the number of such a status in a compact entry" do
  render_inline(entry(statuses: [links], compact: true))
  assert_selector "span[role=img][aria-label='2 links']", text: "2"
  assert_no_text "2 links"
end
```

And a block at the end of the `describe`:

```ruby
# test/components/core/ui/entry_component_test.rb (new block, at the end of the outer describe)
describe "commands" do
  def pin = "<button id=pin>Pin</button>".html_safe

  it "draws them at the end of the line of the statuses, above the link that covers the entry" do
    render_inline(entry(statuses: [{icon: :minus_circle, label: "Abandoned"}])) { |component| component.with_commands { pin } }
    assert_selector "div.flex-nowrap:has(span[role=img]):has(div.relative.z-10.ms-auto button#pin)"
  end

  it "draws the line for them even with no check and no status" do
    render_inline(entry) { |component| component.with_commands { pin } }
    assert_selector "div.flex-nowrap button#pin"
  end

  it "leaves them out below 26rem, where the statuses need the room" do
    render_inline(entry) { |component| component.with_commands { pin } }
    assert_selector "div.hidden[class~='@min-[26rem]:flex'] button#pin"
  end
end
```

In `test/components/core/ui/select_button_component_test.rb`, two examples at the end, from the copy in [`files/`](../files/11-links/test/components/core/ui/select_button_component_test.rb): "can be a small button with only an icon, named for a reader and in a tooltip", and "fills the icon and highlights the button when the record is selected".

Copy [`test/controllers/link_chips_test.rb`](../files/11-links/test/controllers/link_chips_test.rb). It checks that the number is on the entries of every page and view, that it counts only the ends that are not in the trash, that a record without links has no chip, that full entries have the button and say "Unselect" once selected, that a box cut to its duration, the week and the month have none, that another user's links never count, and that a page with forty more linked todos asks the same number of questions as before.

Three tests that count queries now have a second one to count. The index reads the records at the other end of the links of the page, once, however many entries there are. In [`calendars_controller_test.rb`](../files/11-links/test/controllers/planner/calendars_controller_test.rb) and [`agendas_controller_test.rb`](../files/11-links/test/controllers/planner/agendas_controller_test.rb), the example "reads a month of 200 events with one query on planner_items, and one for the records its links lead to" expects two queries. In [`schedules_controller_test.rb`](../files/11-links/test/controllers/planner/schedules_controller_test.rb), so does "makes one query for the items of the page and one for the records its links lead to". Change the name and the number in each. What they prove is unchanged: 200 events are not 200 queries.

In `test/system/links_test.rb`, put back the block `describe "in the strip of the entries"`: selecting a todo from its row and linking another record to it, no pin on a row narrower than 26rem, the number on an untimed task of the schedule with its list in the dialog, and axe in both themes at both widths with long titles.

Then the previews.

In `test/components/previews/core/ui/entry_component_preview.rb` two examples, `with_link_count` and `with_link_count_compact`, that show the link icon with its number in a full and in a compact entry.

In `test/components/previews/core/ui/select_button_component_preview.rb`, `icon_only` and `icon_only_selected`, the pin button not selected and selected.

Copy both files from [`files/`](../files/11-links/test/components/previews/core/ui/).

And a second page of the preview of step 8: in `entry_strip_preview.rb`, the example `options` with its constants, and [`options.html.erb`](../files/11-links/test/components/previews/core/ui/entry_strip_preview/options.html.erb) in `test/components/previews/core/ui/entry_strip_preview/`. It shows the entry in seven situations, each with the record selected and not; the pin appears only in the two at 27rem, the only boxes that leave the entry 26rem inside their border and padding.

Run the tests of the step. They fail.

The icons first. The link is a Heroicons icon like the others. Heroicons has no pin icon (its `map-pin` is a place on a map), so the pin comes from [Tabler Icons](https://tablericons.com/), which is MIT licensed and drawn on the same grid.

In `Core::UI::IconComponent`, add them to `PATHS` and say where the pin comes from in the comment:

```ruby
# app/components/core/ui/icon_component.rb (the comment, and the end of PATHS)
# Heroicons "outline" paths, shared by the shell components; always decorative.
# `pin` is from Tabler Icons (MIT), drawn on the same 24 px grid.
```

```ruby
# app/components/core/ui/icon_component.rb (at the end of PATHS, after chevron_double_down)
link: "M13.19 8.688a4.5 4.5 0 0 1 1.242 7.244l-4.5 4.5a4.5 4.5 0 0 1-6.364-6.364l1.757-1.757m13.35-.622 1.757-1.757a4.5 4.5 0 0 0-6.364-6.364l-4.5 4.5a4.5 4.5 0 0 0 1.242 7.244",
pin: "M15 4.5l-4 4l-4 1.5l-1.5 1.5l7 7l1.5 -1.5l1.5 -4l4 -4M9 15l-4.5 4.5M14.5 4l5.5 5.5"
```

Make sure to add a comma at the end of the `chevron_double_down` line.

The select button learns to be only an icon. In `Core::UI::SelectButtonComponent`, update the comment and the argument, and put the button in a method:

```ruby
# app/components/core/ui/select_button_component.rb (comment, initialize, call and button)
# icon: the name of an icon. The button is then a small square with only the
# icon, filled and highlighted when the record is selected, and it says what it
# does to a screen reader and in a tooltip.
class Core::UI::SelectButtonComponent < ApplicationComponent
  def initialize(entity_id:, selected:, label:, title: nil, in_section: false, size: nil, icon: nil)
    @entity_id = entity_id
    @selected = selected
    @label = label
    @title = title
    @in_section = in_section
    @size = size
    @icon = icon
  end

  def call
    form_with(url: helpers.selection_path, method: (@selected ? :delete : :post)) do
      safe_join([
        hidden_field_tag(:entity_id, @entity_id, id: nil),
        (hidden_field_tag(:in_section, "1", id: nil) if @in_section),
        button
      ].compact)
    end
  end

  private

  def button
    return render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary, size: @size)) { text } unless @icon

    name = [@label, @title].compact.join(" ")
    render(Core::UI::ButtonComponent.new(type: :submit, variant: (@selected ? :primary : :secondary), size: :xs, square: true, "aria-label": name, title: name)) do
      render(Core::UI::IconComponent.new(name: @icon, class: "size-4", **(@selected ? {fill: "currentColor"} : {})))
    end
  end

  def text = @title ? safe_join([@label, tag.span(" #{@title}", class: "sr-only")]) : @label
end
```

The state is not only in the fill of the icon: the button is highlighted, the name says "Unselect" instead of "Select", and the form sends a `DELETE` instead of a `POST`. The icon has no word, so the name is the label and the title of the record together: "Select Pay the rent".

The entry. In `Core::UI::EntryComponent`, add to the description:

```ruby
# app/components/core/ui/entry_component.rb (the end of the comment of statuses, and commands)
# they are wide enough. A status can have a count:, a number that goes next to
# the icon when the word is not shown.
#
# commands: small buttons at the end of the same line, above the link that
# covers the entry. The page decides which entries get them. An entry narrower
# than 26rem does not show them: the statuses keep the room, and every command
# is also on the record's own page.
```

Declare the slot, after `renders_one :check`:

```ruby
# app/components/core/ui/entry_component.rb (after renders_one :check)
renders_one :commands
```

The line exists also for an entry that has commands and nothing else, and draws them at its end:

```ruby
# app/components/core/ui/entry_component.rb (in lead)
return unless check? || @statuses.any? || commands?

tag.div(safe_join([check_above, status_strip, commands_end].compact), class: "flex flex-nowrap items-center gap-1 overflow-hidden")
```

```ruby
# app/components/core/ui/entry_component.rb (before status_strip)
# The commands stay above the link that covers the whole entry, so they can be
# used, and go to the end of the line. Below 26rem they are not drawn at all
# (display: none), so they cannot take the keyboard focus either.
def commands_end = (tag.div(commands, class: "relative z-10 ms-auto hidden shrink-0 items-center gap-1 @min-[26rem]:flex") if commands?)
```

The entry is the container of its own width, as for the words of the statuses: `@min-[26rem]:flex` shows the commands only from 26rem up.

And the chip draws the number. In `status_chip`, the last lines, and a method after it:

```ruby
# app/components/core/ui/entry_component.rb (end of status_chip, and status_words)
  icon = render(Core::UI::IconComponent.new(name: status[:icon], class: "#{STRIP_ICON} shrink-0"))
  tag.span(safe_join([icon, *status_words(status)]), role: "img", "aria-label": status[:label], title: status[:label],
    class: ["inline-flex shrink-0 items-center gap-0.5 text-xs text-base-content/80", narrowest_hides])
end

# Next to the icon: the number, when there is one and the word is not shown,
# and the word when there is room for it.
def status_words(status)
  return [status[:count]].compact if @compact

  [(tag.span(status[:count], class: "@min-[14rem]:hidden") if status[:count]),
    tag.span(status[:label], class: "hidden @min-[14rem]:inline")].compact
end
```

A compact entry has only the number. Any other has both, and the container decides which one shows: the number up to 14 rem, the word from there.

The helpers that make the chip and the button, in `Core::LinksHelper`, before `link_detail`:

```ruby
# app/helpers/core/links_helper.rb (before link_detail)
# How many links a row has, for the strip of statuses of its entry: the chip
# {icon:, label:, count:}, or nothing without links (or on a page that did not
# read them, in `@link_index`: a Core::LinkIndex of the ids of the rows).
#
# Only the ends that are not in the trash count.
def link_status(item)
  return unless @link_index

  count = @link_index.ends_of(item.id).count { |link_end| !link_end.trashed? }
  {icon: :link, label: t("core.ui.entry.links", count:), count:} if count.positive?
end

# The button that sets a record aside to link it, small and with only an icon,
# for the end of the strip of an entry.
def select_command(item)
  selected = current_selection.include?(item.id)
  label = selected ? t("core.ui.links_section.unselect_short") : t("core.ui.links_section.select_short")
  render(Core::UI::SelectButtonComponent.new(entity_id: item.id, selected:, label:, title: item.title, icon: :pin))
end
```

Every page builds its entries with `entry_attributes`, which now carries the button, and `entry_statuses` ends with the chip. In `Planner::EntriesHelper`:

```ruby
# app/helpers/planner/entries_helper.rb (in entry_attributes)
statuses: entry_statuses(item),
commands: select_command(item)
```

```ruby
# app/helpers/planner/entries_helper.rb (in entry_statuses)
(item.normal? ? nil : {priority: item.priority.to_sym, label: priority_name(item.priority)}),
link_status(item)
```

The links come last, so they are the first chip to go when there is no room.

The components that draw entries decide who gets the commands. The month has no room and drops them; the agenda draws them:

```ruby
# app/components/core/ui/month_grid_component.rb (in render_entry)
render(Core::UI::EntryComponent.new(**attributes.except(:check, :from, :to, :commands))) do |entry|
```

```ruby
# app/components/core/ui/agenda_list_component.rb (in render_entry)
render(Core::UI::EntryComponent.new(**attributes.except(:check, :from, :to, :commands))) do |entry|
  entry.with_check { attributes[:check] } if attributes[:check]
  entry.with_commands { attributes[:commands] } if attributes[:commands]
```

The time grid draws them for an entry that is not compact: the untimed strip, and the boxes of the day view that are three rows tall or more.

```ruby
# app/components/core/ui/time_grid_component.rb (replace render_entry)
# Only an entry that is not compact has the commands: a box cut to the
# duration of its entry would clip the buttons, and a clipped button still
# takes the keyboard focus.
def render_entry(attributes, compact: !single_day?)
  render(Core::UI::EntryComponent.new(**attributes.except(:check, :from, :to, :commands), compact:)) do |entry|
    entry.with_check { attributes[:check] } if attributes[:check]
    entry.with_commands { attributes[:commands] } if attributes[:commands] && !compact
  end
end
```

And the todo rows, in `Planner::TodosHelper#todo_entry`:

```ruby
# app/helpers/planner/todos_helper.rb (in todo_entry)
render(Core::UI::EntryComponent.new(**attributes.except(:check, :from, :to, :commands), show_time: false)) do |entry|
  entry.with_check { attributes[:check] } if attributes[:check]
  entry.with_commands { attributes[:commands] } if attributes[:commands]
```

Each page that lists entries reads the links of all of them, once. In each controller, after the entries are read:

```ruby
# app/controllers/planner/calendars_controller.rb and agendas_controller.rb (in show, after @events_by_day)
@link_index = Core::LinkIndex.new(@events_by_day.values.flatten.map(&:id))
```

```ruby
# app/controllers/planner/schedules_controller.rb (in show, after @tasks_by_day)
@link_index = Core::LinkIndex.new(@tasks_by_day.values.flatten.map(&:id))
```

```ruby
# app/controllers/planner/todos_controller.rb (in index, after @moved_id)
@link_index = Core::LinkIndex.new(@todos.map(&:id))
```

The index is three queries however many entries a page has, and a page that does not set `@link_index` shows no chip, which is the case of every other page that lists items.

The texts, in `config/locales/core/en.yml`. Under `core.ui.entry`:

```yaml
# config/locales/core/en.yml (under core.ui.entry)
links:
  one: "%{count} link"
  other: "%{count} links"
```

And merged into `core.ui.links_section`:

```yaml
# config/locales/core/en.yml (merge into core.ui.links_section)
select_short: Select
unselect_short: Unselect
```

Copy the Italian twins and normalize.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Open the todo list, link two of the todos to something with "Add link", and reload.

Each linked row has the link icon with its number, wider with "2 links", and at the end of the line a pin. Press the pin: the bar appears at the top, and the pin is filled and highlighted.

Open the agenda, the calendar and the schedule, in every view: the number is on every linked entry, and the pin only where it fits.

Open Lookbook: `entry_strip`, `options` shows the situations side by side.

Commit: `Link count and select button in the entry strip`.

## 10. Show in Calendar, Schedule or Todos

A link row shows a title that leads to the record's page. A user who wants to see where the record lives, in which day of which view, has no way to.

This step adds a small button to each link row, "Show in Schedule", and the same on a record's own page, "Show in Calendar". It leaves the dialog if it was in one.

It also settles a loose end of step 6: the titles in the selection bar open the record in its dialog, with all its buttons, "Show in" included, on the pages that have one, and lead to the page and view that hold the record on the others. The bar then works as a place to keep one or two records at hand while the user works on others.

Where a kind lives is a fact about its module, so it goes in the manifest: a function from a record to an address, and the name of that place.

Start with the tests.

In `test/models/core/modules_test.rb`, put back the example "tells where each kind lives: its page and view around the record, by default", from the copy in `files/`. It checks the address of an event (`/planner/calendar?date=2026-10-07&view=day`), a task (`/planner/schedule?date=2026-10-07&view=day`) and a todo (`/planner/todos`), and the three names.

Right after it, put back "tells in which dialog each kind opens": the three kinds say `item-dialog-frame`, and `Core::LinkableKind.dialog_frame_of` finds it for a record.

In `test/components/core/ui/links_section_component_test.rb`, put back "has a link to the page that holds each other end, in its own view, leaving the dialog when there is one" and "has none for an end in the trash, which has no page".

In `test/controllers/planner/shared_item_pages.rb`, in the block `describe "showing"`, before the example "shows no notes section without notes":

```ruby
# test/controllers/planner/shared_item_pages.rb (in describe "showing")
it "has a link to the page and view that hold it" do
  get polymorphic_path(sample)
  home = Core::Modules.linkable_kind(sample.for_links.kind).home.call(sample)
  assert_select "a[href='#{home}'][data-turbo-frame=_top]", text: /Show in/
end
```

In `test/components/core/ui/selection_bar_component_test.rb`, put back the two examples about where the links lead: "opens each record in the dialog of its kind, on a page that has it" and "leads to the page and view that hold each record, on a page without that dialog".

In `test/system/links_test.rb`, put back the block `describe "going to the page that holds a record"`, the last one. It has three more examples, for the bar: a selected record opens in the dialog on a page that has one, with "Show in Calendar" among its buttons; on a page with no dialog (the trash) the link leads to the page and view that hold the record; and what is changed in the dialog, a title, shows in the bar once the dialog closes.

Run the tests of the step. They fail.

The kind gets three more fields. In `Core::LinkableKind`:

```ruby
# app/models/core/linkable_kind.rb
# What a module tells Core about one kind of record that can be linked.
#
# key: unique across modules, the word that travels in requests.
# label_key: the locale key of the kind's name, with one/other forms.
# scope: user -> the user's kept records of the kind. Its table has a `title`
# column, which is what the picker searches.
# new_route: the path helper of the kind's new form, or nil when the kind
# cannot be created from a record.
# home: record -> the address of the page and view that hold the record, and
# home_label_key names it ("Show in Calendar"). A link leads there.
# dialog_frame: the id of the Turbo Frame that shows a record of the kind in a
# dialog, on the pages that have one. A link aimed at it opens the record
# there, and follows the link to the record's page on a page without it.
Core::LinkableKind = Data.define(:key, :label_key, :scope, :new_route, :home, :home_label_key, :dialog_frame) do
  def initialize(key:, label_key:, scope:, new_route: nil, home: nil, home_label_key: nil, dialog_frame: nil) = super

  # [what to say, where it leads] for a record, or nil when its kind does not
  # say where it lives.
  def self.home_of(record)
    kind = Core::Modules.linkable_kind(record.for_links.kind)
    [I18n.t(kind.home_label_key), kind.home.call(record)] if kind&.home && kind.home_label_key
  end

  # The frame to aim a link to the record at, or nil when its kind has none.
  def self.dialog_frame_of(record) = Core::Modules.linkable_kind(record.for_links.kind)&.dialog_frame
end
```

All three are optional, so a module that does not say where its records live, or has no dialog, still works. `home_of` and `dialog_frame_of` find a record's kind in the registry, which is how Core can ask without naming a class.

The Planner says where each of its kinds lives. In `app/models/planner/manifest.rb`, the block of `linkable_kinds`:

```ruby
# app/models/planner/manifest.rb (the linkable_kinds block)
linkable_kinds: %w[event task todo].map do |key|
  klass = Planner::Item.sti_class_for("Planner::#{key.camelize}")
  routes = Rails.application.routes.url_helpers
  # The page around the record's day, in the view every device has (the day).
  # A todo has no day: its list is the page.
  homes = {
    "event" => ->(item) { routes.planner_calendar_path(view: "day", date: item.day.iso8601) },
    "task" => ->(item) { routes.planner_schedule_path(view: "day", date: item.day.iso8601) },
    "todo" => ->(_item) { routes.planner_todos_path }
  }
  Core::LinkableKind.new(
    key:,
    # i18n-tasks-use t("planner.link_kinds.event")
    # i18n-tasks-use t("planner.link_kinds.task")
    # i18n-tasks-use t("planner.link_kinds.todo")
    label_key: "planner.link_kinds.#{key}",
    scope: ->(user) { klass.owned_by(user).kept },
    new_route: :"new_planner_#{key}_path",
    home: homes.fetch(key),
    # i18n-tasks-use t("planner.link_homes.event")
    # i18n-tasks-use t("planner.link_homes.task")
    # i18n-tasks-use t("planner.link_homes.todo")
    home_label_key: "planner.link_homes.#{key}",
    dialog_frame: Planner::ItemDialog::FRAME_ID
  )
end
```

The day view is the one every device has: the week and the month need room that a phone does not give. The dialog frame is the one the calendar, the agenda, the schedule and the todo list already open records in.

The index's ends can say it:

```ruby
# app/models/core/link_index.rb (in End, after day)
# [label, address] of the page that holds the record, when its kind says
# where it lives.
def home = Core::LinkableKind.home_of(record)
```

A link row gets a button, in front of "Change". In `Core::UI::LinksSectionComponent`, the actions:

```ruby
# app/components/core/ui/links_section_component.rb (replace actions, add show_button)
  def actions(link_end)
    tag.div(class: "flex shrink-0 flex-wrap items-center gap-2") do
      safe_join([show_button(link_end), change_button(link_end), remove_button(link_end)].compact)
    end
  end

  # To the page that holds the other end, in its own view. `_top` leaves the
  # dialog when the section is in one. An end in the trash has no page.
  def show_button(link_end)
    return if link_end.trashed?

    label, href = link_end.home
    return unless href

    render(Core::UI::ButtonComponent.new(variant: :secondary, size: :xs, href:, data: {turbo_frame: "_top"})) do
      safe_join([label, tag.span(" #{link_end.label}", class: "sr-only")])
    end
  end
```

`data-turbo-frame="_top"` makes the link leave the dialog's frame and load the whole page.

The selection bar opens a record in its dialog, on a page that has one. The bar is in the layout of every page, so it has to be told which dialogs the page has.

The helper that draws the dialog says it, in `app/helpers/planner/items_helper.rb`:

```ruby
# app/helpers/planner/items_helper.rb (replace item_dialog)
# The dialog the item pages open in, on every page that lists items.
#
# It tells the layout which frame the page has, for the selection bar.
def item_dialog
  content_for(:dialog_frames, "#{Planner::ItemDialog::FRAME_ID} ")
  render(Core::UI::FrameDialogComponent.new(id: Planner::ItemDialog::ID, frame_id: Planner::ItemDialog::FRAME_ID))
end
```

A page is drawn before its layout, so the layout can read what the page provided. In `app/views/layouts/application.html.erb`, give the bar the list:

```erb
<%# app/views/layouts/application.html.erb (the bar) %>
<%= render Core::UI::SelectionBarComponent.new(entries: current_selection.entries, dialog_frames: content_for(:dialog_frames).to_s.split) if authenticated? %>
```

In `Core::UI::SelectionBarComponent`, the component takes it, and the link is chosen by what the page has:

```ruby
# app/components/core/ui/selection_bar_component.rb (the initializer, the link in item, and two methods)
# dialog_frames: the ids of the frames of dialog the page has. A record whose
# kind opens in one of them opens there.
def initialize(entries:, dialog_frames: [])
  @entries = entries
  @dialog_frames = dialog_frames
end
```

```ruby
# app/components/core/ui/selection_bar_component.rb (in item, replace the link)
link_to(title, destination(entity.record), class: "link inline-flex items-center min-h-6 wrap-anywhere", data: {turbo_frame: frame_for(entity.record)}),
```

```ruby
# app/components/core/ui/selection_bar_component.rb (private, before actions)
# The frame of dialog that shows the record, when the page has it.
def frame_for(record)
  frame = Core::LinkableKind.dialog_frame_of(record)
  frame if @dialog_frames.include?(frame)
end

# On a page that has the dialog of the record's kind, the record's page, which
# opens in that dialog with all its buttons. On any other page, the page and
# view that hold the record, or its own page when its kind does not say.
def destination(record)
  return helpers.polymorphic_path(record) if frame_for(record)

  _label, home = Core::LinkableKind.home_of(record)
  home || helpers.polymorphic_path(record)
end
```

On a page that has the dialog, the link is aimed at the dialog's frame and opens the record there, with its buttons: edit, "Show in Calendar", the Links section, and the rest. On a page that has none, such as the trash or Settings, the link goes to the page and view that hold the record, which is what "Show in Calendar" would do. Nothing in Core names the dialog or the pages: the kind says which frame it is and where it lives, and the page says which frames it has.

What the bar shows is read from the database each time a page is drawn, and a change made in the dialog refreshes the page behind, so the new title appears in the bar by itself. A record sent to the trash leaves the bar at the same refresh.

A record's own page has the same button, among its buttons. In `Core::LinksHelper`, before `link_detail`:

```ruby
# app/helpers/core/links_helper.rb (before link_detail)
# A record's own way to the page and view that hold it ("Show in Calendar").
# It leaves the dialog when the record is shown in one.
def link_home_button(record)
  label, href = Core::LinkableKind.home_of(record)
  render(Core::UI::ButtonComponent.new(variant: :secondary, href:, data: {turbo_frame: "_top"})) { label } if href
end
```

In `app/views/planner/items/_show_content.html.erb`, in the `div` of the buttons, after the edit button:

```erb
<%# app/views/planner/items/_show_content.html.erb (in the div of the buttons, after the edit button) %>
<%= link_home_button(item) %>
```

The texts, in `config/locales/planner/en.yml`, under `planner`:

```yaml
# config/locales/planner/en.yml (under planner)
link_homes:
  event: Show in Calendar
  task: Show in Schedule
  todo: Show in Todos
```

Copy the Italian twins (from `planner/it.yml`) and normalize.

Like the names of the kinds, these keys are built outside `t()`: the three hints above `home_label_key:` in the manifest mark them as used.

Run the tests of the step again. They pass. Optionally, run `bin/ci`.

Open a task whose links include an event (link one with "Add link" if none has): the row has "Show in Calendar". Press it, from the page and from the dialog: the calendar's day view of the event's day opens, and the dialog is gone. On the event's own page, "Show in Calendar" does the same for the event itself.

Select an event, go to the todo list and press the event's title in the bar: it opens in the dialog, over the list. Press "Show in Calendar" there: the calendar opens at the event's day. Do the same from the trash page: the title opens the calendar at the event's day.

Commit: `Show in Calendar, Schedule or Todos from a record, its links and the selection bar`.

## 11. Final checks

Run `bin/ci`.

The checks below create links and records and put some in the trash. They give the same results from a development database in its seeded state, so it is a good idea to reset it first. Stop the server if it is running: the reset replaces the database file, and a running server keeps using the old one. The reset deletes every record, so skip it if you want to keep your data, and expect that some checks need adjusting.

```bash
bin/rails db:reset
```

Start the server again, then do what the tests cannot:

- Sign in as `demo-user@example.com` and open an event, a task and a todo. Each has a Links section with "Links (0)" and the buttons "Add link", "Select this record" and "New linked: Event", "New linked: Task", "New linked: Todo".
- Press "Add link" on the event. Search with part of a todo's title, press "Link ..." on the result. The section shows the todo, with its kind and status, and "Linked to ..." appears: at the top of the page, or in the status line of the section in the dialog. Focus is on the heading: press Tab and it goes to the first control of the section.
- Make records whose titles contain `%`, `_` and `\` (for example "50% off", "snake_case" and "a\b"), then search with each character. Each finds only the titles that contain it.
- In the Links section, press "Change" on the link, search for a task and press its button: the link now goes to the task. Press "Remove link to ...": it is gone at once, with a status line, and nothing to confirm.
- Open the same event from the agenda: the Links section is in the dialog. Add and remove a link in it. The dialog stays open, the status line shows, and the page behind has not moved.
- Move a linked task to the trash and open the event: the task is last in the list, struck through, with "in the trash" and a link to the trash. The count in the heading does not include it. Restore the task: it is back as it was.
- Open the todo list with two linked todos: each linked row has the link icon with its number, and a pin at the end of the line. Open the schedule at a day with an untimed task that has links: the same. Open the week and the month: the number is there, the pin is not. Narrow the window to 320 pixels: the todo rows keep their statuses and lose the pin, which is still on the record's own page as "Select this record".
- Press the pin on a row: the bar appears at the top with the title and a button named "Unselect ...". Open another record: "Link to selected: ..." is there. Press it: the link is made and the selection stays. Now select two records that are not linked to each other: the bar offers "Link these two". Press it: the link is made and the bar is gone. Select a third: "Two records are already selected. Unselect one first."
- Select a record, move it to the trash from another tab, and reload: it is gone from the bar.
- Select an event and go to the todo list: press the event's title in the bar. It opens in the dialog, with "Show in Calendar" among its buttons. Edit its title and save: the bar shows the new title. Do the same on the trash page: the title opens the calendar at the event's day.
- Press "New linked: Task" on an event. The form has the event's title. Save: the task is in the schedule and in the event's links. Do it from the dialog: the form replaces the details in the dialog, and saving closes it.
- Press "Show in Schedule" on the row of a task, from a page and from a dialog. The schedule's day view opens at the task's day and the dialog is gone.
- Use only the keyboard on an event with links: skip link, menu, the buttons, the section's buttons, the picker's tabs, the search, the results. Every stop has a visible outline.
- Look at a record with a 255-character title among its links, at 320 pixels, in both themes: the rows, the picker, the strip of a todo row and the bar wrap or are cut short, and nothing makes the page scroll sideways.
- Open Lookbook: the links section (`default`, `with_end_in_the_trash`, `long_title`, `with_selection`, `selected`, `empty`, `with_notice`), the selection bar, the select button (`icon_only`, `icon_only_selected`), the panel, the entry (`with_link_count`) and the entry strip (`widths`, `options`).
- Open the browser's console on a record, the todo list and the schedule: no Content Security Policy errors.

What these tests and this list cannot say is how a screen reader announces the status line, the move of focus to the heading and the names of the buttons ("Remove link to ...", "Unselect ..."). Try it with one if you can.

## Checkpoint

Where you are: [`files/11-links/`](../files/11-links/) holds the 85 files of this chapter.

`bin/ci` passes.

Any two of a user's records can be linked: by searching from either one, from a selection of two, or by creating a new record from the first. The links show on the record, in the page and in the dialog, with the record in the trash said in words, and as a number on every entry of the calendar, the agenda, the schedule and the todo list.

Next: [Chapter 12](12-recurrence.md) adds recurrence.
