# 9 - Trash

This chapter changes what "Delete" means. Deleting an event, a task or a todo no longer destroys it: it moves to the "trash", where it stays for 30 days. In those 30 days the user can look at it and restore it. After that a job removes it for good.

The trash is private. Users see only their own, with a page that lists what is in it and lets them restore items one at a time or empty the whole trash.

The same chapter handles removing users. An administrator can deactivate users, who then cannot sign in but keep their data, and reactivate them later. Behind a configuration option, an administrator can also delete deactivated users and all their data for good.

At the end, "Trash" is in the sidebar with the number of things in it, and a click leads to a page with one card for each module that has a trash. Today there is one: the Planner.

## What you will have at the end

- `Core::SoftDeletable`, a concern that gives the entity a `deleted_at` column and the scopes and methods around it (`kept`, `trashed`, `trash`, `restore`, `purge_expired`), and the `kept` and `trashed` scopes on every record that is an entity.
- Every list and every lookup of items asking for the items that are not in the trash.
- Delete on every page: the same button, now moving the item to the trash. A "Delete" button on each row of the todo list and a "Delete all done" button, both with a confirmation.
- `Planner::Trash`, the Planner's view of its trash, and its page: tabs by kind with their counts, a row for each trashed item with a Restore button, "Empty trash", pagination.
- `Core::UI::RowListComponent`, `Core::UI::CardLinkComponent`, `Core::UI::CardGridComponent` and `Core::UI::BadgeComponent`, four generic components.
- A trash source in the module manifest, so that Core can show a page of cards, one for each module, without knowing any module by name, and a "Trash" entry in the sidebar with a count.
- `Core::PurgeTrashJob`, a recurring job that removes what has been in the trash for more than 30 days, with a schedule that an environment variable can change.
- Deactivation and reactivation of users, and hard delete of deactivated users behind an option.
- Demo data in the trash.
- Tests for all of it, including accessibility checks in both themes and checks at 320 pixels.

## The files for this chapter

Every file this chapter adds or changes is in [`files/09-trash/`](../files/09-trash/), at the same path it has in the application: 106 files. The text shows the parts that teach something and links the locale files and most tests. When in doubt, compare your file with the copy there.

The migration file names in the directory carry the timestamps of the original application. Yours will have the timestamps of the day you generate them.

Several files grow over two or more steps: the locale files, the routes, the admin users page and its tests. The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter.

The Italian texts: the first time a step adds texts, copy their Italian twins from [`it.yml`](../files/09-trash/config/locales/planner/it.yml) (or the one in `core/`, where the step says so) into your own file, and run `bundle exec i18n-tasks normalize`.

The twins have the same names as the English keys.

## Decisions of this chapter

- The trash state lives on the entity, not on the records. The entity is the row that every user-facing record has in `core_entities` (chapter 5), so one column, `deleted_at`, covers the records of every module, and the job that purges the trash is one statement that does not know any module.
- There is no `default_scope`. A query that lists items says so with `.kept`, and the trash asks for `.trashed`. A default scope hides things from queries that did not ask, and it is the first thing everyone fights with later. The price is that every list must remember to ask, so one test visits every page and checks.
- Trashing skips validations and leaves `updated_at` alone. A record that went invalid with old data can still be trashed and restored, and "last edited" stays true.
- A trashed item is gone for every page except the trash: show, edit, update, delete, tick and state change answer "not found". Restoring changes `deleted_at` and nothing else.
- A trashed todo keeps its position in the list. Moving a todo goes over trashed neighbors, and the message "moved to position 3 of 4" counts only the todos in view.
- The word is "Delete" everywhere, and the confirmation says that the item goes to the trash for 30 days. The word "Clear" is not used: it sounds like unticking a done checkbox.
- Done todos are cleared by "Delete all done", and any todo by its own "Delete" button. Todos keep no history, so a pile of done ones is clutter, but a mistaken delete must be undoable. Both go to the trash and both ask for confirmation.
- "Empty trash" empties the whole trash of the user, whatever tab is open, and the confirmation says how many items go. There is no permanent delete for a single item: restore, empty or wait.
- A module tells Core about its trash through its manifest. Core's page is a grid of cards, one for each module, and the sidebar shows only the total, because its job is to answer "do I have a reason to click here?".
- The trash is purged by `delete_all` on the expired entities: no callbacks and no renumbering of positions. The database cascade removes the records, and later the links between them.
- The purge runs every hour by default, so a computer that is off at night still purges. `HOME_OFFICE_PURGE_SCHEDULE` replaces the schedule.
- Deactivating users ends their sessions and refuses their sign in with the same message as a wrong password, so nothing says that the account exists. The last active administrator cannot be deactivated, and nobody deactivates themselves.
- Hard delete of users is off unless `HOME_OFFICE_ENABLE_HARD_DELETE` is `1` or `true`. Even with the option on, only a deactivated user can be deleted.

---

## 1. Soft delete on the entity

A trashed item is an entity with a date in `deleted_at`. An entity that is not in the trash has nothing there.

Start with the tests.

Copy [`test/models/core/soft_deletable_test.rb`](../files/09-trash/test/models/core/soft_deletable_test.rb).

It checks that:

- `kept` and `trashed` split the table in two, and neither is a default scope,
- trashing sets `deleted_at` without touching `updated_at`, and restoring clears it,
- an entity trashed 30 days ago, less a second, is kept, and one trashed 30 days ago, plus a second, can be purged,
- `purge_expired` deletes only the expired ones, answers how many, and takes their records along,
- the same scopes work through a record: `Planner::Item.kept` and `Planner::Item.trashed`,
- a record that no longer passes validation can still be trashed,
- reading the trash state of a record without its entity loaded raises.

The last one pins a decision:

```ruby
# test/models/core/soft_deletable_test.rb (one example)
it "does not read the trash state without the entity preloaded (strict loading)" do
  _ { Planner::Item.find(item.id).deleted_at }.must_raise ActiveRecord::StrictLoadingViolationError
end
```

The application loads records with strict loading on, so a page that reads `item.deleted_at` without having loaded the entity fails loudly instead of asking the database once for each row. The test is there so that nobody "fixes" it later by turning strict loading off.

Then add an example to the test of the entities table. Copy [`test/db/core_entities_constraints_test.rb`](../files/09-trash/test/db/core_entities_constraints_test.rb). It gains one example: the two indexes of the next migration exist and are partial.

Run both files:

```bash
bin/rails test test/models/core/soft_deletable_test.rb test/db/core_entities_constraints_test.rb
```

They fail: `Core::SoftDeletable` does not exist, and neither does the column.

Generate the migration and replace its contents:

```bash
bin/rails generate migration AddDeletedAtToCoreEntities
```

```ruby
# db/migrate/20261009173000_add_deleted_at_to_core_entities.rb
class AddDeletedAtToCoreEntities < ActiveRecord::Migration[8.1]
  def change
    add_column :core_entities, :deleted_at, :datetime
    # Partial: only the trash is ever searched by this column, and most entities are not in it.
    add_index :core_entities, [:user_id, :deleted_at], name: "index_core_entities_trash", where: "deleted_at IS NOT NULL"
    add_index :core_entities, :deleted_at, name: "index_core_entities_purge", where: "deleted_at IS NOT NULL"
  end
end
```

Two questions are asked of the trash. "What is in the trash of this user?" is answered by the first index. "What has been there for too long?" is answered by the second, for everybody at once. A partial index holds only the rows that match its `where`, so both stay as small as the trash, however many entities there are.

Run `bin/rails db:migrate`, then `bin/rails db:rollback` and `bin/rails db:migrate` again. `db/schema.rb` must be the same as after the first migration.

Now the concern:

```ruby
# app/models/core/soft_deletable.rb
# Entities that go to a trash first.
#
# They are purged after RETENTION. There is no default scope: every query says
# what it wants.
module Core::SoftDeletable
  extend ActiveSupport::Concern

  RETENTION = 30.days

  included do
    scope :kept, -> { where(deleted_at: nil) }
    scope :trashed, -> { where.not(deleted_at: nil) }
    scope :purgeable, ->(now = Time.current) { trashed.where(deleted_at: ...(now - RETENTION)) }
  end

  class_methods do
    # Purges what has been in the trash too long.
    #
    # Uses delete_all: no callbacks and no renumbering. The database cascade
    # removes the records and their links.
    def purge_expired(now = Time.current) = purgeable(now).delete_all
  end

  def trashed? = deleted_at.present?

  # Moves the entity to the trash.
  #
  # Skips validations on purpose: a record that went invalid with old data can
  # still be trashed and restored.
  def trash = update_columns(deleted_at: Time.current)

  def restore = update_columns(deleted_at: nil)
end
```

The scopes are explicit. `purgeable` takes the moment as an argument, so a test can ask what would be "purgeable" at any time.

`update_columns` writes the column and nothing else: no validation, no callbacks, no `updated_at`.

`purge_expired` is a single `DELETE`. Deleting an entity deletes its record by the foreign key cascade of chapter 5, and chapter 11 will make the cascade take the links too, with no change here.

Include it in the entity:

```ruby
# app/models/core/entity.rb
class Core::Entity < ApplicationRecord
  include Core::SoftDeletable

  belongs_to :user
  belongs_to :record, polymorphic: true, foreign_key: :id, foreign_type: :record_type, optional: true
end
```

And give the records what they need. A record has no `deleted_at` of its own: its entity does. In the concern that every record includes, add the scopes and the delegation after the `after_destroy` line:

```ruby
# app/models/core/entity_record.rb (in the included block, after after_destroy)
# Scopes on the trash state.
#
# Explicit, never a default scope. The join is with the entity, which holds the
# state.
scope :kept, -> { joins(:entity).merge(Core::Entity.kept) }
scope :trashed, -> { joins(:entity).merge(Core::Entity.trashed) }
# Trash state of the record.
#
# Delegated to the entity, so the entity must be preloaded (`includes(:entity)`)
# where the state is asked for.
delegate :deleted_at, :trashed?, :trash, :restore, to: :entity
```

`Planner::Item.kept` is now the items whose entity is kept: a join, with the condition of `Core::Entity.kept` merged in. The record's own table needs no column, and the trash methods of the entity are available on the record, so the rest of the application can write `item.trash`.

Because they go through the entity, they need it. `Planner::Item.includes(:entity).find(id).trash` works. `Planner::Item.find(id).trash` raises, by strict loading.

Run `bin/rails test`. Everything passes.

Optionally, run `bin/ci`. It passes.

Commit: `Soft delete on entities`.

## 2. Trashed items stay out of the lists

Nothing hides a trashed item yet. Since there is no default scope, every place that lists items or looks one up must say `.kept`.

The trap is what is easy to forget, so the test goes first: a test that visits every page that shows items, once with a trashed item and once with a kept one.

Fixtures first. Copy these two files:

- [`test/fixtures/planner/items.yml`](../files/09-trash/test/fixtures/planner/items.yml): the file of chapter 8 with five rows at the end, a trashed event, a trashed task, a trashed todo, an event trashed 40 days ago (more than the 30 of the retention) and a trashed event of another user. Each has its own `position`, as the rule of chapter 8 requires.
- [`test/fixtures/core/entities.yml`](../files/09-trash/test/fixtures/core/entities.yml): one more entity for each of them, with a `deleted_at` computed from now.

```yaml
# test/fixtures/core/entities.yml (the first of the five new entities)
trashed_event:
  user: admin
  record_type: Planner::Item
  deleted_at: <%= 2.days.ago.to_fs(:db) %>
```

A fixture entity and its fixture record have the same label, so Rails gives them the same id. Some of the new rows are for later steps: the trash page and the purge job use them too.

Then the tests:

- [`test/integration/trashed_items_hidden_test.rb`](../files/09-trash/test/integration/trashed_items_hidden_test.rb) is the net. It signs in and checks, for the calendar, the agenda, the schedule and the todo list, that the title of a trashed item is not in the page and the title of a kept one is. It also checks that show, edit, update, delete, tick and state change of a trashed event, task or todo answer "not found" and change nothing, and that a todo cannot be moved, or moved next to, a trashed one.
- [`test/models/planner/todo_test.rb`](../files/09-trash/test/models/planner/todo_test.rb) gains a group, "with trashed todos": moving goes over trashed neighbors and ignores them at the ends, `rank` counts only the todos in view, and an urgent new todo goes above the kept ones.
- [`test/controllers/planner/positions_controller_test.rb`](../files/09-trash/test/controllers/planner/positions_controller_test.rb) gains an example: with a trashed todo in front, the notice says "position 2 of 3", not the stored position.

In `test/models/planner/event_test.rb`, the example of `.owned_by` expects the events of one user and not those in the trash. Add `.kept`:

```ruby
# test/models/planner/event_test.rb (the .owned_by example)
titles = Planner::Event.owned_by(users(:other_admin)).kept.pluck(:title)
```

Run `bin/rails test`. The new examples fail, once for every page that forgets.

Add `.kept` at every place that reads items for a person. In the controllers:

```ruby
# app/controllers/planner/agendas_controller.rb
@events_by_day = Planner::Event.owned_by(Current.user).kept.on_days(@period.range).group_by(&:day)
```

```ruby
# app/controllers/planner/calendars_controller.rb
@events_by_day = Planner::Event.owned_by(Current.user).kept.on_days(@period.grid_range).group_by(&:day)
```

```ruby
# app/controllers/planner/schedules_controller.rb
@tasks_by_day = Planner::Task.owned_by(Current.user).kept.on_days(@period.range).group_by(&:day)
```

```ruby
# app/controllers/planner/todos_controller.rb (index)
@todos = Planner::Todo.owned_by(Current.user).kept.in_order
```

```ruby
# app/controllers/planner/completions_controller.rb (update)
item = Planner::Item.owned_by(Current.user).kept.find(params[:item_id])
```

```ruby
# app/controllers/planner/states_controller.rb (update)
item = Planner::Item.owned_by(Current.user).kept.find(params[:item_id])
```

```ruby
# app/controllers/planner/items_controller.rb
def items = item_class.owned_by(Current.user).kept
```

The last one is the lookup of show, edit, update and delete of every kind, so this one change covers all four pages. A trashed item is "not found" there, as an item of another user always was.

The todo has two more places: its list and its place in it. Edit `app/models/planner/todo.rb`:

```ruby
# app/models/planner/todo.rb (above move, and the first line of move)
# Place of the todo among those in view.
#
# Trashed todos keep their position, but they are not counted.
def rank = self.class.where(user_id:).kept.where(position: ..position).count

def move(where)
  list = self.class.where(user_id:).kept.in_order.to_a
  # ...the rest is unchanged
```

A todo in the trash keeps its `position`, so that restoring it needs no renumbering. A list of three kept todos with a trashed one between the first and the second has positions 1, 3 and 4, and the last one is the third in view. `rank` is that number, 3: the todos at or before it, in view.

`move` takes its list from the kept todos, so "up" goes over the trashed one to the next todo in view, and the todo at the top of the list in view is at the top.

`rank` reads `user_id` and not `user`: `user` would load an association, and strict loading refuses.

The positions controller must tell the user the place in view:

```ruby
# app/controllers/planner/positions_controller.rb (the lookups and the notice)
todo = Planner::Todo.owned_by(Current.user).kept.find(params[:todo_id])
```

```ruby
# app/controllers/planner/positions_controller.rb (in update)
flash[:notice] = t(".moved", title: todo.title, position: todo.rank, count: Planner::Todo.owned_by(Current.user).kept.count)
```

```ruby
# app/controllers/planner/positions_controller.rb (in requested_move)
neighbor = Planner::Todo.owned_by(Current.user).kept.find_by(id: value)
```

The last one is the neighbor of a drop. A request that names a trashed todo as its neighbor is refused like one that names another user's todo.

Run `bin/rails test`. Everything passes.

To see that the net works, remove `.kept` from the agenda controller and run `bin/rails test test/integration/trashed_items_hidden_test.rb`. "keeps trashed items off the agenda" fails. Put it back.

There is nothing raw to qualify. `kept` joins `core_entities`, which also has `id` and `user_id` columns, and a query that writes a column name in a SQL string would be ambiguous. Hash conditions (`where(user:)`, `where(position: ...)`) and symbols (`order(:day)`) are qualified by Rails with the table name, and every query of the application so far is made of those. The trash page of step 6 writes one SQL string, and qualifies it.

Optionally, run `bin/ci`. It passes.

Commit: `Trashed items stay out of the lists`.

## 3. Delete moves an item to the trash

Events, tasks and todos share one controller, `Planner::ItemsController`, and one delete flow: a button on the edit page, a confirmation, and the answer (a redirect, or the end of the dialog).

The flow stays. What changes is what `destroy` does, and the words around it.

Start with the tests.

Copy [`test/controllers/planner/shared_item_pages.rb`](../files/09-trash/test/controllers/planner/shared_item_pages.rb).

The example "deletes the item" is replaced by three, which run for events, tasks and todos at once:

```ruby
# test/controllers/planner/shared_item_pages.rb (replaces "deletes the item")
it "moves the item to the trash, and says so" do
  assert_no_difference "item_class.count" do
    assert_difference "item_class.kept.count", -1 do
      delete polymorphic_path(sample)
    end
  end
  assert_redirected_to default_back(sample)
  assert_predicate sample.reload, :trashed?
  assert_match(/trash/, flash[:notice])
end

it "finds nothing to delete the second time" do
  delete polymorphic_path(sample)
  delete polymorphic_path(sample)
  assert_response :not_found
end

it "warns on the edit page that the item goes to the trash for 30 days" do
  get edit_polymorphic_path(sample)
  assert_select "dialog p", text: /trash.*30 days/
end
```

The row stays in the table, and one fewer is in view. The second request finds nothing, because the item is not "kept" any more. The dialog example of the same file, which deleted through the dialog, now ends with `assert_predicate sample.reload, :trashed?` instead of looking for a missing row.

Run `bin/rails test test/controllers/planner`. The delete examples fail.

Edit `app/controllers/planner/items_controller.rb`:

```ruby
# app/controllers/planner/items_controller.rb (destroy)
# Moves the item to the trash.
#
# It is not gone: the trash page restores it and the purge job removes it after
# 30 days.
def destroy
  @item.trash
  return dialog_done(kind_t("deleted")) if in_dialog?

  redirect_to back_path_or_default(@item), notice: kind_t("deleted"), status: :see_other
end
```

```ruby
# app/controllers/planner/items_controller.rb (set_item)
def set_item
  # The entity comes along: trashing goes through it, and strict loading refuses
  # a lazy read.
  @item = items.includes(:entity).find(params[:id])
end
```

`@item.destroy!` was the old line. Delete the comment above it that says the delete is permanent.

`trash` goes through the entity, so the item is loaded with it. That costs one more query on every item page, and lets the delete work with strict loading on.

The words: the button keeps saying "Delete", and the texts around it say what happens now. In `config/locales/planner/en.yml`, under `planner.kinds`, change two keys of each of the three kinds:

```yaml
# config/locales/planner/en.yml (under planner.kinds.event, task and todo)
event:
  delete_warning: "“%{title}” goes to the trash. You can restore it for 30 days."
  deleted: Event moved to the trash.
task:
  delete_warning: "“%{title}” goes to the trash. You can restore it for 30 days."
  deleted: Task moved to the trash.
todo:
  delete_warning: "“%{title}” goes to the trash. You can restore it for 30 days."
  deleted: Todo moved to the trash.
```

Copy the Italian twins of these six keys and normalize.

Run `bin/rails test`. Everything passes.

Run `bin/rails test:system`. The system tests that delete through the dialog use the texts through `I18n.t`, so they follow the new words. They pass.

Start the server, open an event, delete it, and look for it in the agenda: it is gone. Nothing shows it yet, because the trash has no page. Step 6 adds one.

Optionally, run `bin/ci`. It passes.

Commit: `Delete sends items to the trash`.

## 4. Delete one todo, or all the done ones

The delete button lives on the edit page. A todo list is different: it is something the user cleans up often, a row at a time, and the done todos pile up. Todos keep no history, so two actions are on the list itself:

- a **Delete** button on every row, for a todo made by mistake or no longer wanted, done or not,
- a **Delete all done** button in the toolbar, which sends every done todo to the trash.

Both send to the trash and both ask first.

### A row that carries other actions

`Core::UI::ReorderableListComponent` knows rows with a handle and four move buttons. It must not know what else can be done to a row: that is up to the page. A row takes an optional piece of markup, drawn after the move buttons.

Start with the test. Copy [`test/components/core/ui/reorderable_list_component_test.rb`](../files/09-trash/test/components/core/ui/reorderable_list_component_test.rb). It gains one example:

```ruby
# test/components/core/ui/reorderable_list_component_test.rb (the new example)
it "draws the actions a page gives a row after the move buttons, and nothing when it gives none" do
  render_inline(Core::UI::ReorderableListComponent.new(label: "Todo list", empty_text: "Nothing.")) do |component|
    component.with_row(id: "todo_0", item_id: 1, move_url: "#", first: true, last: false, labels: labels("A"), actions: "<button>Extra A</button>".html_safe) { "A" }
    component.with_row(id: "todo_1", item_id: 2, move_url: "#", first: false, last: true, labels: labels("B")) { "B" }
  end
  assert_selector "li#todo_0 [role=group] ~ button", text: "Extra A"
  assert_no_selector "li#todo_1 button", text: "Extra"
end
```

Edit the row in `app/components/core/ui/reorderable_list_component.rb`: document the argument, accept it, keep it, and draw it:

```ruby
# app/components/core/ui/reorderable_list_component.rb (in Row)
# actions: markup for what else can be done to the row (the page gives it, the
# list does not know what it does), drawn after the move buttons.
```

```ruby
def initialize(id:, item_id:, move_url:, first:, last:, labels:, highlight: false, actions: nil)
  @id = id
  @item_id = item_id
  @move_url = move_url
  @first = first
  @last = last
  @labels = labels
  @highlight = highlight
  @actions = actions
end

def call
  data = {sortable_url: @move_url, sortable_item_id: @item_id}.merge(@highlight ? highlight_data : {})
  tag.li(id: @id, class: "flex flex-wrap items-start gap-2 rounded border border-base-300 bg-base-100 p-2", data:) do
    safe_join([handle, tag.div(content, class: "min-w-0 grow basis-40"), move_buttons, @actions].compact)
  end
end
```

The `compact` drops the `nil` of a row without actions.

Add an example to the preview, so that the row with a button can be looked at. Copy [`test/components/previews/core/ui/reorderable_list_component_preview.rb`](../files/09-trash/test/components/previews/core/ui/reorderable_list_component_preview.rb). It gains `with_delete`, whose button says "Remove row" and not "Delete": the Theme page shows every preview at once, and its tests look for the one button named Delete.

Open `/lookbook` and look at `with_delete`.

### The pieces of the page

The list needs a route, a controller, two buttons with their confirmations and some words.

The route: the bulk action is a singular resource, declared before the todos:

```ruby
# config/routes.rb (in the planner namespace, before resources :todos)
resource :done_todos, only: :destroy
```

It makes `DELETE /planner/done_todos`, named `planner_done_todos_path`.

Tests first: copy [`test/controllers/planner/done_todos_controller_test.rb`](../files/09-trash/test/controllers/planner/done_todos_controller_test.rb). It checks that:

- an anonymous visitor goes to sign in,
- only the done todos of the user go: an open todo, a done task, a done event and a done todo of another user stay,
- the notice counts them,
- with no done todo the notice says so and nothing breaks,
- todos already in the trash keep their time,
- the notice is in Italian when the user's language is.

Copy [`test/controllers/planner/todos_controller_test.rb`](../files/09-trash/test/controllers/planner/todos_controller_test.rb). It gains the group "the list's delete controls": every row has a confirmation named after its todo, whose form sends `DELETE` to the todo, and "Delete all done" is offered only while a todo is done, with the count.

Copy [`test/system/planner/todos_test.rb`](../files/09-trash/test/system/planner/todos_test.rb). It gains the group "deleting", with real clicks:

- deleting a todo, done or not, after the confirmation: the row goes, the notice shows, and the focus moves to the page heading,
- closing the confirmation keeps the todo,
- "Delete all done" says how many, deletes only the done ones, and the button is gone after,
- no axe violations with each confirmation open, in both themes,
- the list fits a 320 pixel screen with a Delete on every row and the bulk button showing.

Run them. They fail.

The controller:

```ruby
# app/controllers/planner/done_todos_controller.rb
# Trash of all the done todos.
#
# Sends every done todo of the user to the trash at once. Todos keep no history,
# so done ones are cleared this way.
class Planner::DoneTodosController < ApplicationController
  def destroy
    done = Planner::Todo.owned_by(Current.user).kept.where.not(done_at: nil)
    # One statement over the entities of those todos. It is the one place where
    # `trash` is not called for each record.
    count = Core::Entity.where(id: done.select(:id)).update_all(deleted_at: Time.current)
    redirect_to planner_todos_path, notice: t(".deleted", count:), status: :see_other
  end
end
```

`done.select(:id)` is a subquery: the entity of a todo has the same id as the todo, so the entities to trash are the ones whose id is among the ids of the done todos. `update_all` does it in one statement and answers how many rows it changed, which is what the notice says.

The two buttons go in the todos helper. Add these two methods to `app/helpers/planner/todos_helper.rb`, and the `actions:` line to the hash the helper builds for a row:

```ruby
# app/helpers/planner/todos_helper.rb (the row attributes)
{
  id: "todo_#{todo.id}", item_id: todo.id, move_url: planner_todo_position_path(todo), first:, last:, highlight: todo.id == moved_id,
  labels: %i[group up down top bottom].index_with { |key| t("planner.positions.labels.#{key}", title:) },
  actions: delete_todo(todo)
}
```

```ruby
# app/helpers/planner/todos_helper.rb (new methods)
# Delete button of a todo row.
#
# Every todo can be deleted, done or not (one made by mistake, one no longer
# wanted). It goes to the trash.
def delete_todo(todo)
  render(Core::UI::ModalComponent.new(id: "delete-todo-#{todo.id}", title: t("planner.kinds.todo.delete_title"), trigger_variant: :secondary, trigger_size: :xs,
    trigger: safe_join([t("planner.todos.index.delete_row"), tag.span(" #{todo.title}", class: "sr-only")]))) do
    safe_join([
      tag.p(t("planner.kinds.todo.delete_warning", title: todo.title), class: "mb-4"),
      form_with(url: planner_todo_path(todo), method: :delete) { render(Core::UI::ButtonComponent.new(type: :submit, variant: :danger)) { t("planner.kinds.todo.delete_confirm") } }
    ])
  end
end

# Delete button of all the done todos.
#
# The list's one bulk action, after a confirmation that says how many.
def delete_done_todos(count)
  render(Core::UI::ModalComponent.new(id: "delete-done-todos", title: t("planner.todos.index.delete_done_title"), trigger: t("planner.todos.index.delete_done"))) do
    safe_join([
      tag.p(t("planner.todos.index.delete_done_warning", count:), class: "mb-4"),
      form_with(url: planner_done_todos_path, method: :delete) { render(Core::UI::ButtonComponent.new(type: :submit, variant: :danger)) { t("planner.todos.index.delete_done") } }
    ])
  end
end
```

Both use the modal from chapter 2. The row's button says "Delete" and has the title of the todo as hidden text, `sr-only`, so a screen reader sees "Delete Water the plants" and not five identical buttons. It reuses the texts of the edit page (`planner.kinds.todo.*`), and its form is the same `DELETE` to the todo, which the controller of step 3 already handles.

Show the bulk button in the toolbar, only while there is a done todo. In `app/views/planner/todos/index.html.erb`, inside the toolbar block, after the `leading` block:

```erb
<%# app/views/planner/todos/index.html.erb (in the toolbar, after the leading block) %>
<% toolbar.with_trailing { delete_done_todos(@todos.count(&:done?)) } if @todos.any?(&:done?) %>
```

The texts, in `config/locales/planner/en.yml`:

```yaml
# config/locales/planner/en.yml (merge into planner:)
planner:
  done_todos:
    destroy:
      deleted:
        one: "%{count} done todo moved to the trash."
        other: "%{count} done todos moved to the trash."
        zero: No done todos to delete.
  todos:
    index:
      delete_done: Delete all done
      delete_done_title: Delete all done todos?
      delete_done_warning:
        one: "%{count} done todo goes to the trash. You can restore it for 30 days."
        other: All %{count} done todos go to the trash. You can restore them for 30 days.
      delete_row: Delete
```

Add the Italian twins and normalize.

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

Start the server, sign in as the demo user and open Todos. One of the demo todos is done, so "Delete all done" is in the toolbar; it is there only while a todo is done. Press it: the dialog says how many go. Confirm. Press the Delete of a row with the keyboard: the dialog opens with the focus inside it, Escape closes it and the focus returns to the button.

Optionally, run `bin/ci`. It passes.

Commit: `Delete one todo or all done ones`.

## 5. A list of rows

The trash page is a list of rows: a title, a line of detail under it and some buttons beside. Nothing in that is about the trash, so it is a component of its own, in Core, that knows nothing of what its rows hold.

Copy the test [`test/components/core/ui/row_list_component_test.rb`](../files/09-trash/test/components/core/ui/row_list_component_test.rb). It checks that:

- the component is a labeled list with a row for each entry, the main text first and the detail on a line of its own,
- the actions of a row come after its text,
- an empty list is a sentence and not an empty list.

Run it. It fails.

```ruby
# app/components/core/ui/row_list_component.rb
# A plain vertical list of rows: the main text, an optional detail line under it, and optional actions beside it
# (they wrap below on a narrow screen). Knows nothing of what the rows hold.
class Core::UI::RowListComponent < ApplicationComponent
  renders_many :rows, "Core::UI::RowListComponent::Row"

  def initialize(label:, empty_text:)
    @label = label
    @empty_text = empty_text
  end

  def call
    return tag.p(@empty_text) if rows.empty?

    tag.ol(safe_join(rows), "aria-label": @label, class: "space-y-2")
  end

  class Row < ApplicationComponent
    def initialize(id: nil, detail: nil, actions: nil)
      @id = id
      @detail = detail
      @actions = actions
    end

    def call
      tag.li(id: @id, class: "flex flex-wrap items-center gap-2 rounded border border-base-300 bg-base-100 p-2") do
        safe_join([tag.div(safe_join([tag.div(content, class: "font-medium wrap-anywhere"), (tag.div(@detail, class: "text-sm text-base-content/80") if @detail)].compact), class: "min-w-0 grow basis-48"), @actions].compact)
      end
    end
  end
end
```

It is an `ol`, because the trash is shown newest first and the order means something. The text and its detail share a block that can shrink (`min-w-0 grow basis-48`), and the actions sit beside it or, when there is no room, under it (`flex-wrap`). `wrap-anywhere` lets a very long word break instead of pushing the page sideways.

Copy [`test/components/previews/core/ui/row_list_component_preview.rb`](../files/09-trash/test/components/previews/core/ui/row_list_component_preview.rb): two rows with details and a button, a row with a title of 100 letters, and the empty list.

Run `bin/rails test`. Everything passes. Open `/lookbook` and look at the three previews at the default width and at the smallest one the page allows. The long title must break inside its row.

Optionally, run `bin/ci`. It passes.

Commit: `Add a list of rows`.

## 6. The Planner trash

The trash page of the Planner shows what the user deleted, newest first. It has tabs to look at one kind of item (All, Events, Tasks, Todos), each with its count; a row for each item with a Restore button; an "Empty trash" button; and pagination after 25 rows.

Rows show the kind, the item's own day and times when it has them (to tell look-alikes apart), and the day it was trashed.

### The model

The page reads from a small class that answers its questions, `Planner::Trash`. Start with its test: copy [`test/models/planner/trash_test.rb`](../files/09-trash/test/models/planner/trash_test.rb). It checks that:

- `counts` has a number for each kind, zeros included, for one user only,
- `total` adds them up,
- `items` lists the newest trashed first, and never a kept item,
- an unknown kind is treated as "all",
- `empty!` deletes the whole trash of the user, whatever kind was asked for, and nothing of anyone else's.

```ruby
# app/models/planner/trash.rb
# What a person has in the trash.
#
# The counts for each kind, the list (all kinds or one), and emptying it.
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
      KINDS.index_with { |kind| by_type.fetch(Planner::Item.sti_class_for("Planner::#{kind.camelize}").sti_name, 0) }
    end
  end

  # How many items are in the trash, all kinds.
  #
  # Its own query on purpose: it is the sidebar's number, asked on every page,
  # so it is a plain count (joined with the entity) with no grouping. The
  # grouped count above is only for the trash pages.
  def total = @total ||= scope.count

  # The trashed items, newest first.
  #
  # The entity comes along, so the day it was trashed needs no query for each
  # row.
  def items
    items = scope.eager_load(:entity).order("core_entities.deleted_at DESC, planner_items.id DESC")
    @type ? items.where(type: Planner::Item.sti_class_for("Planner::#{@type.camelize}").sti_name) : items
  end

  # Empties the trash, whichever kind is being looked at.
  #
  # Returns how many were deleted.
  def empty! = Core::Entity.where(id: scope.select(:id)).delete_all

  private

  def scope = Planner::Item.owned_by(@user).trashed
end
```

The kinds are the three types of `Planner::Item`, written as the short words the address uses (`?type=task`). `Planner::Trash.kind` turns what a request says into one of them or `nil`, so a made-up word shows everything and no one gets an error page for a typo.

`items` is where the join with the entity is felt. The list is ordered by two columns that live in two tables, so the string says which table each one is in: the shared names (`id`, `user_id`) are ambiguous after the join. This is the one place in the application that writes such a string. `eager_load(:entity)` brings the entity into the same query, because each row shows the day it was trashed and strict loading would refuse a query per row.

`total` is its own query on purpose: the sidebar will ask for it on every page, and it does not need the grouping of `counts`.

`empty!` deletes the entities, and the cascade deletes the items. No callbacks run, so the positions of the todos are not renumbered: gaps in `position` are harmless.

### Restoring

Restoring is a request on the item. It gets its own controller and route, because it is neither a state of the item nor an edit.

Copy [`test/controllers/planner/restorations_controller_test.rb`](../files/09-trash/test/controllers/planner/restorations_controller_test.rb). It checks that:

- an anonymous visitor goes to sign in,
- a restored todo is exactly as it was, with the same `position`, and goes back to its place in the list,
- the tab it was asked from is kept,
- an item of another user, or one that is not in the trash, is "not found",
- the notice is in Italian when the user's language is.

```ruby
# app/controllers/planner/restorations_controller.rb
# Takes an item out of the trash.
#
# The item is exactly as it was.
class Planner::RestorationsController < ApplicationController
  def update
    item = Planner::Item.owned_by(Current.user).trashed.includes(:entity).find(params[:item_id])
    item.restore
    redirect_to planner_trash_path(type: Planner::Trash.kind(params[:type])), notice: t(".restored", title: item.title), status: :see_other
  end
end
```

It is the mirror of the lookups of step 2: `trashed` instead of `kept`, so a kept item is "not found" here. The `type` in the redirect is the tab the person was on.

### The page

Copy [`test/controllers/planner/trashes_controller_test.rb`](../files/09-trash/test/controllers/planner/trashes_controller_test.rb). It checks that:

- an anonymous visitor goes to sign in,
- the page lists the trashed items with their kind, and nothing kept and nothing of another user,
- an event shows its own day and times in the zone it was made in, and the day it was trashed, all as `<time>` elements; the day and the times stay together when the line wraps,
- a task shows its day, an all-day event says "All day", and a todo shows no day,
- the tabs are links with their counts, and the current one is marked,
- an unknown kind shows everything,
- the list is paginated after 25 rows,
- an empty trash says so and offers no "Empty trash",
- "Empty trash" empties the whole trash of the user whatever tab is open, and says how many,
- the confirmation says how many items go,
- an address with a page that no longer exists (items restored since) leads to the last page that exists, keeping the tab; an empty trash ends on its page and not in a loop,
- the page is in Italian when the user's language is.

Add the routes. The trash is a singular resource of the Planner, and the restoration a singular resource of an item. Along with them, add the route of the page that will list the places of the trash (step 7), which the trash page links back to:

```ruby
# config/routes.rb
resource :trash, only: :show
namespace :planner do
  # ...
  resource :trash, only: %i[show destroy]
  # ...
  resources :items, only: [] do
    resource :completion, only: :update
    resource :state, only: :update
    resource :restoration, only: :update
  end
end
```

The first line goes at the top level, beside `resource :theme`. The route has no controller yet, as `resource :schedule` had none in chapter 7 until its step.

The controller:

```ruby
# app/controllers/planner/trashes_controller.rb
# The trash of the Planner.
#
# Every trashed item, all kinds together or one kind, to restore or to empty for
# good.
class Planner::TrashesController < ApplicationController
  include Pagy::Method

  def show
    @trash = Planner::Trash.new(Current.user, type: params[:type])
    @pagy, @items = pagy(:offset, @trash.items, limit: 25)
    # An old address can name a page that is gone (items restored since). Go to
    # the last one, not to an empty list.
    redirect_to planner_trash_path(type: @trash.type, page: @pagy.last) if @items.empty? && @pagy.page > @pagy.last
  end

  def destroy
    count = Planner::Trash.new(Current.user).empty!
    redirect_to planner_trash_path, notice: t(".emptied", count:), status: :see_other
  end
end
```

This is the first list of the application that paginates since chapter 5, and uses the same gem the same way. The redirect covers the one case pagination does not: restoring items from the last page leaves an address that points past the end.

The helper builds the tabs and the rows:

```ruby
# app/helpers/planner/trash_helper.rb
# Words and rows of the trash page.
module Planner::TrashHelper
  # The tabs of the trash page: all, then each kind.
  #
  # Each is [label, address, current?], with how many are in it.
  def trash_tabs(trash)
    all = [t("planner.trashes.show.all", count: trash.total), planner_trash_path, trash.type.nil?]
    all_and_kinds = Planner::Trash::KINDS.map do |kind|
      ["#{t("planner.trash.kinds.#{kind}", count: 2)} (#{trash.counts.fetch(kind)})", planner_trash_path(type: kind), trash.type == kind]
    end
    [all, *all_and_kinds]
  end

  def trashed_row(item, type:)
    {id: "trashed_#{item.id}", detail: trashed_detail(item), actions: restore_button(item, type:)}
  end

  # The detail line of a trashed row.
  #
  # Kind, the item's own day and times when it has them (to tell look-alikes
  # apart), and when it was trashed.
  def trashed_detail(item)
    parts = [t("planner.trash.kinds.#{item.class.kind}", count: 1)]
    parts << trashed_moment(item) if item.timed? && item.day
    parts << t("planner.trashes.show.trashed_on_html", date: format_date(item.deleted_at.in_time_zone.to_date))
    safe_join(parts, " · ")
  end

  def restore_button(item, type:)
    form_with(url: planner_item_restoration_path(item), method: :patch) do
      safe_join([
        (hidden_field_tag(:type, type, id: nil) if type),
        render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary, size: :sm)) { safe_join([t("planner.trashes.show.restore"), tag.span(" #{item.title}", class: "sr-only")]) }
      ].compact)
    end
  end

  private

  def trashed_moment(item)
    times = if item.starts_at
      safe_join([format_time(item.starts_at, zone: item.time_zone), "–", format_time(item.ends_at, zone: item.time_zone)])
    else
      t("core.ui.entry.all_day")
    end
    tag.span(safe_join([format_date(item.day), times], " "), class: "whitespace-nowrap")
  end
end
```

The count is part of the text of the tab ("Tasks (3)"), so it is in the accessible name of the link: a number in a badge beside it would have to be given a label for screen readers. `count: 2` asks the plural form of the name of the kind.

The event's day and times use the date and time helpers of chapter 4, in the zone the event was made in, as the event's own page does. They are wrapped in one `whitespace-nowrap` span so that on a narrow screen the line breaks between the day and the kind and not in the middle of "13:00-13:30". The restore button carries the title of the item as hidden text, as the todo's Delete does.

The view:

```erb
<%# app/views/planner/trashes/show.html.erb %>
<% content_for :title, t(".title") %>
<%# A restore redirects back here: morphing keeps the scroll place %>
<% turbo_refreshes_with method: :morph, scroll: :preserve %>
<div class="w-full" data-controller="focus-fallback">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title"), back_href: trash_path, back_label: t(".back")) %>
  <%= render(Core::UI::PageToolbarComponent.new) do |toolbar| %>
    <% toolbar.with_leading do %>
      <nav aria-label="<%= t(".tabs_nav") %>">
        <%= render Core::UI::TabsComponent.new(items: trash_tabs(@trash), label: t(".tabs")) %>
      </nav>
    <% end %>
    <% if @trash.total.positive? %>
      <% toolbar.with_trailing do %>
        <%= render(Core::UI::ModalComponent.new(id: "empty-trash", title: t(".empty_title"), trigger: t(".empty_trash"), trigger_variant: :danger)) do %>
          <p class="mb-4"><%= t(".empty_warning", count: @trash.total) %></p>
          <%= form_with url: planner_trash_path, method: :delete do %>
            <%= render(Core::UI::ButtonComponent.new(type: :submit, variant: :danger)) { t(".empty_trash") } %>
          <% end %>
        <% end %>
      <% end %>
    <% end %>
  <% end %>
  <%= render(Core::UI::RowListComponent.new(label: t(".list"), empty_text: t(".empty"))) do |list| %>
    <% @items.each do |item| %>
      <% list.with_row(**trashed_row(item, type: @trash.type)) { item.title } %>
    <% end %>
  <% end %>
  <%= render Core::UI::PaginationComponent.new(pagy: @pagy, label: t(".pages")) %>
</div>
```

The tabs are the `TabsComponent` of the calendar: links, each with an address, the current one marked with `aria-current`. Morphing and `focus-fallback` are the ones of the todo list: a restore redirects back to this page, the page keeps its scroll place, and when the restored row disappears the focus goes to the heading and not to the top of the document.

The "Empty trash" button is a button in the toolbar's trailing slot that opens a confirmation with the total. It is not offered when the trash is empty.

The texts. In `config/locales/planner/en.yml`, merge into `planner:`:

```yaml
# config/locales/planner/en.yml
planner:
  restorations:
    update:
      restored: "“%{title}” restored."
  trash:
    kinds:
      event:
        one: Event
        other: Events
      task:
        one: Task
        other: Tasks
      todo:
        one: Todo
        other: Todos
  trashes:
    destroy:
      emptied:
        one: "Trash emptied: %{count} item deleted for good."
        other: "Trash emptied: %{count} items deleted for good."
        zero: The trash was already empty.
    show:
      all: All (%{count})
      back: Back to the trash places
      empty: The trash is empty.
      empty_title: Empty the trash?
      empty_trash: Empty trash
      empty_warning:
        one: "%{count} item in the trash will be deleted for good. This cannot be undone."
        other: All %{count} items in the trash will be deleted for good. This cannot be undone.
      list: Trashed items
      pages: Pages
      restore: Restore
      tabs: Show
      tabs_nav: Trash filter
      title: Trash
      trashed_on_html: Trashed %{date}
```

`trashed_on_html` ends in `_html` so that the date, which is a `<time>` element, is not escaped.

Add the Italian twins and normalize.

`planner.trash.kinds.*` is looked up inside `t()` with one interpolated part (`"planner.trash.kinds.#{kind}"`), which i18n-tasks follows.

Now the browser test. Copy [`test/system/planner/trash_test.rb`](../files/09-trash/test/system/planner/trash_test.rb). It:

- deletes an event from the dialog, looks for it in the trash with its day and times, restores it and finds it again in the agenda; the focus is on the page heading,
- filters by kind with the tabs, and empties the trash after a confirmation that says how many,
- has no axe violations in either theme, at 1400 and at 320 pixels wide, with the confirmation open and with an empty trash,
- keeps a title of 200 letters and the second line inside a 320 pixel screen.

Like the dialog tests of chapter 6, it calls `use_server_time_in_browser` after `travel_to`.

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

The page has no way in yet but its address. Start the server, sign in as the demo user and open `/planner/trash`. The demo data has nothing in the trash until step 12, so delete an event or two first and then look. Restore one. Try the tabs. Zoom to 200%.

Optionally, run `bin/ci`. It passes.

Commit: `The Planner trash page`.

## 7. The trash places

The Planner is the only module today, but the application is built so that another can join. A second module will have its own trash, and a person needs one page that says where things are. This page is the way into every trash: a grid of cards, one for each module that has one, each card listing how many things are in it.

Core must not know the Planner by name. A module describes its trash in its manifest, as it already describes its navigation, and Core builds the page from what the manifests say.

### The source

A trash source is what a module tells Core about its trash. It is a plain value:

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
Core::TrashSource = Data.define(:title_key, :route, :counts, :total, :labels_key)
```

`counts` and `total` are callables that take the user, so the source can be built when the application boots, when there is no user yet. The sidebar will use `total` on every page, and the hub `counts` on one page, which is why there are two attributes.

The manifest of a module can now have a trash source.

In `app/models/core/module_manifest.rb`:

```ruby
# app/models/core/module_manifest.rb
# What a module tells Core about itself, so Core never edits to add a module.
Core::ModuleManifest = Data.define(:name, :navigation, :setup_steps, :trash) do
  # trash: a Core::TrashSource, when the module keeps things in a trash.
  def initialize(name:, navigation: [], setup_steps: [], trash: nil) = super
end
```

And the registry can list them and add them up. In `app/models/core/modules.rb`, below `setup_steps`:

```ruby
# app/models/core/modules.rb (below setup_steps)
def trash_sources = all.filter_map(&:trash)

def trash_total(user) = trash_sources.sum { |source| source.total.call(user) }
```

The Planner's manifest declares its source. In `app/models/planner/manifest.rb`, after the `navigation:` list (add a comma after its closing bracket):

```ruby
# app/models/planner/manifest.rb
trash: Core::TrashSource.new(
  # i18n-tasks-use t("planner.trash.counts.event")
  # i18n-tasks-use t("planner.trash.counts.task")
  # i18n-tasks-use t("planner.trash.counts.todo")
  title_key: "planner.nav.groups.planner", route: :planner_trash_path, labels_key: "planner.trash.counts",
  counts: ->(user) { Planner::Trash.new(user).counts }, total: ->(user) { Planner::Trash.new(user).total }
)
```

Add the tests of the registry at the end of `test/models/core/modules_test.rb` (the [finished file](../files/09-trash/test/models/core/modules_test.rb) has one more change, which belongs to step 8):

```ruby
# test/models/core/modules_test.rb (at the end)
describe "the trash in the manifests" do
  before do
    @saved = Core::Modules.all
    Core::Modules.reset!
  end

  after do
    Core::Modules.reset!
    @saved.each { |manifest| Core::Modules.register(manifest) }
  end

  def source(total, title_key: "planner.nav.groups.planner")
    Core::TrashSource.new(title_key:, route: :planner_trash_path, counts: ->(_user) { {"event" => total} }, total: ->(_user) { total }, labels_key: "planner.trash.counts")
  end

  it "collects the sources of the modules that have a trash, in registration order" do
    one = source(2)
    two = source(5, title_key: "core.nav.home")
    Core::Modules.register(Core::ModuleManifest.new(name: "a", trash: one))
    Core::Modules.register(Core::ModuleManifest.new(name: "none"))
    Core::Modules.register(Core::ModuleManifest.new(name: "b", trash: two))
    _(Core::Modules.trash_sources).must_equal [one, two]
  end

  it "adds up what every source holds for a user" do
    Core::Modules.register(Core::ModuleManifest.new(name: "a", trash: source(2)))
    Core::Modules.register(Core::ModuleManifest.new(name: "b", trash: source(5)))
    _(Core::Modules.trash_total(users(:admin))).must_equal 7
  end

  it "has no total without sources" do
    _(Core::Modules.trash_total(users(:admin))).must_equal 0
  end
end

describe "the booted trash" do
  it "is the Planner's, counting the signed-in user's own items" do
    _(Core::Modules.trash_sources.size).must_equal 1
    _(Core::Modules.trash_total(users(:admin))).must_equal 4
    _(Core::Modules.trash_total(users(:member))).must_equal 0
  end
end
```

The registry is reset around the examples, as in the groups above them, so a source made for a test never leaks into another.

Run `bin/rails test test/models/core/modules_test.rb`. It fails, and after the code above it passes.

### The cards

A card in the trash is one link: a title, a short caption, and some lines of text. Two components, one for the card and one for the grid that holds them:

- Copy [`test/components/core/ui/card_link_component_test.rb`](../files/09-trash/test/components/core/ui/card_link_component_test.rb) and [`test/components/core/ui/card_grid_component_test.rb`](../files/09-trash/test/components/core/ui/card_grid_component_test.rb).
- Copy the previews, [`card_link_component_preview.rb`](../files/09-trash/test/components/previews/core/ui/card_link_component_preview.rb) and [`card_grid_component_preview.rb`](../files/09-trash/test/components/previews/core/ui/card_grid_component_preview.rb): one card, one without caption, one with long words, a grid of one and of three, and a card whose counts are all zero.

```ruby
# app/components/core/ui/card_link_component.rb
# A whole card that is one link: a title, an optional caption and short lines
# (counts, as text).
#
# The card contains no other control element, so it stays a one-tab step with a
# name that is its visible text.
class Core::UI::CardLinkComponent < ApplicationComponent
  CLASSES = "block h-full rounded-box border border-base-300 bg-base-100 p-4 hover:bg-base-300 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary"

  def initialize(href:, title:, lines:, caption: nil)
    @href = href
    @title = title
    @caption = caption
    @lines = lines
  end

  def call
    link_to(@href, class: CLASSES) do
      safe_join([tag.span(@title, class: "block text-lg font-bold wrap-anywhere"), (tag.span(@caption, class: "block text-sm text-base-content/80 wrap-anywhere") if @caption),
        *@lines.map { |line| tag.span(line, class: "block wrap-anywhere") }].compact)
    end
  end
end
```

```ruby
# app/components/core/ui/card_grid_component.rb
# Cards in a responsive grid: one column on a phone, more as the room grows.
#
# It's a list, so it is announced with its length; ready for as many cards as
# modules and dashboards will bring.

class Core::UI::CardGridComponent < ApplicationComponent
  renders_many :cards

  def initialize(label:)
    @label = label
  end

  def render? = cards.any?

  def call
    tag.ul(safe_join(cards.map { |card| tag.li(card) }), "aria-label": @label, class: "grid gap-4 sm:grid-cols-2 xl:grid-cols-3")
  end
end
```

The whole card is the link, and it holds spans, because a link may not contain another link or a button. The accessible name of the card is its visible text: title, caption and lines, which is also what a person using voice control would say.

The counts are words ("12 events"), never a color or a dot alone.

Run the component tests, and open `/lookbook` to look at the previews in both themes and at the smallest width: the long words must break inside the card.

### The page

Copy [`test/controllers/trashes_controller_test.rb`](../files/09-trash/test/controllers/trashes_controller_test.rb).

It checks that an anonymous visitor goes to sign in, that the Planner has a card with "2 events", "1 task" and "1 todo" for the admin, that zeros stay visible ("0 events") for a user with an empty trash, that nobody sees another user's count, and that the page is in Italian when the user's language is.

The controller needs nothing else than the sources:

```ruby
# app/controllers/trashes_controller.rb
# Where to look in the trash.
#
# One card for each module that keeps one, with what is in it.
class TrashesController < ApplicationController
  def show
    @sources = Core::Modules.trash_sources
  end
end
```

The lines of a card are built in a helper, because the view must stay plain:

```ruby
# app/helpers/core/trash_helper.rb
module Core::TrashHelper
  # The lines of a module's card.
  #
  # How many of each kind are in its trash, zeros included.
  def trash_card_lines(source)
    source.counts.call(Current.user).map { |kind, count| t("#{source.labels_key}.#{kind}", count:) }
  end
end
```

```erb
<%# app/views/trashes/show.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
  <p class="mb-4"><%= t(".intro") %></p>
  <%= render(Core::UI::CardGridComponent.new(label: t(".list"))) do |grid| %>
    <% @sources.each do |source| %>
      <% grid.with_card do %>
        <%= render Core::UI::CardLinkComponent.new(
              href: public_send(source.route), title: t(source.title_key), caption: t(".caption"),
              lines: trash_card_lines(source)
            ) %>
      <% end %>
    <% end %>
  <% end %>
</div>
```

`public_send(source.route)` is the way the sidebar already turns the route name of a manifest into an address.

The route was added in step 6.

The texts. In `config/locales/core/en.yml`:

```yaml
# config/locales/core/en.yml (merge in)
trashes:
  show:
    caption: "In the trash:"
    intro: What you deleted stays here for 30 days. Open a place to restore things or empty it.
    list: Trash by module
    title: Trash
```

In `config/locales/planner/en.yml`, the lines of the Planner's card:

```yaml
# config/locales/planner/en.yml (under planner.trash)
planner:
  trash:
    counts:
      event:
        one: "%{count} event"
        other: "%{count} events"
      task:
        one: "%{count} task"
        other: "%{count} tasks"
      todo:
        one: "%{count} todo"
        other: "%{count} todos"
```

Add the Italian twins of both and normalize.

The keys of `counts` are built from the source's `labels_key` and the kind, outside `t()`: the three hints above `labels_key:` in the manifest mark them as used. `labels_key` is the start of a key, not a key, so it is not one of the names of the scanner.

Run `bin/rails test`. Everything passes.

Start the server and open `/trash`. The Planner card lists its three counts. Click it: it is the page of step 6. Click "Back to the trash places": it is this one.

Optionally, run `bin/ci`. It passes.

Commit: `Add the trash places page`.

## 8. The trash in the sidebar

The sidebar should answer "do I have a reason to click here?" in one glance. A "Trash" entry with the number of things in it does it. Nothing is shown at zero.

This needs three small things: a badge component, a place for a badge in a sidebar entry, and a manifest entry that has one. The badge is generic on purpose: a later chapter uses it for views of exceptions.

### The badge

Copy [`test/components/core/ui/badge_component_test.rb`](../files/09-trash/test/components/core/ui/badge_component_test.rb) and [`test/components/previews/core/ui/badge_component_preview.rb`](../files/09-trash/test/components/previews/core/ui/badge_component_preview.rb). The test checks that:

- the number is shown, with a label for screen readers,
- nothing is drawn at zero, for `nil` and for a negative number,
- the number stops at "99+" and the label for screen readers keeps the real one.

```ruby
# app/components/core/ui/badge_component.rb
# A counter beside a label (menu link, button). It renders only when `count`
# is a positive number. The number is text and is capped at 99 (shown as 99+)
# so it cannot overflow; the `label` for screen readers says what is counted.
class Core::UI::BadgeComponent < ApplicationComponent
  CAP = 99

  def initialize(count:, label:)
    @count = count
    @label = label
  end

  def render? = @count.to_i.positive?

  def call
    tag.span(class: "badge badge-neutral badge-sm ms-2 font-semibold") do
      safe_join([tag.span((@count > CAP) ? "#{CAP}+" : @count, "aria-hidden": "true"), tag.span(@label, class: "sr-only")])
    end
  end
end
```

The visible number is hidden from assistive technology and the `sr-only` label is what it reads: "3 items in the trash", not "3". The number is text, so it does not depend on color.

Run the badge test. Open `/lookbook` and look at the three previews.

### The entry

A sidebar entry gets an optional badge.

Copy [`test/components/core/ui/sidebar_component_test.rb`](../files/09-trash/test/components/core/ui/sidebar_component_test.rb); it gains an example that checks a badge after the label of an item that has a count and nothing for one without or with zero.

In `app/components/core/ui/sidebar_component.rb`, at the top:

```ruby
# app/components/core/ui/sidebar_component.rb
class Core::UI::SidebarComponent < ApplicationComponent
  Group = Data.define(:label, :items)
  Badge = Data.define(:count, :label)
  Item = Data.define(:label, :path, :icon, :badge) do
    def initialize(label:, path:, icon:, badge: nil) = super
  end
```

In `app/components/core/ui/sidebar_component.html.erb`, two lines are the same: the content of the link of an item in the main list and of the one in the footer.

In both, add the badge after the label:

```erb
<%# app/components/core/ui/sidebar_component.html.erb (both links) %>
<%= render Core::UI::IconComponent.new(name: item.icon) %><%= item.label %><%= render Core::UI::BadgeComponent.new(count: item.badge.count, label: item.badge.label) if item.badge %>
```

The manifest entry is told how to get its number.

In `app/models/core/nav_item.rb`:

```ruby
# app/models/core/nav_item.rb
Core::NavItem = Data.define(:label_key, :route, :icon, :group_key, :admin, :placement, :badge, :badge_label_key) do
  # placement: :main (the top of the sidebar) or :footer (beside the account box at the bottom)
  # badge: a callable that takes the user and returns a number. The entry
  # shows a counter with that number beside its label when the number is
  # above zero.
  # badge_label_key: words it for readers, with `count`.
  def initialize(label_key:, route:, icon:, group_key: nil, admin: false, placement: :main, badge: nil, badge_label_key: nil) = super
end
```

Copy [`test/helpers/core/navigation_helper_test.rb`](../files/09-trash/test/helpers/core/navigation_helper_test.rb). It checks that an entry without a count has no badge, that an entry with one is asked for the signed-in user's count and words it with the count, and that "1 item" is singular.

In `app/helpers/core/navigation_helper.rb`, the private part becomes:

```ruby
# app/helpers/core/navigation_helper.rb (private)
def sidebar_item(item)
  Core::UI::SidebarComponent::Item.new(t(item.label_key), public_send(item.route), item.icon, nav_badge(item))
end

def nav_badge(item)
  return unless item.badge

  count = item.badge.call(Current.user)
  Core::UI::SidebarComponent::Badge.new(count, t(item.badge_label_key, count:))
end
```

Now the entry itself, in Core's manifest, between Preferences and the admin entries. It is in the footer, beside Preferences: the trash is for the whole application and not for the Planner, and the order of the main list was settled with the planner modules in it.

```ruby
# app/models/core/manifest.rb (in navigation, after the Preferences entry)
Core::NavItem.new(label_key: "core.nav.trash", route: :trash_path, icon: :trash, placement: :footer,
  badge: ->(user) { Core::Modules.trash_total(user) }, badge_label_key: "core.nav.trash_badge"),
```

The entry needs an icon. In `app/components/core/ui/icon_component.rb`, add `trash` to `PATHS`, above its last entry:

```ruby
# app/components/core/ui/icon_component.rb (in PATHS)
trash: "m14.74 9-.346 9m-4.788 0L9.26 9m9.968-3.21c.342.052.682.107 1.022.166m-1.022-.165L18.16 19.673a2.25 2.25 0 0 1-2.244 2.077H8.084a2.25 2.25 0 0 1-2.244-2.077L4.772 5.79m14.456 0a48.108 48.108 0 0 0-3.478-.397m-12 .562c.34-.059.68-.114 1.022-.165m0 0a48.11 48.11 0 0 1 3.478-.397m7.5 0v-.916c0-1.18-.91-2.164-2.09-2.201a51.964 51.964 0 0 0-3.32 0c-1.18.037-2.09 1.022-2.09 2.201v.916m7.5 0a48.667 48.667 0 0 0-7.5 0",
```

The texts, in `config/locales/core/en.yml`, under `core.nav`:

```yaml
# config/locales/core/en.yml (under core.nav)
trash: Trash
trash_badge:
  one: "%{count} item in the trash"
  other: "%{count} items in the trash"
```

Add the Italian twins and normalize. `badge_label_key:` is a new name for the scanner of chapter 4. In `config/i18n-tasks.yml`:

```yaml
# config/i18n-tasks.yml (in the scanner at the end)
patterns: [['\b(?:label|group|badge_label)_key:\s*%{key}', "%{key}"]] %>
```

### The tests that count queries

The sidebar now asks for a number on every page, with a `COUNT` on the items table. The tests of the calendar, the agenda and the schedule check that a page does not ask the database once for every item, by counting the queries on `planner_items`, and a count would now be counted with them. They need to count only the queries that read rows.

Copy [`test/test_helpers/query_counting.rb`](../files/09-trash/test/test_helpers/query_counting.rb):

```ruby
# test/test_helpers/query_counting.rb
# Counting the queries a request asks about items.
#
# It proves that a page does not grow with its data.
module QueryCounting
  # The queries that read rows of planner_items.
  #
  # COUNT queries (such as a badge's) and repeats answered by the request's
  # query cache are not counted.
  def planner_item_selects(&block)
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if !payload[:cached] && payload[:sql].match?(/\ASELECT "planner_items"\.\*/m) }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &block)
    queries
  end
end
```

Make every test able to use it.

In `test/test_helper.rb`, load it with the other helper and include it in the base test class:

```ruby
# test/test_helper.rb
require_relative "test_helpers/query_counting"
```

```ruby
# test/test_helper.rb (in ActiveSupport::TestCase, after the setup line)
include QueryCounting
```

Three tests had a copy of the method, with the older pattern. Delete it from `test/controllers/planner/agendas_controller_test.rb`, `calendars_controller_test.rb` and `schedules_controller_test.rb`:

```ruby
# delete from the three files
def planner_item_selects(&block)
  queries = []
  callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].match?(/\ASELECT .* FROM "planner_items"/m) }
  ActiveSupport::Notifications.subscribed(callback, "sql.active_record", &block)
  queries
end
```

The calls in the tests stay as they are.

### The tests of the pages

In `test/models/core/modules_test.rb`, the footer of the sidebar now has two entries. In the example "lays the sidebar out as Home, the Planner, then Admin":

```ruby
# test/models/core/modules_test.rb (the footer line)
_(Core::Modules.navigation(admin:, placement: :footer).map(&:route)).must_equal %i[edit_preferences_path trash_path]
```

Copy [`test/integration/sidebar_navigation_test.rb`](../files/09-trash/test/integration/sidebar_navigation_test.rb). The lists of links end with "Trash" and a new example checks that the total (4 for the admin) is beside the entry as text with a label for screen readers, and that a user with an empty trash has no badge.

Copy [`test/system/trash_test.rb`](../files/09-trash/test/system/trash_test.rb). It:

- goes from the sidebar count to the Planner's trash and back to the places,
- counts down in the sidebar after the trash is emptied,
- has no axe violations on the places page in either theme, at 1400 and at 320 pixels wide.

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

Start the server, sign in as the demo user and look at the sidebar: "Trash" is at the bottom, beside "Preferences". Delete an event: the count appears. Open the trash, restore it: the count goes. Use the keyboard to reach the entry and read its name in the accessibility tree of the browser's developer tools: "Trash 3 items in the trash".

Optionally, run `bin/ci`. It passes.

Commit: `Show the trash count in the sidebar`.

## 9. Purge the trash after 30 days

Things must leave the trash on their own. A job removes what has been there for more than 30 days.

Start with the tests.

Copy [`test/jobs/core/purge_trash_job_test.rb`](../files/09-trash/test/jobs/core/purge_trash_job_test.rb).

It checks that:

- the job deletes what has been in the trash past its time, its record with it, and nothing else: the number of rows of `planner_items` is counted before and after, because the database, and not the job, is what removes the records,
- running it a second time does nothing,
- the line is drawn to the second: an item with a minute to go stays, and goes two minutes later,
- the job runs from the `background` queue, which the workers of `queue.yml` serve.

Copy [`test/config/recurring_schedule_test.rb`](../files/09-trash/test/config/recurring_schedule_test.rb). It reads `config/recurring.yml` the way Solid Queue does, with the environment variable unset, empty and set, and checks that:

- by default the schedule is "every hour",
- `HOME_OFFICE_PURGE_SCHEDULE` replaces it,
- a schedule accepted by [fugit](https://github.com/floraison/fugit), the library Solid Queue uses to read schedules, is passed through unchanged, even a cron line that starts with a star,
- the job named in the file exists,
- a nonsense value would be refused by Solid Queue, which is why a test looks at it and not the log of a server.

Run both. They fail.

```ruby
# app/jobs/core/purge_trash_job.rb
# Purges the trash.
#
# Hard-deletes what has sat in the trash past its time. The entities go, and the
# database cascade takes the records of every module with them. It runs often,
# so a computer that sleeps at night still purges.
class Core::PurgeTrashJob < ApplicationJob
  queue_as :background

  def perform = Core::Entity.purge_expired
end
```

It belongs to Core, not to the Planner: the trash state is the entity's, so one statement purges every module.

Schedule it.

In `config/recurring.yml`, under `production:`, after the entry that is already there:

```yaml
# config/recurring.yml (under production:)
# Purges the trash.
#
# Hourly by default, so a computer that is off at night still purges.
# HOME_OFFICE_PURGE_SCHEDULE takes any Solid Queue schedule ("every day at
# 3am", a cron line); an empty value means the default. The value is written
# as JSON so YAML reads it as one string whatever it holds (a cron line starts
# with a star).
purge_trash:
  class: Core::PurgeTrashJob
  schedule: <%= (ENV["HOME_OFFICE_PURGE_SCHEDULE"].presence || "every hour").to_json %>
```

The file is read through ERB. `ENV.fetch` would let an empty variable through as an empty schedule, so `presence || default` is what gives the default for both an unset and an empty one. `to_json` quotes the value, because YAML would read an unquoted `*/5 * * * *` as an alias and a value with a colon as a mapping.

Run `bin/rails test`. Everything passes.

A recurring job runs only in production, under the Solid Queue supervisor, so no test of this chapter proves that the entry runs. Chapter 17 runs the application in production mode, and it is the place to see it do so.

To run the job by hand in development:

```bash
bin/rails runner 'Core::PurgeTrashJob.perform_now'
```

Optionally, run `bin/ci`. It passes.

Commit: `Purge the trash after 30 days`.

## 10. Deactivate and reactivate users

Users who must go cannot be deleted lightly: their data is theirs. The application gets a softer step first. An administrator **deactivates** users: their sessions end, they can no longer sign in, and everything they own stays. **Reactivating** them gives it back.

The rules are the ones of the last administrator since chapter 3, extended:

- the only active administrator cannot be deactivated, and a deactivated administrator does not count as one who could take over,
- nobody deactivates themselves,
- a deactivated user gets the same answer as a wrong password at sign in, so nothing says that the account exists,
- a session that is still open, a cookie from before, stops working at the next request.

The tests come first.

A deactivated user in the fixtures.

Copy [`test/fixtures/users.yml`](../files/09-trash/test/fixtures/users.yml).

It gains `retired`, a user deactivated five days ago.

Copy [`test/models/user_test.rb`](../files/09-trash/test/models/user_test.rb).

It gains a group "deactivating":

- the `active` scope leaves the deactivated out,
- deactivating marks users, deletes their sessions and keeps their data,
- the only active administrator is refused, with the reason in `errors`,
- a deactivated administrator is not one who could take over,
- one of two active administrators can be deactivated,
- a user already deactivated is refused,
- reactivating works,
- deactivated administrators can be demoted, since they are not the ones keeping the application administered.

Copy [`test/controllers/sessions_controller_test.rb`](../files/09-trash/test/controllers/sessions_controller_test.rb).

It gains two examples: a deactivated user is refused with the same alert as a wrong password and gets no session, and a user who is deactivated while signed in is sent to sign in at the next request.

Copy [`test/channels/application_cable/connection_test.rb`](../files/09-trash/test/channels/application_cable/connection_test.rb): a cookie of a deactivated user is refused by the WebSocket too.

Copy [`test/controllers/admin/deactivations_controller_test.rb`](../files/09-trash/test/controllers/admin/deactivations_controller_test.rb), and [`test/system/admin_users_test.rb`](../files/09-trash/test/system/admin_users_test.rb) without its group `describe "with hard delete switched on"`, which belongs to step 11.

The system test deactivates and reactivates from the list, checks there is no button for oneself, and runs axe on the list in both themes and at 320 pixels.

Run them all. They fail.

The column:

```bash
bin/rails generate migration AddDeactivatedAtToUsers
```

```ruby
# db/migrate/20261009174000_add_deactivated_at_to_users.rb
class AddDeactivatedAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :deactivated_at, :datetime
  end
end
```

Run `bin/rails db:migrate`, roll back, migrate again, and check that `db/schema.rb` is the same.

Like `done_at` and `deleted_at`, the fact is a timestamp and not a boolean: when it happened is information.

The model. In `app/models/user.rb`, add after the validations:

```ruby
# app/models/user.rb (after the validations)
scope :active, -> { where(deactivated_at: nil) }

def active? = deactivated_at.nil?

def deactivated? = !active?

# Deactivates the user.
#
# Ends the sessions and keeps everything else. Answers false, with the reason in
# errors, when it must not happen.
def deactivate
  return errors.add(:base, :already_deactivated) && false if deactivated?
  return errors.add(:base, :last_admin_deactivation) && false if last_active_admin?

  transaction do
    update_columns(deactivated_at: Time.current)
    sessions.delete_all
  end
  true
end

def reactivate = update_columns(deactivated_at: nil)
```

`errors.add` answers the error it added, which is truthy, so `&& false` makes `deactivate` answer false after adding it.

The private part gets the rule of the last administrator in one place:

```ruby
# app/models/user.rb (private)
# Whether this is the last active administrator.
#
# Application guard only, the database cannot express it. A deactivated
# administrator cannot take over, so only active ones count.
def last_active_admin? = admin? && active? && !User.admin.active.where.not(id:).exists?

def keep_an_admin
  return unless role_changed? && role_was == "admin" && active?
  errors.add(:role, :last_admin) unless User.admin.active.where.not(id:).exists?
end
```

Both guards count only active administrators. The role guard, which existed since chapter 3, lets deactivated administrators be demoted: they are not the ones keeping the application administered.

Sessions. The sessions of deactivated users are deleted when the users are deactivated, so a new request with the old cookie finds none. A session created some other way, or a race, would be caught here.

In `app/controllers/concerns/authentication.rb`:

```ruby
# app/controllers/concerns/authentication.rb
def find_session_by_cookie
  return unless cookies.signed[:session_id]

  # The sessions of deactivated users are deleted when the users are
  # deactivated. This also turns away a stale one.
  Session.includes(:user).find_by(id: cookies.signed[:session_id]).then { |session| session if session&.user&.active? }
end
```

In `app/controllers/sessions_controller.rb`, `create`:

```ruby
# app/controllers/sessions_controller.rb (create)
# A deactivated user gets the answer a wrong password gets: nothing says the
# account exists.
if (user = User.authenticate_by(params.permit(:email_address, :password))) && user.active?
```

The rest of the method is unchanged. And the WebSocket connection, in `app/channels/application_cable/connection.rb`:

```ruby
# app/channels/application_cable/connection.rb
def set_current_user
  session = Session.includes(:user).find_by(id: cookies.signed[:session_id])
  # The same rule as the controllers: a deactivated user's session is no
  # session.
  self.current_user = session.user if session&.user&.active?
end
```

The controller. Deactivating is creating a deactivation of the user, and reactivating is destroying it:

```ruby
# app/controllers/admin/deactivations_controller.rb
# Deactivation of users.
#
# Deactivating ends the access of users and keeps their data. Reactivating
# gives the access back.
class Admin::DeactivationsController < Admin::BaseController
  before_action :set_user

  def create
    if @user == Current.user
      redirect_to admin_users_path, alert: t(".self")
    elsif @user.deactivate
      redirect_to admin_users_path, notice: t(".deactivated", email: @user.email_address)
    else
      redirect_to admin_users_path, alert: @user.errors.full_messages.to_sentence
    end
  end

  def destroy
    if @user.active?
      redirect_to admin_users_path, alert: t(".not_deactivated")
    else
      @user.reactivate
      redirect_to admin_users_path, notice: t(".reactivated", email: @user.email_address)
    end
  end

  private

  def set_user
    @user = User.find(params[:user_id])
  end
end
```

It inherits `Admin::BaseController`, which refuses everybody who is not an administrator.

The route is nested in the user's. In `config/routes.rb`, the admin namespace becomes:

```ruby
# config/routes.rb
namespace :admin do
  resource :theme, only: :show
  resources :users, except: %i[show destroy] do
    resource :deactivation, only: %i[create destroy]
  end
end
```

(The order of theme and users inside the namespace does not matter.)

Now the page.

In `app/views/admin/users/index.html.erb`, the email cell says when a user is deactivated, and the actions cell gets a form with a button:

```erb
<%# app/views/admin/users/index.html.erb (the two cells) %>
<td class="py-2 pe-2 break-all">
  <%= user.email_address %>
  <% if user.deactivated? %><span class="block text-sm text-base-content/80"><%= t(".deactivated") %></span><% end %>
</td>
<td class="py-2 pe-2"><%= t("users.roles.#{user.role}") %></td>
<td class="py-2">
  <div class="flex flex-wrap items-center gap-2">
    <%= render(Core::UI::LinkComponent.new(href: edit_admin_user_path(user))) do %><%= t(".edit") %><span class="sr-only"> <%= user.email_address %></span><% end %>
    <% unless user == Current.user %>
      <%= form_with url: admin_user_deactivation_path(user), method: (user.active? ? :post : :delete) do %>
        <%= render(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary, size: :xs)) do %><%= user.active? ? t(".deactivate") : t(".reactivate") %><span class="sr-only"> <%= user.email_address %></span><% end %>
      <% end %>
    <% end %>
  </div>
</td>
```

The status is a word under the email and not a column, so the table still fits 320 pixels. The same button deactivates or reactivates, and the hidden text names the user, as every other button of this kind does. An administrator has no button for themselves.

There is no confirmation on "Deactivate": it ends sessions and nothing else, and "Reactivate" undoes it.

The texts, in `config/locales/core/en.yml`:

```yaml
# config/locales/core/en.yml (merge in)
activerecord:
  errors:
    models:
      user:
        attributes:
          base:
            already_deactivated: This user is already deactivated.
            last_admin_deactivation: The only active administrator cannot be deactivated.
admin:
  deactivations:
    create:
      deactivated: "%{email} deactivated."
      self: You cannot deactivate yourself.
    destroy:
      not_deactivated: This user is not deactivated.
      reactivated: "%{email} reactivated."
  users:
    index:
      deactivate: Deactivate
      deactivated: Deactivated
      reactivate: Reactivate
```

Add the Italian twins and normalize.

The fixture `retired` and the old tests: if a test of an earlier chapter counts all the users, change the number.

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

Start the server, sign in as `demo-admin@example.com` and open Users. Deactivate `demo-user@example.com`: the notice says so, "Deactivated" shows under the email and the button reads "Reactivate". In a private window try to sign in as that user: the same message as a wrong password. Reactivate, and sign in.

Optionally, run `bin/ci`. It passes.

Commit: `Deactivate and reactivate users`.

## 11. Delete users for good, behind an option

Deactivation is enough for most installations. An application that holds personal data, though, sometimes has to delete the data of people who ask. So there is one more step, off by default: an administrator can delete deactivated users, and with them everything they own.

The option is an environment variable, `HOME_OFFICE_ENABLE_HARD_DELETE`, set to `1` or `true`. With the option off, the button does not exist and the route answers "not found", even to an administrator who posts the request by hand.

The tests first.

Copy [`test/models/user_deletion_test.rb`](../files/09-trash/test/models/user_deletion_test.rb). It checks that:

- destroying a user takes everything that user owns, kept and trashed, and the sessions, and nothing of anyone else's, and that `PRAGMA foreign_key_check` finds nothing wrong,
- only a deactivated user can be removed.

Run it. The first example passes at once: the foreign keys of chapters 3 and 5 already cascade from the user to the sessions, the entities, and from them to the items. It is there to say that it must stay so. The second fails until `removable?` exists, later in this step.

Copy [`test/controllers/admin/users_controller_test.rb`](../files/09-trash/test/controllers/admin/users_controller_test.rb).

It gains the group "deleting a user for good":

- with the option off there is no button and a hand-made request is a 404,
- with it on, Delete is offered only for deactivated users, with a confirmation that names the user and says "all its data",
- an administrator deletes a deactivated user and all the data of that user,
- an active user, oneself and an unknown user are refused,
- a regular user and a visitor are kept out.

The group sets the option for each example and restores it afterwards:

```ruby
# test/controllers/admin/users_controller_test.rb (the helper)
def with_hard_delete(on)
  saved = Rails.configuration.x.hard_delete_users
  Rails.configuration.x.hard_delete_users = on
  yield
ensure
  Rails.configuration.x.hard_delete_users = saved
end
```

Copy [`test/system/admin_users_test.rb`](../files/09-trash/test/system/admin_users_test.rb) again, now with its group "with hard delete switched on": a deactivated user is deleted after a confirmation, and axe runs with the confirmation open in both themes.

Run them. They fail.

The option is read once, at boot:

```ruby
# config/initializers/home_office.rb
# Option to delete users for good.
#
# Off unless the person running the app switches it on. An admin can then purge
# deactivated users and all their data.
Rails.application.configure do
  config.x.hard_delete_users = ENV["HOME_OFFICE_ENABLE_HARD_DELETE"].to_s.downcase.in?(%w[1 true])
end
```

Views ask through a helper, so they do not read the configuration:

```ruby
# app/helpers/application_helper.rb
module ApplicationHelper
  def hard_delete_users? = Rails.configuration.x.hard_delete_users
end
```

The model knows who may be removed. In `app/models/user.rb`, after `reactivate`:

```ruby
# app/models/user.rb (after reactivate)
# Whether the user may be deleted for good.
#
# Only someone already deactivated, and so never the administrator keeping the
# app.
def removable? = deactivated?
```

The controller. In `app/controllers/admin/users_controller.rb`, `destroy` joins `set_user`, and a second filter guards it:

```ruby
# app/controllers/admin/users_controller.rb (top)
before_action :set_user, only: %i[edit update destroy]
before_action :require_hard_delete, only: :destroy
```

```ruby
# app/controllers/admin/users_controller.rb (after update)
# Deletes the user for good.
#
# Everything the database cascades goes with the user. The option must be on and
# the user deactivated first.
def destroy
  if @user == Current.user || !@user.removable?
    redirect_to admin_users_path, alert: t(".not_removable")
  else
    @user.destroy!
    redirect_to admin_users_path, notice: t(".deleted", email: @user.email_address), status: :see_other
  end
end
```

```ruby
# app/controllers/admin/users_controller.rb (private)
def require_hard_delete
  head :not_found unless Rails.configuration.x.hard_delete_users
end
```

The route gets its `destroy` back. In `config/routes.rb`, `resources :users, except: :show do` (it was `except: %i[show destroy]`).

`@user.destroy!` is one statement for the programmer and a cascade for the database: the sessions, the entities, and with them the items, all by foreign keys. There is no code to forget when a module adds a record.

The page. In `app/views/admin/users/index.html.erb`, in the `div` of the actions cell, after the `unless` block of step 10:

```erb
<%# app/views/admin/users/index.html.erb (in the actions div, after the deactivate form) %>
<% if hard_delete_users? && user.removable? && user != Current.user %>
  <%= render(Core::UI::ModalComponent.new(id: "delete-user-#{user.id}", title: t(".delete_title"), trigger: safe_join([t(".delete"), tag.span(" #{user.email_address}", class: "sr-only")]), trigger_variant: :danger, trigger_size: :xs)) do %>
    <p class="mb-4"><%= t(".delete_warning", email: user.email_address) %></p>
    <%= form_with url: admin_user_path(user), method: :delete do %>
      <%= render(Core::UI::ButtonComponent.new(type: :submit, variant: :danger)) { t(".delete_confirm") } %>
    <% end %>
  <% end %>
<% end %>
```

The texts, in `config/locales/core/en.yml`:

```yaml
# config/locales/core/en.yml (merge in)
admin:
  users:
    destroy:
      deleted: "%{email} deleted for good."
      not_removable: Deactivate this user before deleting the account.
    index:
      delete: Delete
      delete_confirm: Delete user
      delete_title: Delete this user for good?
      delete_warning: "%{email} and all its data will be deleted for good. This cannot be undone."
```

Add the Italian twins and normalize.

Run `bin/rails test` and `bin/rails test:system`. Everything passes.

Start the server with the option on: `HOME_OFFICE_ENABLE_HARD_DELETE=1 bin/rails server`.

Deactivate a user: a red Delete button appears beside "Reactivate". Without the variable it does not. Do not delete anyone you need: `bin/rails db:seed` recreates the demo users.

Optionally, run `bin/ci`. It passes.

Commit: `Hard delete of users behind an option`.

## 12. Demo data in the trash

The trash page, the places page and the sidebar count have nothing to show in a fresh development database. Add three things to the demo user's trash, at different ages.

Copy [`test/seeds_test.rb`](../files/09-trash/test/seeds_test.rb). It gains an example, and three existing ones look only at the items in view, since the trash is now part of what the seeds make:

```ruby
# test/seeds_test.rb (the new example)
it "puts one event, one task and one todo of the demo user in the trash, at different ages, again on every run" do
  load_seed_as_development
  demo = User.find_by!(email_address: "demo-user@example.com")
  trashed = Planner::Item.owned_by(demo).trashed.eager_load(:entity).order("core_entities.deleted_at").to_a
  _(trashed.map(&:class)).must_equal [Planner::Task, Planner::Event, Planner::Todo]
  load_seed_as_development
  _(Planner::Item.owned_by(demo).trashed.count).must_equal 3
  _(Core::Entity.purgeable.where(user: demo)).must_be :empty?
end
```

The three that changed ask `.kept` of the events, the tasks and the todos they count.

Run it. It fails.

At the end of `db/seeds.rb`:

```ruby
# db/seeds.rb (at the end)
# Things in the trash.
#
# One of each kind, at a different age (the task is close to its 30 days), so
# the trash page and the sidebar count have something to show. Each run trashes
# them again, so their ages start over.
[
  [Planner::Event, {title: "Old team lunch", day: Date.current - 4, start_time: "12:30", end_time: "14:00"}, 3.days],
  [Planner::Task, {title: "Return the parcel", day: Date.current - 9}, 26.days],
  [Planner::Todo, {title: "Learn the accordion"}, 1.day]
].each do |type, attrs, age|
  item = type.create!(attrs.merge(user: demo_user))
  item.entity.update_columns(deleted_at: Time.current - age)
end
```

Nothing else is needed for a re-run: the seeds delete the demo user's items and make them again, and that wipe covers the ones in the trash. The new todo goes to the bottom of the list, so the positions of the todos in view are still 1 to 6.

The task has been in the trash for 26 days, four days from being purged, so the job of step 9 does not remove it yet.

Run the test, `bin/rails test test/seeds_test.rb`. Then run `bin/rails db:seed`, sign in as `demo-user@example.com`, and look at the sidebar (the badge says 3), the places page and the trash.

Optionally, run `bin/ci`. It passes.

Commit: `Add demo data in the trash`.

## 13. Final checks

Run `bin/ci`, then do what the tests cannot:

- Run `bin/rails db:seed`, sign in as `demo-user@example.com` and look at the sidebar. "Trash" is beside "Preferences", with a badge: 3. The badge is readable in both themes.
- Open the trash from the sidebar. One card, "Planner", with "1 event", "1 task" and "1 todo". Open the card: three rows, the newest first (the todo, the event, the task). Each says its kind and the day it was trashed. The event says its day and times, the task its day and "All day", the todo has only kind and the day it was trashed.
- Use the tabs. Each has its count, and the current one is marked. Copy the address of "Tasks" and open it in another tab.
- Restore the task with the keyboard. The row goes, the notice says so, the count in the sidebar goes down, and the focus is on the page heading and not lost. Open the schedule and go back to the week of nine days ago: the task is there, on the day it was.
- Delete an event from its page: the notice says it went to the trash. Open the agenda and the calendar: it is gone from both. Open the trash: it is the first row.
- Delete a todo from its row on the list: the dialog says that it goes to the trash for 30 days. Confirm. Restore it from the trash: it is back in the place it had, not at the end.
- Move a todo down over a trashed one: the notice says a position among the visible todos, with no gaps.
- Tick two todos and use "Delete all done". The dialog says how many. After, the button is gone. Open the trash: both are there.
- Copy the address of a trashed event's page (from the history of your browser, or the page before you deleted it) and open it: a not-found page.
- Empty the trash. The dialog says how many items go and that it cannot be undone. After, "The trash is empty.", and the sidebar badge is gone.
- Open the places page as a user with an empty trash: the card shows "0 events", "0 tasks", "0 todos". Zero counts stay visible.
- Sign in as another user and check that the first user's trash is not visible: counts, rows, and restore of an address from the first.
- Change the language to Italian: "Cestino", "Ripristina", "Svuota il cestino", the counts and the notices are Italian.
- Open Users as an administrator. Deactivate a user, and try to sign in as that user: the answer is the same as for a wrong password. Reactivate the user. The button of the last active administrator, and your own, does not exist.
- Restart the server with `HOME_OFFICE_ENABLE_HARD_DELETE=1`. Deactivate a user: Delete shows, with a confirmation that names the user. Without the variable, it does not.
- Run `bin/rails runner 'Core::PurgeTrashJob.perform_now'`. Nothing in the trash is older than 30 days, so nothing goes. In `bin/rails console`, set `Core::Entity.trashed.first.update_columns(deleted_at: 31.days.ago)` and run the job again: that item is gone from the database, record and all.
- Look at the places page and the trash page at 320 pixels and at 200% zoom, in both themes. Nothing is cut off or scrolls sideways.
- Look at the cards with a very long word in them in Lookbook: it breaks inside the card.
- Open the browser's console on the trash page and the places page: no Content Security Policy errors.

## Checkpoint

Where you are: [`files/09-trash/`](../files/09-trash/) holds the 106 files of this chapter.

`bin/ci` passes.

Deleting an event, a task or a todo sends it to a trash for 30 days. A person sees how much is there from the sidebar, finds it on a page of places, browses the Planner's trash by kind, restores items or empties the trash, and a job removes what is older than 30 days. Done todos are cleared with one button. An administrator can deactivate and reactivate users, and, if the installation allows it, delete a deactivated user for good.

Next: [Chapter 10](10-navigation.md) adds navigation.
