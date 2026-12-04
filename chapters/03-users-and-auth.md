# 3 - Users and authentication

This chapter adds users and signing in. It starts from Rails' own authentication generator, trims it to what this application needs, and adds roles, a rule that keeps at least one administrator, pages where an administrator manages users, a setup task that creates the first administrator, and an administrator-only page that shows every component of chapter 2 on one screen.

At the end, every page of the application requires a signed-in user. Regular users still have only the home page; the sidebar and the preferences come in chapter 4.

## What you will have at the end

- `User`, `Session` and `Current`, a sign-in page and a sign-out button, built on the generator's code.
- Two roles, `admin` and `user`, and a guard that refuses to demote the last administrator.
- `Admin::UsersController`: an administrator lists, creates and edits users. There is no public sign-up and no password reset; an administrator sets passwords.
- `bin/rails home_office:setup`, which creates the first administrator, and demo users in the development seeds.
- Flash messages in the layout.
- The Theme page, `/admin/theme`.
- Tests for each of these, including accessibility checks of every new page and a check at 320 pixels.

## The files for this chapter

Every file this chapter adds or changes is in [`files/03-users-and-auth/`](../files/03-users-and-auth/), at the same path it has in the application: 58 files. The text shows the parts that teach something and links the locale files, most tests and the generator's unchanged code. When in doubt, compare your file with the copy there.

The migration file names in the directory carry the timestamps of the original application. Yours will have the timestamps of the day you generate them.

The tests in this chapter use Rails' fixtures: `fixtures :all` in `test/test_helper.rb` loads every file in `test/fixtures/` before each test, so test data is declared in YAML and there are no factories. `users.yml`, in step 3, is the first fixture file.

---

## 1. Generate the authentication

Rails 8 ships an authentication generator. It writes plain code into the application, with no gem behind it, so you can read all of it.

```bash
bin/rails generate authentication
```

It creates the `User`, `Session` and `Current` models, a `SessionsController`, an `Authentication` concern included in `ApplicationController`, an Action Cable connection that identifies the signed-in user, a sign-in view, two migrations, test files, and a password reset flow. It also enables the [bcrypt](https://github.com/bcrypt-ruby/bcrypt-ruby) gem in the `Gemfile`; `has_secure_password` uses it to store passwords as digests.

You will be modifying the migration files shortly, so do not migrate the database yet.

This application has no password reset. An administrator sets passwords. Remove everything the generator wrote for the reset:

```bash
rm app/controllers/passwords_controller.rb app/mailers/passwords_mailer.rb
rm -r app/views/passwords app/views/passwords_mailer
rm test/controllers/passwords_controller_test.rb test/mailers/previews/passwords_mailer_preview.rb
```

In `config/routes.rb`, delete the line `resources :passwords, param: :token`, and change `resource :session` to `resource :session, only: %i[new create destroy]`, because the controller has only those three actions.

The generator also wrote `test/controllers/sessions_controller_test.rb` and `test/models/user_test.rb`. The generated versions refer to the password reset: delete both now. Steps 4 and 5 write them again.

The generated sign-in view links to the removed reset page. Replace the contents of `app/views/sessions/new.html.erb` with a placeholder; step 5 writes the real page:

```erb
<%# Placeholder: the real sign-in page is written in step 5 %>
<h1>Sign in</h1>
```

The generated Ruby does not follow Standard's style, and `bin/ci` fails on lint until it does. Fix it now, as you will after every generator in this tutorial:

```bash
bin/rails standard:fix
```

It rewrites everything it can, but two offenses of the same kind remain, `Lint/AssignmentInCondition: Wrap assignment in parentheses if intentional`. In `app/controllers/sessions_controller.rb`, change `if user = User.authenticate_by(...)` to `if (user = User.authenticate_by(...))`. The other one is in `app/channels/application_cable/connection.rb`; leave it, because step 3 replaces that method with a version that already has the parentheses.

## 2. The tables

Edit the two migrations the generator wrote.

In step 3 the model will lowercase and trim every email address before saving it. The database enforces the same rule: the unique index refuses duplicates, and it does so reliably, which a model validation cannot, because two requests can both pass the validation before either one saves. A check constraint refuses an address that is not already trimmed and lowercase, so "<Ann@Example.com>" and "<ann@example.com>" can never both exist, even if a row is written without going through the model.

Remember that the filenames of your generated migrations will be different.

```ruby
# db/migrate/20261009143006_create_users.rb
class CreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.string :email_address, null: false
      t.string :password_digest, null: false

      t.timestamps
    end
    add_index :users, :email_address, unique: true
    add_check_constraint :users, "email_address = lower(trim(email_address))", name: "chk_users_email_normalized"
  end
end
```

SQLite's lower() only handles ASCII letters and trim() only removes spaces, so the constraint is a safety net behind the `normalizes` declaration in the model, which handles the full range of characters.

The database deletes sessions together with their user, so the foreign key gets `on_delete: :cascade`:

```ruby
# db/migrate/20261009143007_create_sessions.rb
class CreateSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :sessions do |t|
      t.references :user, null: false, foreign_key: {on_delete: :cascade}
      t.string :ip_address
      t.string :user_agent

      t.timestamps
    end
  end
end
```

The role is a third migration. Generate it, then edit it:

```bash
bin/rails generate migration AddRoleToUsers
```

```ruby
# db/migrate/20261009143008_add_role_to_users.rb
class AddRoleToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :role, :string, null: false, default: "user"
    add_check_constraint :users, "role IN ('admin', 'user')", name: "chk_users_role"
  end
end
```

- The role is a string column, not an integer, so the database holds readable values.
- Every rule of the data that the database can express is a constraint. The model validates, for good error messages; the database refuses what slips past it. The test below checks the database on its own, by inserting rows with SQL.

Run `bin/rails db:migrate`.

Write the test that talks to the database directly. [`test/db/users_constraints_test.rb`](../files/03-users-and-auth/test/db/users_constraints_test.rb) has five examples; three of them:

```ruby
# test/db/users_constraints_test.rb (the start)
require "test_helper"

describe "users and sessions constraints" do
  let(:connection) { ActiveRecord::Base.connection }

  def insert_user(email: "new@example.com", role: "user")
    connection.execute(<<~SQL)
      INSERT INTO users (email_address, password_digest, role, created_at, updated_at)
      VALUES ('#{email}', 'digest', '#{role}', '2026-01-01', '2026-01-01')
    SQL
  end

  it "rejects an email that is not trimmed and lower case" do
    _ { insert_user(email: "New@Example.com") }.must_raise ActiveRecord::StatementInvalid
  end

  it "rejects an unknown role" do
    _ { insert_user(role: "boss") }.must_raise ActiveRecord::StatementInvalid
  end

  it "rejects a duplicate email" do
    _ { insert_user(email: users(:admin).email_address) }.must_raise ActiveRecord::StatementInvalid
  end
end
```

The other two check that deleting a user deletes its sessions, once in SQL and once through `user.destroy`. The file uses `users(:admin)`, a fixture that the next step creates, so it cannot pass yet.

## 3. Models, fixtures and the first guard

Replace the generated `User`. The role is an `enum` with string values, and the sessions are deleted without being loaded:

```ruby
# app/models/user.rb
class User < ApplicationRecord
  has_secure_password
  # delete_all: strict loading forbids loading the sessions just to destroy them
  has_many :sessions, dependent: :delete_all
  enum :role, {admin: "admin", user: "user"}, default: :user, validate: true
  normalizes :email_address, with: ->(e) { e.strip.downcase }
end
```

- `validate: true` makes an unknown role a validation error instead of an `ArgumentError`, so a forged form field produces a form error.
- `dependent: :delete_all` is there because chapter 1 turned strict loading on: `dependent: :destroy` would load the sessions to destroy them one by one, and strict loading refuses that. The database cascade from step 2 does the same job for rows deleted by SQL.
- `normalizes` strips and lowercases the address before it is saved and before it is looked up, so `" Admin@Example.COM "` finds `admin@example.com`.

`Session` and `Current` stay as generated. `Session` is `belongs_to :user`; `Current` holds the session of the current request and delegates `user` to it, with `allow_nil: true`, so `Current.user` is `nil` when nobody is signed in.

Strict loading affects two more generated files. Both load a session's user, and nothing else loads it first, so ask for it up front with `includes(:user)`:

```ruby
# app/controllers/concerns/authentication.rb (the changed method)
def find_session_by_cookie
  Session.includes(:user).find_by(id: cookies.signed[:session_id]) if cookies.signed[:session_id]
end
```

```ruby
# app/channels/application_cable/connection.rb (the changed method)
def set_current_user
  if (session = Session.includes(:user).find_by(id: cookies.signed[:session_id]))
    self.current_user = session.user
  end
end
```

Now the test data. `TEST_PASSWORD` is the one password of every fixture user, defined in `test/test_helper.rb` before the fixtures load. A fixture file is ERB, so the digest is computed once, with the cheapest bcrypt cost to keep the tests fast:

```ruby
# test/test_helper.rb (additions)
require_relative "test_helpers/session_test_helper"

TEST_PASSWORD = "correct horse battery".freeze
```

The `require_relative` line was added by the generator, below `require "rails/test_help"`; add `TEST_PASSWORD` after the `Dir[...]` line.

```yaml
# test/fixtures/users.yml
<% digest = BCrypt::Password.create(TEST_PASSWORD, cost: BCrypt::Engine::MIN_COST) %>

admin:
  email_address: admin@example.com
  password_digest: <%= digest %>
  role: admin

other_admin:
  email_address: other-admin@example.com
  password_digest: <%= digest %>
  role: admin

member:
  email_address: member@example.com
  password_digest: <%= digest %>
  role: user
```

There are two administrators on purpose: the tests of the last-administrator guard in the next step demote one while the other remains.

The generated `test/test_helpers/session_test_helper.rb` stays as it is. It adds `sign_in_as(user)` and `sign_out` to every integration test: they create a session and set the signed cookie, with no form involved. Your copy matches [the one in the chapter's files](../files/03-users-and-auth/test/test_helpers/session_test_helper.rb).

The home page now requires authentication, and nothing can sign in yet, so open it up for the moment:

```ruby
# app/controllers/home_controller.rb
class HomeController < ApplicationController
  allow_unauthenticated_access # removed in step 5, when sign-in exists

  def show
  end
end
```

Add a test that says the password reset is gone, so that running the generator again does not bring it back unnoticed:

```ruby
# test/controllers/password_reset_removed_test.rb
require "test_helper"

class PasswordResetRemovedTest < ActionDispatch::IntegrationTest
  it "has no password reset page" do
    get "/passwords/new"
    assert_response :not_found
  end
end
```

Run `bin/rails test`: everything passes, including the constraints test from step 2.

Optionally, run `bin/ci`. It passes.

Commit: `Add users and sessions`.

## 4. Validations and the last administrator

Write the model test first. [`test/models/user_test.rb`](../files/03-users-and-auth/test/models/user_test.rb) has nine examples. These are the interesting ones:

```ruby
# test/models/user_test.rb (excerpt)
require "test_helper"

describe User do
  def build(**attributes)
    User.new({email_address: "new@example.com", password: TEST_PASSWORD}.merge(attributes))
  end

  it "requires a unique email address, ignoring case and spaces" do
    _(build(email_address: " ADMIN@example.com")).wont_be :valid?
  end

  it "requires a password of at least 12 characters on create" do
    _(build(password: "short")).wont_be :valid?
    _(build(password: "x" * 12)).must_be :valid?
  end

  it "keeps the password when updating without one" do
    user = users(:member)
    digest = user.password_digest
    user.update!(email_address: "renamed@example.com")
    _(user.reload.password_digest).must_equal digest
  end

  it "does not let the only admin be demoted" do
    users(:other_admin).update!(role: :user)
    admin = users(:admin)
    _(admin.update(role: :user)).must_equal false
    _(admin.errors[:role]).wont_be :empty?
  end

  it "lets one of two admins be demoted" do
    _(users(:other_admin).update(role: :user)).must_equal true
  end
end
```

The rest checks the normalization, the email format, the default role, and that Rails' validation messages come out in Italian (`rails-i18n`, added in chapter 2, provides them).

Run the file: the examples about validations and the guard fail, and the others already pass.

Add the validations and the guard to `User`:

```ruby
# app/models/user.rb (the whole class)
class User < ApplicationRecord
  has_secure_password
  # delete_all: strict loading forbids loading the sessions just to destroy them
  has_many :sessions, dependent: :delete_all
  enum :role, {admin: "admin", user: "user"}, default: :user, validate: true
  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :email_address, presence: true, uniqueness: true, format: {with: URI::MailTo::EMAIL_REGEXP}
  validates :password, length: {minimum: 12}, allow_nil: true
  validate :keep_an_admin, on: :update

  private

  # Application guard only; the database cannot express it
  def keep_an_admin
    return unless role_changed? && role_was == "admin"
    errors.add(:role, :last_admin) unless User.admin.where.not(id: id).exists?
  end
end
```

- `allow_nil: true` on the password lets an administrator edit a user without typing a new password: `has_secure_password` leaves `password` as `nil` when the form field is blank. On create, `has_secure_password` itself requires one.
- The guard runs only when the role of an administrator changes. "At least one administrator" is a rule about several rows, which a check constraint cannot express, so the model checks it.

`errors.add(:role, :last_admin)` looks the message up in the locale files. Add the model's attribute names and the message to `config/locales/core/en.yml`, under the top-level `en:`:

```yaml
activerecord:
  attributes:
    user:
      email_address: Email address
      password: Password
      password_confirmation: Password confirmation
      role: Role
  errors:
    models:
      user:
        attributes:
          role:
            last_admin: "cannot be changed: this is the last administrator"
```

Every key needs its Italian twin, and you do not have to write Italian: copy the same keys from this chapter's [`it.yml`](../files/03-users-and-auth/config/locales/core/it.yml) into `config/locales/core/it.yml`. Do the same for every locale edit in this chapter, then run `bundle exec i18n-tasks normalize`.

Rails reads these keys without a call to `t` that i18n-tasks can see, so it reports them as unused. Tell it to ignore them in `config/i18n-tasks.yml`:

```yaml
# config/i18n-tasks.yml (uncomment and change the activerecord line)
## Consider these keys used (Rails looks them up by itself):
ignore_unused:
  - "activerecord.*"
```

Run `bin/rails test`.

Optionally, run `bin/ci`. It passes.

Commit: `Validate users and guard the last admin`.

## 5. Sign in and out

Two generated files need real changes: the sessions controller, which has English text written into it, and the `Authentication` concern, which remembers the page a visitor asked for.

Write the controller test first. [`test/controllers/sessions_controller_test.rb`](../files/03-users-and-auth/test/controllers/sessions_controller_test.rb) has six examples. The important ones:

```ruby
# test/controllers/sessions_controller_test.rb (excerpt)
require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  def sign_in(email: users(:admin).email_address, password: TEST_PASSWORD)
    post session_path, params: {email_address: email, password: password}
  end

  it "signs in and returns to the requested page" do
    get root_path
    assert_redirected_to new_session_path
    sign_in
    assert_redirected_to root_url
    assert_equal 1, users(:admin).sessions.count
  end

  it "answers a wrong password and an unknown email the same way" do
    sign_in(password: "wrong password here")
    wrong_password = [response.location, flash[:alert]]
    sign_in(email: "nobody@example.com")
    assert_equal wrong_password, [response.location, flash[:alert]]
    assert_equal I18n.t("sessions.invalid"), flash[:alert]
  end

  it "refuses even the correct password after 10 failures" do
    10.times { sign_in(password: "wrong password here") }
    sign_in
    assert_redirected_to new_session_path
    assert_equal I18n.t("sessions.rate_limited"), flash[:alert]
    get root_path
    assert_redirected_to new_session_path
  end

  it "signs out and the old cookie no longer works" do
    sign_in
    follow_redirect!
    assert_select "p", text: /#{users(:admin).email_address}/
    delete session_path
    assert_redirected_to new_session_path
    assert_equal 0, users(:admin).sessions.count
    get root_path
    assert_redirected_to new_session_path
  end
end
```

The file also checks the form's markup and that the email address ignores case and spaces. Copy it whole.

The "refuses after 10 failures" test needs a working cache: Rails' `rate_limit` counts attempts in `Rails.cache`, and the test environment uses `:null_store`, which forgets everything. Switch it to a memory store, and clear the cache before every test so counts do not leak from one test to the next:

```ruby
# config/environments/test.rb (the changed line)
config.cache_store = :memory_store
```

```ruby
# test/test_helper.rb (inside ActiveSupport::TestCase, after `fixtures :all`)
# The rate limiter needs a real cache store, which must not keep counts between tests
setup { Rails.cache.clear }
```

Now the controller. The actions are the generator's, with the messages moved to the locale files:

```ruby
# app/controllers/sessions_controller.rb
class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[new create]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: t("sessions.rate_limited") }

  def new
  end

  def create
    if (user = User.authenticate_by(params.permit(:email_address, :password)))
      start_new_session_for user
      redirect_to after_authentication_url
    else
      redirect_to new_session_path, alert: t("sessions.invalid")
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end
end
```

- `User.authenticate_by` finds the user by email address and checks the password in constant time, even when no user matches. With one message for both failures, the form does not tell an attacker which addresses exist.
- `rate_limit` allows ten attempts in three minutes, per IP address, and then answers with a redirect to the form.
- `status: :see_other` after `destroy` makes the browser follow the redirect with a GET, as Turbo expects after a `DELETE`.

The generated concern remembers the page a visitor asked for, whatever the request method. Only a `GET` can be repeated by redirecting, so restrict it:

```ruby
# app/controllers/concerns/authentication.rb (the changed method)
def request_authentication
  # Only a GET can be repeated after signing in
  session[:return_to_after_authenticating] = request.url if request.get? || request.head?
  redirect_to new_session_path
end
```

Now the pages. Replace the placeholder with the real sign-in view, built from the components of chapter 2. `content_for :title` feeds the `page_title` helper from chapter 2, which writes the title of the page and the application's name into `<title>`:

```erb
<%# app/views/sessions/new.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full max-w-sm">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
  <%= form_with url: session_path do |form| %>
    <%= render Core::UI::FieldComponent.new(form:, attribute: :email_address, label: t(".email_address"), as: :email_field, autocomplete: "username", required: true, autofocus: true) %>
    <%= render Core::UI::FieldComponent.new(form:, attribute: :password, label: t(".password"), as: :password_field, autocomplete: "current-password", required: true) %>
    <%= render(Core::UI::ButtonComponent.new(type: :submit)) { t(".submit") } %>
  <% end %>
</div>
```

`autocomplete: "username"` and `"current-password"` are what password managers look for. The form has no `model:`, so the fields are named `email_address` and `password` at the top level of the parameters, which is what `authenticate_by(params.permit(:email_address, :password))` reads.

The home page now says who is signed in and has the sign-out button, a form that sends a `DELETE`:

```erb
<%# app/views/home/show.html.erb %>
<div>
  <h1 class="text-3xl font-bold"><%= t(".title") %></h1>
  <p class="my-4"><%= t(".signed_in_as", email: Current.user.email_address) %></p>
  <%= form_with url: session_path, method: :delete do %>
    <%= render(Core::UI::ButtonComponent.new(type: :submit, variant: :ghost)) { t(".sign_out") } %>
  <% end %>
</div>
```

Remove the `allow_unauthenticated_access` line from `HomeController`, so it is back to what chapter 1 generated.

The texts go in `config/locales/core/en.yml`. Add these keys (top level of `en:`), and copy their Italian twins from `it.yml`:

```yaml
home:
  show:
    sign_out: Sign out
    signed_in_as: Signed in as %{email}.
    title: Home Office
sessions:
  invalid: Try another email address or password.
  new:
    email_address: Email address
    password: Password
    submit: Sign in
    title: Sign in
  rate_limited: Too many attempts. Try again later.
```

`home.show.title` exists already: edit the view only, not the key.

Run `bundle exec i18n-tasks normalize` after editing the files.

The tests of the home page fail for an anonymous visitor now. Update them to sign in. In the controller test, the `sign_in_as` helper of step 3 does it without a form, and the anonymous case gets a test of its own:

```ruby
# test/controllers/home_controller_test.rb
require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  it "serves the placeholder home page to a signed-in user" do
    sign_in_as users(:admin)
    get root_path
    assert_response :success
    assert_select "h1", text: I18n.t("home.show.title")
  end

  it "sends an anonymous visitor to sign in" do
    get root_path
    assert_redirected_to new_session_path
  end
end
```

A system test has a real browser, so it signs in through the form. Add that to the base class, and use it in the home page test:

```ruby
# test/application_system_test_case.rb (a new method in the class)
def sign_in_through_form(user, password: TEST_PASSWORD)
  # A request from the previous test's page can reach a busy server after that
  # test ended, when the session no longer exists. The server redirects the
  # request to the sign-in page and stores the requested address in the session
  # cookie, as the page to open after signing in. This sign-in then ends on that
  # page and not on the home page, and the test fails at the home page check.
  #
  # Deleting all cookies before signing in removes the stored address.
  page.driver.browser.manage.delete_all_cookies
  visit new_session_path
  fill_in I18n.t("sessions.new.email_address"), with: user.email_address
  fill_in I18n.t("sessions.new.password"), with: password
  click_button I18n.t("sessions.new.submit")
  assert_selector "h1", text: I18n.t("home.show.title")
end
```

The method starts by deleting the cookies of the browser, and the comment says why. The failure this prevents is easy to miss: a sign-in lands on the wrong page now and then, mostly on a busy machine.

```ruby
# test/system/home_test.rb
require "application_system_test_case"

class HomeTest < ApplicationSystemTestCase
  it "shows the home page without axe violations" do
    sign_in_through_form users(:admin)
    visit root_path
    assert_selector "h1", text: I18n.t("home.show.title")
    assert_accessible
  end
end
```

Action Cable's websocket connection follows the same rule as the pages: only a signed-in user may connect. Test it:

```ruby
# test/channels/application_cable/connection_test.rb
require "test_helper"

class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  it "connects a signed-in user under strict loading" do
    session = users(:admin).sessions.create!
    cookies.signed[:session_id] = session.id
    connect
    _(connection.current_user).must_equal users(:admin)
  end

  it "refuses an anonymous connection" do
    assert_reject_connection { connect }
  end
end
```

Run `bin/rails test`, then `bin/rails test:system`.

Optionally, run `bin/ci`. It passes.

Commit: `Sign in and out`.

To see it, create a user in the console (`bin/rails console`, then `User.create!(email_address: "me@example.com", password: "at least twelve characters")`), start `bin/rails server`, and sign in at <http://localhost:3000>. Step 8 gives you a better way to make the first user.

## 6. Flash messages in the layout

`redirect_to ..., alert: "..."` stores the message in the flash, and nothing shows it yet. The `FlashComponent` of chapter 2 draws a message with the right role, `alert` for errors and `status` for notices, so a screen reader announces both. Render one per flash entry, in the layout, above the page:

```erb
<%# app/views/layouts/application.html.erb (the <main> element) %>
<main class="container mx-auto mt-8 px-5">
  <% flash.each do |kind, message| %>
    <%= render Core::UI::FlashComponent.new(kind:, message:) %>
  <% end %>
  <%= yield %>
</main>
```

The element was `<main class="container mx-auto mt-28 px-5 flex">`: the new one drops `flex`, so the flash and the page stack, and shrinks the top margin. The component renders nothing for a kind it does not know or an empty message.

Run `bin/rails test:system`.

Optionally, run `bin/ci`. It passes.

Commit: `Show flash messages in the layout`.

## 7. User management for administrators

Administrators manage users in `/admin/users`: a list, a form to create a user, a form to edit one. There is no delete and no deactivation: that comes with the trash, in chapter 9.

Write the controller test first, [`test/controllers/admin/users_controller_test.rb`](../files/03-users-and-auth/test/controllers/admin/users_controller_test.rb). Its first examples are about who may do what, because authorization is the part to get right.

```ruby
# test/controllers/admin/users_controller_test.rb (the start)
require "test_helper"

class Admin::UsersControllerTest < ActionDispatch::IntegrationTest
  def valid_params(**overrides)
    {user: {email_address: "new@example.com", role: "user", password: TEST_PASSWORD, password_confirmation: TEST_PASSWORD}.merge(overrides)}
  end

  it "sends anonymous visitors to sign in" do
    get admin_users_path
    assert_redirected_to new_session_path
    assert_no_difference "User.count" do
      post admin_users_path, params: valid_params
    end
    assert_redirected_to new_session_path
  end

  it "keeps regular users out of every admin page and action" do
    sign_in_as users(:member)
    get admin_users_path
    assert_redirected_to root_path
    assert_equal I18n.t("admin.forbidden"), flash[:alert]
    get new_admin_user_path
    assert_redirected_to root_path
    get edit_admin_user_path(users(:admin))
    assert_redirected_to root_path
    assert_no_difference "User.count" do
      post admin_users_path, params: valid_params
    end
    patch admin_user_path(users(:admin)), params: {user: {email_address: "taken-over@example.com"}}
    assert_equal "admin@example.com", users(:admin).reload.email_address
  end

  it "does not let a regular user make themself an administrator" do
    sign_in_as users(:member)
    patch admin_user_path(users(:member)), params: {user: {role: "admin"}}
    assert_equal "user", users(:member).reload.role
  end
end
```

The rest of the file, under `describe "as an admin"`, checks the list, that the "leave blank to keep the password" hint shows only when editing, that a created user can sign in, the error summary, that a blank password keeps the old one, that changing a password ends the user's other sessions, and the last-administrator guard. It also checks that a request other than a `GET` is not remembered for after sign-in. Copy the whole file.

Add the routes. `show` and `destroy` are left out until something needs them:

```ruby
# config/routes.rb (inside Rails.application.routes.draw)
namespace :admin do
  resources :users, except: %i[show destroy]
end
```

The base controller of everything under `/admin`:

```ruby
# app/controllers/admin/base_controller.rb
class Admin::BaseController < ApplicationController
  before_action :require_admin

  private

  def require_admin
    redirect_to root_path, alert: t("admin.forbidden") unless Current.user.admin?
  end
end
```

`require_authentication` runs before `require_admin`, because the concern declares its `before_action` first; `Current.user` cannot be `nil` here. Every future administrator-only controller inherits from this one.

```ruby
# app/controllers/admin/users_controller.rb
class Admin::UsersController < Admin::BaseController
  before_action :set_user, only: %i[edit update]

  def index
    @users = User.order(:email_address)
  end

  def new
    @user = User.new
  end

  def create
    @user = User.new(user_params)
    if @user.save
      redirect_to admin_users_path, notice: t(".created")
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @user.update(user_params)
      end_other_sessions(@user) if @user.saved_change_to_password_digest?
      redirect_to admin_users_path, notice: t(".updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  private

  def set_user
    @user = User.find(params[:id])
  end

  def user_params
    params.expect(user: [:email_address, :role, :password, :password_confirmation])
  end

  # A new password should log the user out everywhere, except the admin doing the change
  def end_other_sessions(user)
    user.sessions.where.not(id: Current.session.id).delete_all
  end
end
```

- `params.expect` is the Rails 8 replacement for `require(...).permit(...)`: a malformed `user` parameter answers with `400 Bad Request` instead of an error page.
- `status: :unprocessable_content` is the status Turbo needs to show the form again with its errors.
- The role is in the permitted parameters because only administrators reach this controller.

The views follow the shape of a record's page from chapter 2: the heading with the way back under it, the form, the actions row. `new.html.erb` and `edit.html.erb` differ only in the title:

```erb
<%# app/views/admin/users/new.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full max-w-md">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title"), back_href: admin_users_path, back_label: t("admin.users.back")) %>
  <%= render "form", user: @user %>
  <%= render(Core::UI::FormActionsComponent.new) do |actions| %>
    <% actions.with_primary do %>
      <%= render(Core::UI::ButtonComponent.new(type: :submit, form: "user-form")) { t("admin.users.form.submit") } %>
    <% end %>
  <% end %>
</div>
```

```erb
<%# app/views/admin/users/edit.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full max-w-md">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title"), back_href: admin_users_path, back_label: t("admin.users.back")) %>
  <%= render "form", user: @user %>
  <%= render(Core::UI::FormActionsComponent.new) do |actions| %>
    <% actions.with_primary do %>
      <%= render(Core::UI::ButtonComponent.new(type: :submit, form: "user-form")) { t("admin.users.form.submit") } %>
    <% end %>
  <% end %>
</div>
```

The submit button sits in the actions row, below the form, so it is outside the `<form>` element; `form: "user-form"` ties it to the form by its `id`. The form itself:

```erb
<%# app/views/admin/users/_form.html.erb %>
<%= form_with model: [:admin, user], id: "user-form" do |form| %>
  <%= render Core::UI::ErrorSummaryComponent.new(record: user) %>
  <%= render Core::UI::FieldComponent.new(form:, attribute: :email_address, label: User.human_attribute_name(:email_address), as: :email_field, autocomplete: "off", required: true) %>
  <%= render Core::UI::FieldComponent.new(form:, attribute: :role, label: User.human_attribute_name(:role), as: :select, choices: User.roles.keys.map { [t("users.roles.#{it}"), it] }) %>
  <%= render Core::UI::FieldComponent.new(form:, attribute: :password, label: User.human_attribute_name(:password), as: :password_field, hint: (user.new_record? ? t(".password_hint_new", count: 12) : t(".password_hint", count: 12)), autocomplete: "new-password", required: user.new_record?) %>
  <%= render Core::UI::FieldComponent.new(form:, attribute: :password_confirmation, label: User.human_attribute_name(:password_confirmation), as: :password_field, autocomplete: "new-password", required: user.new_record?) %>
<% end %>
```

- `User.human_attribute_name` reads the labels added in step 4: one translation for the label in every form and table that mentions the attribute.
- The password is required only for a new user. On an existing user the hint says that a blank field keeps the current password; a new user has nothing to keep.
- `ErrorSummaryComponent` shows the errors above the form and takes the focus when the page loads, and each error links to its field; the system test below checks both.

The list is a real `<table>` with a caption for screen readers, and the email address and role of each user. `break-all` lets a long address wrap instead of widening the page at 320 pixels. Each edit link says "Edit" and, for a screen reader, whose user:

```erb
<%# app/views/admin/users/index.html.erb %>
<% content_for :title, t(".title") %>
<div class="w-full">
  <%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
  <%= render(Core::UI::PageToolbarComponent.new) do |toolbar| %>
    <% toolbar.with_leading do %>
      <%= render(Core::UI::ButtonComponent.new(href: new_admin_user_path)) { t(".new") } %>
    <% end %>
  <% end %>
  <%# Plain table markup; emails wrap so 320 px does not scroll sideways %>
  <table class="w-full text-left">
    <caption class="sr-only"><%= t(".caption") %></caption>
    <thead>
      <tr>
        <th scope="col" class="py-2 pe-2"><%= User.human_attribute_name(:email_address) %></th>
        <th scope="col" class="py-2 pe-2"><%= User.human_attribute_name(:role) %></th>
        <th scope="col" class="py-2"><span class="sr-only"><%= t(".actions") %></span></th>
      </tr>
    </thead>
    <tbody>
      <% @users.each do |user| %>
        <tr class="border-t border-base-300">
          <td class="py-2 pe-2 break-all"><%= user.email_address %></td>
          <td class="py-2 pe-2"><%= t("users.roles.#{user.role}") %></td>
          <td class="py-2">
            <%= render(Core::UI::LinkComponent.new(href: edit_admin_user_path(user))) do %><%= t(".edit") %><span class="sr-only"> <%= user.email_address %></span><% end %>
          </td>
        </tr>
      <% end %>
    </tbody>
  </table>
</div>
```

Add a link to the page from the home page, for administrators only:

```erb
<%# app/views/home/show.html.erb (after the "signed in as" paragraph) %>
<% if Current.user.admin? %>
  <p class="mb-4"><%= render(Core::UI::LinkComponent.new(href: admin_users_path)) { t(".users") } %></p>
<% end %>
```

This block is for everything an administrator sees on the page; step 10 adds a second link to it.

The texts. Add to `en:` in `config/locales/core/en.yml`, and the Italian ones from `it.yml` to your `it.yml`:

```yaml
admin:
  forbidden: You do not have access to that page.
  users:
    back: Back to users
    create:
      created: User created.
    edit:
      title: Edit user
    form:
      password_hint: Leave blank to keep the current password. At least %{count} characters.
      password_hint_new: At least %{count} characters.
      submit: Save
    index:
      actions: Actions
      caption: Users and their roles
      edit: Edit
      new: New user
      title: Users
    new:
      title: New user
    update:
      updated: User updated.
users:
  roles:
    admin: Administrator
    user: User
```

and, under the existing `home.show`, a key `users: Users`. The role names are looked up with a key built at run time (`t("users.roles.#{it}")`). i18n-tasks guesses its usage from the part written out, thanks to `strict: false` from chapter 1, so it needs no entry in the ignored keys.

Run `bundle exec i18n-tasks normalize` and `bin/rails test`.

Optionally, run `bin/ci`. It passes.

Commit: `Add user management for admins`.

## 8. The setup task and demo seeds

A fresh install has no user and the application has no sign-up, so nobody could sign in. The application needs a way to create the first administrator. This step builds it as a rake task, `home_office:setup`, and runs it at the end of the step, once everything is in place.

The task takes the administrator's email address as an argument, and asks for it when you leave the argument out. The password comes from the `HOME_OFFICE_ADMIN_PASSWORD` environment variable, or, in a terminal, from a hidden prompt asked twice. The task is safe to repeat: if an administrator exists, it says so and changes nothing.

The task is a thin shell around two classes in the `Core` module: a `Runner` that runs an ordered list of steps, and the `AdminStep`, the first step. Chapter 4 lets modules register their own steps.

Write the tests first. [`test/models/core/setup/admin_step_test.rb`](../files/03-users-and-auth/test/models/core/setup/admin_step_test.rb) has six examples: the happy path with a password from the environment, skipping when an administrator exists, a password that is too short, no password and no terminal, an email asked for and a password typed twice, and a typed password that does not match. [`runner_test.rb`](../files/03-users-and-auth/test/models/core/setup/runner_test.rb) checks that the runner prints each step's title and result in order, and [`home_office_setup_test.rb`](../files/03-users-and-auth/test/tasks/home_office_setup_test.rb) runs the task itself. Copy the three.

The step is a plain object with a `title` and a `call(context)` that returns a line to print. Everything it needs comes in through the context, so the tests give it fake input, output and password reader, and nothing touches the real terminal:

```ruby
# app/models/core/setup/context.rb
Core::Setup::Context = Struct.new(:email, :input, :output, :env, :password_reader)
```

```ruby
# app/models/core/setup/error.rb
class Core::Setup::Error < StandardError; end
```

```ruby
# app/models/core/setup/admin_step.rb
class Core::Setup::AdminStep
  PASSWORD_VARIABLE = "HOME_OFFICE_ADMIN_PASSWORD"

  def title = I18n.t("core.setup.admin.title")

  def call(context)
    return I18n.t("core.setup.admin.skipped") if User.admin.exists?

    user = User.create!(email_address: email_from(context), password: password_from(context), role: :admin)
    I18n.t("core.setup.admin.created", email: user.email_address)
  rescue ActiveRecord::RecordInvalid => error
    raise Core::Setup::Error, error.record.errors.full_messages.to_sentence
  end

  private

  def email_from(context)
    context.email.presence || begin
      context.output.print I18n.t("core.setup.admin.email_prompt")
      context.input.gets.to_s.strip
    end
  end

  def password_from(context)
    context.env[PASSWORD_VARIABLE].presence || typed_password(context)
  end

  # A typed password is asked twice: nobody sees what they typed
  def typed_password(context)
    password = context.password_reader.call(I18n.t("core.setup.admin.password_prompt")).presence ||
      raise(Core::Setup::Error, I18n.t("core.setup.admin.no_password"))
    confirmation = context.password_reader.call(I18n.t("core.setup.admin.password_confirm_prompt"))
    raise Core::Setup::Error, I18n.t("core.setup.admin.password_mismatch") unless password == confirmation
    password
  end
end
```

- The validations of `User` do the checking: a password that is too short raises `ActiveRecord::RecordInvalid`, which the step turns into a `Core::Setup::Error` with the model's own message.
- `password_reader` is a callable. In a terminal it is `IO.console.getpass`, which does not echo; with no terminal it returns `nil`, and the step fails with a message about the environment variable.

```ruby
# app/models/core/setup/runner.rb
require "io/console"

# Ordered, re-runnable install steps. Modules add theirs through the manifest.
class Core::Setup::Runner
  def self.default_steps = [Core::Setup::AdminStep.new]

  def initialize(steps: self.class.default_steps, input: $stdin, output: $stdout, env: ENV,
    password_reader: ->(prompt) { IO.console&.getpass(prompt) })
    @steps = steps
    @input = input
    @output = output
    @env = env
    @password_reader = password_reader
  end

  def call(email: nil)
    context = Core::Setup::Context.new(email:, input: @input, output: @output, env: @env, password_reader: @password_reader)
    @steps.each do |step|
      @output.puts I18n.t("core.setup.running", title: step.title)
      @output.puts "  #{step.call(context)}"
    end
  end
end
```

The comment mentions the manifest, which chapter 4 adds. Now the task, which turns an error into a message and a failing exit status:

```ruby
# lib/tasks/home_office.rake
namespace :home_office do
  desc "Set up a fresh install: creates the first administrator (HOME_OFFICE_ADMIN_PASSWORD or a hidden prompt)"
  task :setup, [:email] => :environment do |_task, args|
    Core::Setup::Runner.new.call(email: args[:email])
  rescue Core::Setup::Error => error
    abort error.message
  end
end
```

The texts, added to `core:` in `config/locales/core/en.yml` (copy the Italian ones from `it.yml`):

```yaml
setup:
  admin:
    created: Created the administrator %{email}.
    email_prompt: "Email address of the administrator: "
    no_password: No password given. Set HOME_OFFICE_ADMIN_PASSWORD or run this task in a terminal.
    password_confirm_prompt: "Type the password again: "
    password_mismatch: The two passwords differ. Nothing was created.
    password_prompt: "Password (at least 12 characters, hidden): "
    skipped: An administrator exists already. Nothing changed.
    title: Administrator
  running: "Running: %{title}"
```

The development seeds get two demo users, so you can sign in without the task. The test of chapter 1 that runs the seeds twice now has records to check, and `find_or_create_by!` keeps it passing.

Replace the contents of `db/seeds.rb`. The comment at the top is the one the file keeps from now on:

```ruby
# db/seeds.rb
# Demo data only in development, and idempotent: running it again leaves the same data as running it once.
# Add records below this guard and keep test/seeds_test.rb green.
return unless Rails.env.development?

{"demo-admin@example.com" => :admin, "demo-user@example.com" => :user}.each do |email, role|
  User.find_or_create_by!(email_address: email) { |user| user.assign_attributes(role:, password: "development-only-password") }
end
```

Add an assertion to the seeds test, after the second comparison, that the demo administrator exists: `assert User.exists?(email_address: "demo-admin@example.com")`.

Everything is in place. Run `bin/rails test`, then the task, with your own address:

```bash
bin/rails "home_office:setup[you@example.com]"
```

It asks for a password twice, hidden, and creates the first administrator of your development database. Without the argument (`bin/rails home_office:setup`) it asks for the email address first.

Run it again to see it skip. Then run `bin/rails db:seed` and sign in with `demo-admin@example.com` and `development-only-password`, or with the account you just created.

Optionally, run `bin/ci`. It passes.

Commit: `Add the setup task and demo seeds`.

## 9. Accessibility tests for sign-in and administration

System tests drive a real browser. They check what the controller tests cannot: that a keyboard is enough, that focus goes where it should, that axe finds no violation, and that nothing breaks at 320 pixels.

Add a helper to the base class that runs a block in a narrow window and restores the width after it:

```ruby
# test/application_system_test_case.rb (a new method in the class)
# 320 px is the reflow width of WCAG 1.4.10
def small_screen(&block)
  page.driver.browser.manage.window.resize_to(320, 900)
  block.call
ensure
  page.driver.browser.manage.window.resize_to(1400, 1400)
end
```

Then two files. [`test/system/authentication_test.rb`](../files/03-users-and-auth/test/system/authentication_test.rb) signs in with the keyboard alone, checks that a failed sign-in is announced as an alert, and runs axe and the 320 pixel check; one example:

```ruby
# test/system/authentication_test.rb (one example)
it "signs in with the keyboard alone" do
  visit new_session_path
  page.send_keys users(:admin).email_address, :tab, TEST_PASSWORD, :enter
  assert_selector "h1", text: I18n.t("home.show.title")
end
```

[`test/system/admin_users_test.rb`](../files/03-users-and-auth/test/system/admin_users_test.rb) checks the list and the forms with axe, and the way focus moves after a failed save:

```ruby
# test/system/admin_users_test.rb (one example)
it "moves focus to the error summary and from there to the field" do
  visit new_admin_user_path
  fill_in User.human_attribute_name(:email_address), with: "new@example.com"
  fill_in User.human_attribute_name(:password), with: "short"
  fill_in User.human_attribute_name(:password_confirmation), with: "short"
  click_button I18n.t("admin.users.form.submit")
  assert_selector "#error-summary"
  assert_equal "error-summary", evaluate_script("document.activeElement.id")
  assert_accessible
  find("#error-summary a", match: :first).click
  assert_equal "user_password", evaluate_script("document.activeElement.id")
end
```

Copy both files and run `bin/rails test:system`.

If axe reports a contrast failure on one of these pages, the cause is a color token of the theme, not the page: adjust it as in chapter 2.

Optionally, run `bin/ci`. It passes.

Commit: `Add accessibility system tests for sign-in and admin`.

## 10. The Theme page

The components of chapter 2 are visible in Lookbook, in development.

This page shows them inside the real application, in whichever theme the page is in, so a defect in one component shows up in one place. Only administrators can open it. It also shows the color tokens and the type scale.

I personally find it really cool to look at; more than Lookbook, even though Lookbook is certainly more useful.

Start with the tests.

The system test, [`test/system/theme_page_test.rb`](../files/03-users-and-auth/test/system/theme_page_test.rb), renders the page in both themes and checks it at 320 pixels. It does not run axe on the whole page: the page only shows what the component previews show, axe checks each component on its own in `component_previews_test.rb`, and a scan of the page lists every preview at once, which can exceed the driver's script timeout on a slow machine. The theme switch is not in the application yet (chapter 4), so the test puts the page in a theme by setting the attribute that daisyUI reads:

```ruby
# test/system/theme_page_test.rb (one example)
%w[light dark].each do |theme|
  it "renders the Theme page in the #{theme} theme" do
    visit admin_theme_path
    execute_script("document.documentElement.dataset.theme = '#{theme}'")
    assert_selector "[data-tokens]"
    assert_selector "h1"
  end
end
```

The controller test, [`test/controllers/admin/themes_controller_test.rb`](../files/03-users-and-auth/test/controllers/admin/themes_controller_test.rb), says what the page must contain:

```ruby
# test/controllers/admin/themes_controller_test.rb (the start)
require "test_helper"

class Admin::ThemesControllerTest < ActionDispatch::IntegrationTest
  def shown_previews = ViewComponent::Preview.all.reject { |preview| preview.try(:page_level?) }

  it "sends visitors to sign in and keeps members out" do
    get admin_theme_path
    assert_redirected_to new_session_path
    sign_in_as users(:member)
    get admin_theme_path
    assert_redirected_to root_path
  end

  it "renders every example of every preview that can appear more than once" do
    sign_in_as users(:admin)
    get admin_theme_path
    assert_response :success
    assert_operator shown_previews.size, :>=, 8
    shown_previews.each do |preview|
      preview.examples.each do |example|
        assert_select "section[data-preview='#{preview.preview_name}'] [data-example='#{example}']", 1, "#{preview.name}##{example} is missing"
      end
    end
  end
end
```

The page cannot include every preview. A header, a sidebar or a skip link exists once per page, and several of them would break the rules of a page (one `<main>`, one `<h1>`). Those previews say so, with `def self.page_level? = true` (the previews of chapter 2 already carry it), and the page leaves them out. The file has three more examples: the page-level previews are absent, no element id is used twice (a repeated id would make a label point at another example's field), and the color tokens and the type scale are present.

The route and the controller:

```ruby
# config/routes.rb (inside the admin namespace)
resource :theme, only: :show
```

```ruby
# app/controllers/admin/themes_controller.rb
class Admin::ThemesController < Admin::BaseController
  def show
    # Components that exist once per page (header, sidebar...) cannot be repeated inside one
    @previews = ViewComponent::Preview.all.reject { |preview| preview.try(:page_level?) }.sort_by(&:name)
  end
end
```

A preview is a class whose methods call `render(component)`. To show one example inside a page, ViewComponent can tell what a preview method would render, and the helper renders that:

```ruby
# app/helpers/core/theme_helper.rb
module Core::ThemeHelper
  # One preview example, rendered inside the page (a fresh component instance on every call)
  def render_preview_example(preview, example)
    args = preview.render_args(example)
    render(args[:component], args[:args], &args[:block])
  end
end
```

The color tokens are a component of their own, with its own test and preview. Its list is written out in full, because Tailwind only generates the classes it finds in the source:

```ruby
# app/components/core/ui/theme_tokens_component.rb
# Every color pair of the theme, labeled with its token name
class Core::UI::ThemeTokensComponent < ApplicationComponent
  # Written out in full: Tailwind only emits classes it finds in the source
  TOKENS = {
    "base-100" => "bg-base-100 text-base-content",
    "base-200" => "bg-base-200 text-base-content",
    "base-300" => "bg-base-300 text-base-content",
    "primary" => "bg-primary text-primary-content",
    "secondary" => "bg-secondary text-secondary-content",
    "accent" => "bg-accent text-accent-content",
    "neutral" => "bg-neutral text-neutral-content",
    "info" => "bg-info text-info-content",
    "success" => "bg-success text-success-content",
    "warning" => "bg-warning text-warning-content",
    "error" => "bg-error text-error-content"
  }.freeze
end
```

```erb
<%# app/components/core/ui/theme_tokens_component.html.erb %>
<ul class="grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-4">
  <% TOKENS.each do |token, classes| %>
    <li data-token="<%= token %>" class="<%= classes %> rounded-box border border-base-300 p-3 text-sm font-medium"><%= token %></li>
  <% end %>
</ul>
```

Copy its [test](../files/03-users-and-auth/test/components/core/ui/theme_tokens_component_test.rb), which checks that every token appears by name and not by color alone, and its [preview](../files/03-users-and-auth/test/components/previews/core/ui/theme_tokens_component_preview.rb), a single `default` example.

The view: a title, the type scale, then a section per preview with a heading per example.

```erb
<%# app/views/admin/themes/show.html.erb %>
<% content_for :title, t(".title") %>
<%= render Core::UI::PageHeaderComponent.new(title: t(".title")) %>
<p class="mb-6"><%= t(".intro") %></p>

<section data-typography class="mb-10">
  <h2 class="text-xl font-bold mb-2 border-b border-base-300 pb-1"><%= t(".typography") %></h2>
  <p class="text-3xl font-bold"><%= t(".sample_title") %></p>
  <p class="text-2xl font-bold"><%= t(".sample_page") %></p>
  <p class="text-xl font-semibold"><%= t(".sample_section") %></p>
  <p class="my-2"><%= t(".sample_body") %></p>
  <p class="text-base-content/70 my-2"><%= t(".sample_muted") %></p>
  <p class="my-2"><%= t(".sample_numbers") %> <span class="font-mono">1 234,56</span></p>
</section>

<% @previews.each do |preview| %>
  <section data-preview="<%= preview.preview_name %>" class="mb-10">
    <h2 class="text-xl font-bold mb-2 border-b border-base-300 pb-1 break-all"><code><%= preview.name.delete_suffix("Preview") %></code></h2>
    <% preview.examples.each do |example| %>
      <div data-example="<%= example %>" <%= tag.attributes(data: {tokens: (true if preview.name.include?("ThemeTokens"))}) %> class="mb-4">
        <h3 class="text-sm font-semibold text-base-content/70 mb-2"><%= example.humanize %></h3>
        <%= render_preview_example(preview, example) %>
      </div>
    <% end %>
  </section>
<% end %>
```

Add the link on the home page, in the existing administrator block:

```erb
<%# app/views/home/show.html.erb (inside the same admin block, after the users link) %>
<% if Current.user.admin? %>
  <p class="mb-4"><%= render(Core::UI::LinkComponent.new(href: admin_users_path)) { t(".users") } %></p>
  <p class="mb-4"><%= render(Core::UI::LinkComponent.new(href: admin_theme_path)) { t(".theme") } %></p>
<% end %>
```

And the texts. `themes:` goes under `admin:`, after `forbidden`, and `theme: Theme` under `home.show`. Copy the Italian ones from `it.yml`:

```yaml
themes:
  show:
    intro: Every component in the current theme. The switch in the header changes the whole page; nothing here is saved or submitted.
    sample_body: "Body text: the quick brown fox jumps over the lazy dog."
    sample_muted: "Muted text: supporting information."
    sample_numbers: "Tabular numerals:"
    sample_page: "Heading 2xl: page heading"
    sample_section: "Heading xl: section title"
    sample_title: "Heading 3xl: page title"
    title: Theme
    typography: Typography
```

Run `bundle exec i18n-tasks normalize`, `bin/rails test` and `bin/rails test:system`.

Optionally, run `bin/ci`. It passes.

Commit: `Add the Theme page for admins`.

Start the server, sign in as an administrator, open the page and switch your system between light and dark. A component that looks wrong stands out here more than inside a form.

## 11. Final checks

Run `bin/ci`.

The checks below start from the seeded users, and they change users and roles. They give the same results from a development database in its seeded state, so it is a good idea to reset it first. Stop the server first if it is running: the reset replaces the database file, and a running server keeps using the old one. The reset deletes every record, so skip it if you want to keep your data, and expect that some checks need adjusting.

```bash
bin/rails db:reset
```

It drops the database, creates it again and runs the seeds. Start the server again, then do what the tests cannot:

- Sign in as `demo-admin@example.com` and open Users: create a user, edit it, change its role. Try to demote the only administrator; the form says why it cannot.
- Sign out and sign in as `demo-user@example.com`: the home page has no links to the administration, and `/admin/users` sends you back with a message.
- Press Tab through the sign-in page and the user form, in both themes: focus is visible everywhere and the order follows the page.
- Narrow the window to a phone's width and open the list and the forms: nothing scrolls sideways.

Those checks changed users and roles, and the seeds do not restore them. Reset the development database again if you want the next chapter to find `demo-admin@example.com` and `demo-user@example.com` as they were. Stop the server first, and start it again when you need it:

```bash
bin/rails db:reset
```

## Checkpoint

Where you are: [`files/03-users-and-auth/`](../files/03-users-and-auth/) holds the 58 files of this chapter. `bin/ci` passes. Every page requires a signed-in user; administrators manage users and see the Theme page; the first administrator comes from `bin/rails "home_office:setup[you@example.com]"`.

Next: [Chapter 4](04-preferences-and-shell.md) adds per-user preferences and the page shell: header, sidebar and the theme switch that this chapter's Theme page already waits for.
