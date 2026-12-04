# 16 - Preparing for production

The application runs on your computer in development. Before it runs for real, it needs a few things that development never asked for. This chapter adds them: who makes the past events of the series, a daily backup of the database, the settings for running behind a proxy, the pages for when a request fails, and a `.gitignore` that keeps the private files out of git.

Chapter 17 then runs the application in production mode, in a container and on a server.

## What you will have at the end

- `Core::CatchUpMode`, the setting `HOME_OFFICE_CATCH_UP` with three values (`lazy`, `job` and `off`), and `Core::CatchUpJob`, which makes the past events of the series for every user, every hour and when the job queue starts.
- `Core::Backup`, `Core::BackupJob` and the task `home_office:backup`: a copy of the database every day, checked before it counts, and a setting for the time zone of the schedules.
- SSL as an option (`HOME_OFFICE_SSL`), the list of addresses that browsers use (`HOME_OFFICE_ALLOWED_ORIGINS`), the MCP endpoint tested behind a proxy, and a rate limit that counts requests with no valid token by the address of the client.
- Five error pages in the look of the application, for when a request fails, a `robots.txt` that keeps crawlers out, and a web app manifest that names the application and gives its icons and colors.
- A test that proves that a new module gets trash, links, purge and MCP tools without a change to Core or to the Planner.
- A `.gitignore` and a test that keep the private files out of git, and a warning about the one file that cannot be rebuilt.
- Tests for all the code.

## The files for this chapter

Every file this chapter adds or changes is in [`files/16-preparing-for-production/`](../files/16-preparing-for-production/), at the same path it has in the application: 52 files.

The text shows the parts that teach something and links most tests. When in doubt, compare your file with the copy there.

Some files grow over two or more steps: `config/recurring.yml`. The text says what to put in each file at each step, and the copy in `files/` is the state at the end of the chapter. Where a test file in `files/` has examples for a later step, the text says which ones to leave out for now.

This chapter adds no texts for the screens, so there are no Italian twins to copy.

## Decisions of this chapter

- `HOME_OFFICE_CATCH_UP` alone selects what runs the catch-up, which saves as events the occurrences of a series that have moved into the past: `lazy` (the requests of the signed-in users, the default), `job` (a job) or `off` (nothing). In all three, the page of the missed events runs the catch-up itself.
- The job runs every hour, and once when the job queue starts. A computer that was off at the scheduled time does not run what it missed, so the run at the start takes its place.
- A backup is made with SQLite's own `VACUUM INTO`, never by copying the file of a database that is in use. It is checked before it counts, and the older ones are removed only after that. One a day, 14 kept.
- Plain HTTP is the default. SSL is switched on by `HOME_OFFICE_SSL`, for an application behind a proxy that terminates SSL.
- The application is configured by environment variables. The same variables work in production mode, in Compose and in Kamal. The schedules are read in UTC unless `HOME_OFFICE_SCHEDULE_TIME_ZONE` names another time zone.
- The error pages are static files in English, with the colors of the theme, because they have to work when the application does not. `robots.txt` asks every crawler to stay away.
- The manifest names the application and gives its icons and colors, so that a browser that offers to install it shows them. The application has no service worker and does not work offline.
- `config/master.key` is the one file that cannot be rebuilt from the repository. It stays out of git, and you keep a copy outside the project.

---

## 1. Choose who catches up

In chapter 13 the past events of a series were made on the first request of the day, and `HOME_OFFICE_CATCH_UP=off` switched that off.

The setting lives in `Planner::CatchUp`, although it is about when Core calls the hooks of every module, not about the Planner. This step moves it to Core and adds the third mode that a job needs.

The values of `HOME_OFFICE_CATCH_UP`:

| Value            | What runs the catch-up                                                | Needs    |
| ---------------- | --------------------------------------------------------------------- | -------- |
| `lazy` (default) | every request of a signed-in user                                     | nothing  |
| `job`            | `Core::CatchUpJob`, every hour and when the job queue starts (step 2) | a worker |
| `off`            | nothing                                                               | nothing  |

The mode alone selects what runs the catch-up: in `job` mode a request does not run it, and in `lazy` mode no job does. In all three, the page of the missed events runs it itself, so that its list is right whatever the setting.

Requests to the MCP endpoint of chapter 15 follow the mode like the requests of the browser: in `job` and `off` modes an agent sees the events that were saved so far, and it has no page of the missed events to run the catch-up.

The tests first.

Delete `test/models/planner/catch_up_test.rb`: its examples are about the setting, which moves, and they come back in the new test.

Then copy [`test/models/core/catch_up_mode_test.rb`](../files/16-preparing-for-production/test/models/core/catch_up_mode_test.rb).

It checks the default, the three words in any case, the error that names the words it takes (`both` is not one of them), and `lazy?` and `job?` for each mode.

Two existing test files get new examples.

In [`test/controllers/catch_up_test.rb`](../files/16-preparing-for-production/test/controllers/catch_up_test.rb), replace the example "does nothing when it is off" with one that also covers `job`:

```ruby
# test/controllers/catch_up_test.rb
  it "does nothing when it is off or left to the job" do
    mine = gym(member)
    sign_in_as member
    %w[off job].each do |word|
      use_catch_up word
      get root_path
      _(made(mine)).must_be :empty?
    end
  end
```

In [`test/controllers/mcp_controller_test.rb`](../files/16-preparing-for-production/test/controllers/mcp_controller_test.rb), the block `describe "the day starts where the user is"` has an example that expects the catch-up to run. The tests run with the catch-up off, and the hook is no longer called when it is, so the example turns it on. Add this line to it, before the line with `update!`:

```ruby
# test/controllers/mcp_controller_test.rb (in the first example of the block)
      use_catch_up "lazy"
```

Then add a second example to the block, after the one that is there:

```ruby
# test/controllers/mcp_controller_test.rb (in describe "the day starts where the user is")
    it "leaves the catch-up to the job in job mode" do
      seen = []
      Core::Modules.register(Core::ModuleManifest.new(name: "mcp_catch_up", catch_up: ->(user, today) { seen << user.id }))
      use_catch_up "job"
      mcp_post("member_write", rpc("tools/list"))
      assert_empty seen
    end
```

Run them:

```bash
bin/rails test test/models/core/catch_up_mode_test.rb test/controllers/catch_up_test.rb test/controllers/mcp_controller_test.rb
```

They fail: there is no `Core::CatchUpMode`.

The setting, now in Core:

```ruby
# app/models/core/catch_up_mode.rb
# Selects what runs the `catch_up` hook of the modules, and when.
#
# The hook (see Core::ModuleManifest) lets a module bring up to date what
# depends on the date. `HOME_OFFICE_CATCH_UP` has three values:
#
# - `lazy` (default): every request of a signed-in user runs it. It works on
#   any machine.
# - `job`: Core::CatchUpJob runs it for every active user, every hour and once
#   when the scheduler of the job queue starts. No request runs it. It needs a
#   worker.
# - `off`: nothing runs it.
#
# A page of a module can run its own catch-up, whatever the value is.
module Core::CatchUpMode
  MODES = %w[lazy job off].freeze

  # Returns the mode as a symbol: the value given (by default
  # `ENV["HOME_OFFICE_CATCH_UP"]`), or `lazy` if it is blank. Raises
  # ArgumentError for any other word, so a typo stops the app at boot.
  #
  # The environment variable is read on every call, so a test can change the
  # setting.
  def self.mode(value = ENV["HOME_OFFICE_CATCH_UP"])
    word = value.to_s.strip.downcase.presence || "lazy"
    unless MODES.include?(word)
      raise ArgumentError, "HOME_OFFICE_CATCH_UP must be one of #{MODES.join(", ")} (got #{value.inspect})"
    end

    word.to_sym
  end

  # Whether the requests of signed-in users run the catch-up.
  def self.lazy? = mode == :lazy

  # Whether Core::CatchUpJob runs the catch-up.
  def self.job? = mode == :job
end
```

The Planner keeps only what it runs:

```ruby
# app/models/planner/catch_up.rb
# The catch-up of the Planner: saves as events the occurrences of series that
# have moved into the past.
#
# Core::CatchUpMode selects what calls `run` automatically: the requests of the
# users, a job, or nothing. The Missed events page calls `run` in every mode.
module Planner::CatchUp
  def self.run(user, today:) = Planner::Series.catch_up(user, today:)
end
```

Until now the hook of the Planner checked the mode itself. From now on the hook runs whenever it is called, and the callers decide. In `app/models/planner/manifest.rb`, replace the `catch_up` entry with:

```ruby
# app/models/planner/manifest.rb (the catch_up entry)
  catch_up: ->(user, today) { Planner::CatchUp.run(user, today:) },
```

The two callers that serve requests check the mode. In `app/controllers/concerns/core/catch_up.rb`, change the comment and the condition:

```ruby
# app/controllers/concerns/core/catch_up.rb (the end of the header comment and the method)
# It does nothing for visitors who are not signed in, and nothing unless
# Core::CatchUpMode is `lazy`.
```

```ruby
# app/controllers/concerns/core/catch_up.rb
  def catch_up_modules
    Core::Modules.catch_up(Current.user, today: Date.current) if Current.user && Core::CatchUpMode.lazy?
  end
```

And in `app/models/core/mcp/request_context.rb`:

```ruby
# app/models/core/mcp/request_context.rb (the line inside Time.use_zone)
        Core::Modules.catch_up(user, today: Date.current) if Core::CatchUpMode.lazy?
```

The last lines of its header comment become:

```ruby
# app/models/core/mcp/request_context.rb (the end of the header comment)
# time zone of the user, unless Core::CatchUpMode is not `lazy`.
```

The comment of the `catch_up` hook in `Core::ModuleManifest` described the requests only. Replace it with:

```ruby
# app/models/core/module_manifest.rb (the comment of catch_up)
  # catch_up: a callable that takes a user and today's date in the time zone
  # of that user, so that a module can update what depends on the date. Core
  # calls it on the requests of a signed-in user when Core::CatchUpMode is
  # `lazy`, and Core::CatchUpJob calls it for every active user when the mode is
  # `job`. The job has no request and does not set `Current`.
```

Last, the initializer that stops the application at boot on a mistyped word reads the new module:

```ruby
# config/initializers/catch_up.rb (the last line)
Rails.application.config.after_initialize { Core::CatchUpMode.mode }
```

Run the tests of this step again. They pass. Optionally, run `bin/ci`.

Commit: `Move the catch-up setting to Core and add the job mode`.

## 2. The catch-up job

In `job` mode, a job does what the first request of the day did, for every user, whether they are signed in or not. The job needs a worker, and the application already has one: `SOLID_QUEUE_IN_PUMA` runs Solid Queue inside the web server (the purge job of chapter 9 uses it).

The job calls the same hook as the requests, once for each active user, with "today" in the time zone of that user. A user whose catch-up fails is reported and does not stop the others. It is safe to run it as often as you like: a series that is up to date has nothing to save.

It runs in two ways, both only in `job` mode: every hour, from `config/recurring.yml`, and once when the scheduler of the job queue starts. The second exists because Solid Queue does not run a schedule that was due while the application was stopped. A computer that was off for a week catches up the whole week on its first start, in one run.

> **Nerd corner: why every hour and not once a day**
>
> "Today" is not the same date for every user: at 18:40 UTC it is already the next day in Auckland and still the same day in Chicago. A job that runs once a day catches up each user at one moment of the day, which is the wrong one for some of them. An hourly job is correct for every time zone within an hour, and costs one query per user when there is nothing to do.

The tests first. Copy these files:

- [`test/test_helpers/asserts_recurring_entry.rb`](../files/16-preparing-for-production/test/test_helpers/asserts_recurring_entry.rb): reads an entry of `config/recurring.yml` with an environment variable set for the moment. The test of the purge schedule had its own copy of this code; the new tests share it.
- [`test/jobs/core/catch_up_job_test.rb`](../files/16-preparing-for-production/test/jobs/core/catch_up_job_test.rb): every active user is caught up and a deactivated one is not; "today" comes from the zone of each user (the same instant is the 11th in Auckland and the 10th in Chicago); a second run makes nothing; one failing user is reported and the others are done; a stored zone that is not valid does not stop the job.
- [`test/integration/catch_up_job_mode_test.rb`](../files/16-preparing-for-production/test/integration/catch_up_job_mode_test.rb): in `job` mode a request does not make the events and the job does.
- [`test/jobs/core/catch_up_on_start_test.rb`](../files/16-preparing-for-production/test/jobs/core/catch_up_on_start_test.rb): when the scheduler starts, the job is enqueued in `job` mode and nothing is enqueued in the other two.

Require the helper in the test helper:

```ruby
# test/test_helper.rb (after the other require_relative lines)
require_relative "test_helpers/asserts_recurring_entry"
```

Replace `test/config/recurring_schedule_test.rb` with [the copy](../files/16-preparing-for-production/test/config/recurring_schedule_test.rb), but leave out for now the block `describe "backup"` at the end.

The file keeps the examples of the purge schedule, using the shared helper, and adds a block for the catch-up: no entry in `lazy` and `off`, an hourly entry at minute 5 in `job` mode, and the schedule from `HOME_OFFICE_CATCH_UP_SCHEDULE`.

Run them:

```bash
bin/rails test test/jobs test/integration/catch_up_job_mode_test.rb test/config/recurring_schedule_test.rb
```

They fail: there is no `Core::CatchUpJob`.

The job:

```ruby
# app/jobs/core/catch_up_job.rb
# Runs the catch-up of the modules for every active user.
#
# Each user gets "today" in their own time zone. A failure for one user is
# reported and does not stop the others. The recurring schedule and the start
# of the job queue enqueue it when Core::CatchUpMode is `job`.
class Core::CatchUpJob < ApplicationJob
  queue_as :background

  def perform
    User.active.find_each do |user|
      zone = Core::EffectivePreferences.new(user:).time_zone
      Core::Modules.catch_up(user, today: Time.use_zone(zone) { Date.current })
    rescue => error
      Rails.error.report(error, handled: true)
    end
  end
end
```

The hourly entry. Add it at the end of the `production` section of `config/recurring.yml`:

```yaml
# config/recurring.yml
production:
  # ... the entries that are there

  # Makes the past occurrences of series into events, only when
  # HOME_OFFICE_CATCH_UP is `job`. Minute 5, so it does not start together with
  # the purge.
  #
  # HOME_OFFICE_CATCH_UP_SCHEDULE takes any Solid Queue schedule.
<% if Core::CatchUpMode.job? %>
  catch_up:
    class: Core::CatchUpJob
    schedule: <%= (ENV["HOME_OFFICE_CATCH_UP_SCHEDULE"].presence || "every hour at minute 5").to_json %>
<% end %>
```

The file is read as ERB, so the entry exists only in `job` mode. Like the purge schedule, the value is written with `to_json` so that YAML reads it as one string whatever it holds.

The run at the start:

```ruby
# config/initializers/solid_queue.rb
# Enqueues the catch-up once when the scheduler of the job queue starts, in
# `job` mode.
#
# Solid Queue does not run a scheduled job that was due while the application
# was stopped, so a computer that was off at the scheduled time catches up here
# instead, when it starts again.
SolidQueue.on_scheduler_start do
  Core::CatchUpJob.perform_later if Core::CatchUpMode.job?
end
```

Run the tests of this step again. They pass. Optionally, run `bin/ci`.

Commit: `Catch up with a job`.

## 3. Back up the database

The data of the application is in SQLite files in `storage/`. Only the primary one, `production.sqlite3`, holds the users and their plans; the others hold the cache, the jobs and the live messages. This step adds a copy of the primary one once a day.

A copy has to be consistent, and it has to be good. The design:

- The copy is made by SQLite itself, with `VACUUM INTO`, while the application runs.
- It is written under a temporary name, opened and checked with `PRAGMA integrity_check`, and only then renamed. A copy that was not finished is never mistaken for a backup, and it is removed the next time.
- The older copies are removed after the new one is good, and only the last 14 stay (`HOME_OFFICE_BACKUP_KEEP`).
- The name of a copy has the environment and the UTC date and time: `production-20261105-030000.sqlite3`.
- The job makes at most one copy a day. A copy made by hand counts.
- The copies go to `storage/backups` unless `HOME_OFFICE_BACKUP_DIR` names another directory.

A copy is about the size of the database, which is a few hundred kilobytes for the demo data, so the 14 copies take a few megabytes.

They add up over time on a machine that you forget about after trying the application. Set `HOME_OFFICE_BACKUP_KEEP` to a smaller number to keep fewer, and if you do not need backups at all, comment out the `backup` entry in `config/recurring.yml`.

> **Nerd corner: why not copy the file**
>
> Rails runs SQLite in WAL mode: recent writes are in a second file, `production.sqlite3-wal`, until SQLite moves them into the main one. A plain copy of `production.sqlite3` while the application writes can miss them, or catch the file in the middle of a write, and nothing shows it until you restore it. `VACUUM INTO` reads the database through SQLite and writes a complete, consistent file.

The tests first. Copy these files:

- [`test/models/core/backup_test.rb`](../files/16-preparing-for-production/test/models/core/backup_test.rb): the copy holds the rows and passes the check; it does not hold what is written afterwards; only the newest copies stay and nothing else in the directory is touched; a directory that cannot be written raises and leaves the older copies; a half copy from a crash is removed; two copies of the same second do not overwrite each other; fewer than one copy to keep is refused; and the examples of "one a day".
- [`test/jobs/core/backup_job_test.rb`](../files/16-preparing-for-production/test/jobs/core/backup_job_test.rb) and [`test/tasks/home_office_backup_test.rb`](../files/16-preparing-for-production/test/tasks/home_office_backup_test.rb).
- [`test/config/schedule_time_zone_test.rb`](../files/16-preparing-for-production/test/config/schedule_time_zone_test.rb): starts the application in production mode, with and without `HOME_OFFICE_SCHEDULE_TIME_ZONE`, and prints the time zone that Solid Queue uses for its schedules. Without the variable it is UTC (Solid Queue names it `Etc/UTC`), with `Europe/Rome` it is `Europe/Rome`, and a name that is not a time zone stops the application at boot. It starts the application three times, so it takes a few seconds.

In [`test/config/recurring_schedule_test.rb`](../files/16-preparing-for-production/test/config/recurring_schedule_test.rb), add the block `describe "backup"` that you left out: every day at 3am by default, and the schedule from `HOME_OFFICE_BACKUP_SCHEDULE`.

Run them:

```bash
bin/rails test test/models/core/backup_test.rb test/jobs/core/backup_job_test.rb test/tasks/home_office_backup_test.rb test/config/recurring_schedule_test.rb test/config/schedule_time_zone_test.rb
```

They fail: there is no `Core::Backup`.

The backup:

```ruby
# app/models/core/backup.rb
# A copy of the primary database that is consistent while the application runs.
#
# `VACUUM INTO` writes the copy, so it never holds half of a write. The copy is
# written under a temporary name, checked with `PRAGMA integrity_check` and
# then renamed, so a copy that was not finished never counts as a backup. Older
# copies are removed only after the new one is good.
class Core::Backup
  def self.call(**) = new(**).call

  # What the scheduled job runs: a day that has a backup (a manual one counts)
  # gets no second one. Returns nil in that case.
  def self.once_a_day(**)
    backup = new(**)
    backup.call unless backup.taken_today?
  end

  # `directory` is where the copies go, `keep` is the number of copies that
  # stay, `now` names the copy, and `database` is the file to copy. Their
  # defaults come from `HOME_OFFICE_BACKUP_DIR` (`storage/backups`),
  # `HOME_OFFICE_BACKUP_KEEP` (14) and the database configuration.
  def initialize(directory: ENV["HOME_OFFICE_BACKUP_DIR"].presence || "storage/backups",
    keep: Integer(ENV["HOME_OFFICE_BACKUP_KEEP"].presence || 14), now: Time.current,
    database: ActiveRecord::Base.connection_db_config.database)
    raise ArgumentError, "keep must be at least 1" if keep < 1

    @directory, @keep, @now = Rails.root.join(directory), keep, now
    @database = Rails.root.join(database)
  end

  # Writes the copy and returns its path. Raises if the copy cannot be written
  # or fails the check; the older copies stay then.
  def call
    @directory.mkpath
    @directory.glob("*.partial").each(&:delete)
    target = @directory.join("#{Rails.env}-#{@now.utc.strftime("%Y%m%d-%H%M%S")}.sqlite3")
    raise "#{target} already exists" if target.exist?

    partial = Pathname("#{target}.partial")
    copy(partial)
    partial.rename(target)
    prune
    target
  rescue
    partial.delete if partial&.exist?
    raise
  end

  # Whether a copy of the current environment exists for the day of `now`, in
  # UTC.
  def taken_today? = @directory.glob("#{Rails.env}-#{@now.utc.strftime("%Y%m%d")}-*.sqlite3").any?

  private

  def copy(partial)
    SQLite3::Database.new(@database.to_s) do |db|
      db.busy_timeout = 5000
      db.execute("VACUUM INTO ?", [partial.to_s])
    end
    SQLite3::Database.new(partial.to_s) do |db|
      result = db.get_first_value("PRAGMA integrity_check")
      raise "Backup failed its integrity check: #{result}" unless result == "ok"
    end
  end

  def prune
    @directory.glob("#{Rails.env}-*.sqlite3").sort.reverse.drop(@keep).each(&:delete)
  end
end
```

The job and the task:

```ruby
# app/jobs/core/backup_job.rb
# Copies the primary database, at most once a day.
#
# The directory and the number of copies that stay come from the environment
# (see Core::Backup).
class Core::BackupJob < ApplicationJob
  queue_as :background

  def perform = Core::Backup.once_a_day
end
```

```ruby
# lib/tasks/home_office.rake (inside the namespace, after the setup task)

  desc "Copy the primary database to HOME_OFFICE_BACKUP_DIR (storage/backups) and print the path"
  task backup: :environment do
    puts Core::Backup.call
  end
```

The entry in `config/recurring.yml`, after the purge:

```yaml
# config/recurring.yml
production:
  # ... the entries that are there, purge_trash among them

  # Copies the database. Daily by default, and not when a copy of the day
  # exists.
  #
  # HOME_OFFICE_BACKUP_SCHEDULE takes any Solid Queue schedule; an empty value
  # means the default. HOME_OFFICE_BACKUP_KEEP is the number of copies that
  # stay (14).
  backup:
    class: Core::BackupJob
    schedule: <%= (ENV["HOME_OFFICE_BACKUP_SCHEDULE"].presence || "every day at 3am").to_json %>
```

The schedules need one more setting. Solid Queue reads them in the time zone of the application, and the application has none set, so it is UTC: "3am" means 3am UTC, which is not 3am where you live. In `config/environments/production.rb`, after the line that sets `config.solid_queue.connects_to`, let `HOME_OFFICE_SCHEDULE_TIME_ZONE` choose the zone of the schedules:

```ruby
# config/environments/production.rb (after config.solid_queue.connects_to)
  # The time zone in which the schedules of config/recurring.yml are read
  # ("every day at 3am"). It is the zone in HOME_OFFICE_SCHEDULE_TIME_ZONE, for
  # example Europe/Rome, and UTC if the variable is empty. A name that is not a
  # time zone stops the application at boot.
  if (zone = ENV["HOME_OFFICE_SCHEDULE_TIME_ZONE"].presence)
    config.solid_queue.time_zone = Time.find_zone!(zone)
  end
```

It is only for the schedules. The time zone of each user stays their own, and so does everything that the application shows.

Run the tests of this step again. They pass. Optionally, run `bin/ci`.

Try the task in development:

```bash
bin/rails home_office:backup
```

It prints the path of a file in `storage/backups`, named `development-` and the date. Open it with `sqlite3 <path> 'select count(*) from users'` if you have the `sqlite3` command: it answers with the number of users. Delete the file; this one is not needed.

A computer that is off at 3am never runs the job, and Solid Queue does not run it later. If the machine that runs the application sleeps at night, set `HOME_OFFICE_BACKUP_SCHEDULE` to a time at which it is on, or to `every hour`: the job makes one copy a day anyway, so an hourly schedule only makes the first run of the day count. The purge job of chapter 9 is hourly by default for the same reason.

Commit: `Back up the database every day`.

## 4. Behind a proxy

A server rarely shows the application to the world directly. A proxy sits in front of the application and _terminates SSL_: it keeps the HTTPS connection with the browser, and passes plain HTTP to the application. It forwards the requests with headers that name the original address and protocol (`X-Forwarded-Host` and `X-Forwarded-Proto`). Four things in the application depend on that.

**SSL.** In production, Rails can assume that every request came through SSL (`assume_ssl`), and then mark the cookies as secure and tell the browser to use only HTTPS (`force_ssl`). The redirect from plain HTTP to HTTPS is left to the proxy. The application keeps both off unless `HOME_OFFICE_SSL` is `true` or `1`, so that it works over plain HTTP by default, on a home network or on your computer. Turn it on when a proxy in front of the application terminates SSL. The health check (`/up`) stays out of the redirect, as Rails generates it: that matters only when `assume_ssl` is off, and then the checks of a proxy, which use plain HTTP, still work.

**The MCP endpoint.** The endpoint of chapter 15 turns away a request with an `Origin` header that is not its own address. Behind a proxy the address is the one in the forwarded headers, and Rails builds `request.base_url` from them. The test of this step proves that the endpoint accepts the public address and turns away the name used inside, with no code to change.

**The rate limit.** The endpoint counts the requests of a token, 120 a minute, and the sign-in form counts the failed attempts, 10 in three minutes. The endpoint counted the requests of an unknown token by the text that was sent, so a client that sent a different wrong text each time never reached the limit. From now on a request is counted against its token if the token is valid, and against its address if it is not.

The address needs care. Rails takes the client address from the `X-Forwarded-For` header whoever sends it, so a caller that reaches the application directly could send a different address with each request and never be counted. The application reads the header only when the connection comes from a proxy with a private or loopback address, which is where a proxy in front of the application normally is. Otherwise it counts the address of the connection. A proxy with a public address is not trusted, so all the requests through it are counted together, against the address of the proxy.

**Live updates.** The home page of chapter 14 refreshes itself through Action Cable. Action Cable accepts a connection when the `Origin` of the browser has the scheme and the host of the request. A proxy that sends the application a different name from the one the browser used makes them differ, and the connection is refused. This happens when one proxy serves several applications and routes each by a name of its own, which it sends as `Host`. The setting `HOME_OFFICE_ALLOWED_ORIGINS` lists the addresses that the browser uses, separated by commas. When it is not set, the default check stays.

The tests first. Copy these files:

- [`test/config/production_ssl_test.rb`](../files/16-preparing-for-production/test/config/production_ssl_test.rb): starts the application in production mode, once for each possible value of HOME_OFFICE_SSL, and prints the two settings. SSL is off unless the value is `true` or `1`, in any case. This test starts the application five times, so it takes a few seconds.
- [`test/config/allowed_origins_test.rb`](../files/16-preparing-for-production/test/config/allowed_origins_test.rb): starts the application in production mode, once for each value of `HOME_OFFICE_ALLOWED_ORIGINS`, and prints the setting of Action Cable. Not set or blank leaves the default check (`nil`). One origin, and two separated by a comma with spaces around them, give the list.
- [`test/integration/mcp_behind_proxy_test.rb`](../files/16-preparing-for-production/test/integration/mcp_behind_proxy_test.rb): a request with the headers that a proxy sets. The public address as `Origin` passes, another site and the inside name get a 403, and no `Origin` passes.

In [`test/controllers/mcp_controller_test.rb`](../files/16-preparing-for-production/test/controllers/mcp_controller_test.rb), replace the example "counts requests with a wrong token against the text that was sent, not against everyone" with these, in the same block:

```ruby
# test/controllers/mcp_controller_test.rb (in describe "limits")
    def unknown_token(number) = {"Authorization" => "Bearer ho_#{number.to_s.rjust(64, "0")}"}

    it "counts requests with an unknown token against the address, whatever text each one sends" do
      121.times { |number| mcp_post(nil, rpc("ping"), headers: unknown_token(number)) }
      assert_response :too_many_requests
      mcp_post("member_write", rpc("ping"))
      assert_response :success
    end

    it "does not count the requests of one address against another" do
      121.times { |number| mcp_post(nil, rpc("ping"), headers: unknown_token(number)) }
      assert_response :too_many_requests
      mcp_post(nil, rpc("ping"), headers: unknown_token(1).merge("X-Forwarded-For" => "198.51.100.7"), env: {"REMOTE_ADDR" => "172.21.0.3"})
      assert_response :unauthorized
    end

    it "counts a request through a proxy against the client in X-Forwarded-For" do
      proxy = {"REMOTE_ADDR" => "172.21.0.3"}
      121.times { |number| mcp_post(nil, rpc("ping"), headers: unknown_token(number).merge("X-Forwarded-For" => "198.51.100.7, 172.21.0.5"), env: proxy) }
      assert_response :too_many_requests
      mcp_post(nil, rpc("ping"), headers: unknown_token(1).merge("X-Forwarded-For" => "198.51.100.8, 172.21.0.5"), env: proxy)
      assert_response :unauthorized
    end

    it "does not believe X-Forwarded-For from an address that is not a proxy" do
      public_address = {"REMOTE_ADDR" => "203.0.113.9"}
      121.times { |number| mcp_post(nil, rpc("ping"), headers: unknown_token(number).merge("X-Forwarded-For" => "198.51.100.#{number % 250}"), env: public_address) }
      assert_response :too_many_requests
    end
```

The first one makes a request with a valid token at the end, and it still passes: a valid token has its own count. The others send the same requests through the addresses of a proxy and of a caller that is not one. They need `mcp_post` to pass the environment of the request (`REMOTE_ADDR` is part of it). In `test/support/mcp_helpers.rb`, change the method:

```ruby
# test/support/mcp_helpers.rb
  def mcp_post(token, message, headers: {}, env: {})
    body = message.is_a?(String) ? message : message.to_json
    auth = token ? bearer(token) : {}
    post mcp_path, params: body, headers: JSON_HEADERS.merge(auth).merge(headers), env:
  end
```

In [`test/controllers/sessions_controller_test.rb`](../files/16-preparing-for-production/test/controllers/sessions_controller_test.rb), add this example, before the one that refuses the correct password after 10 failures:

```ruby
# test/controllers/sessions_controller_test.rb
  it "counts the failures by the address of the connection, not by a forwarded one that it cannot trust" do
    11.times do |number|
      post session_path, params: {email_address: users(:admin).email_address, password: "wrong password here"},
        headers: {"X-Forwarded-For" => "198.51.100.#{number}"}, env: {"REMOTE_ADDR" => "203.0.113.9"}
    end
    assert_equal I18n.t("sessions.rate_limited"), flash[:alert]
  end
```

Run them:

```bash
bin/rails test test/config/production_ssl_test.rb test/config/allowed_origins_test.rb test/integration/mcp_behind_proxy_test.rb test/controllers/mcp_controller_test.rb test/controllers/sessions_controller_test.rb
```

Some fail: SSL has no switch, the origins have no setting, the unknown tokens are counted by the text they send, and the sign-in form counts the forwarded address. The proxy test passes already.

Replace the three commented lines about SSL in `config/environments/production.rb` with:

```ruby
# config/environments/production.rb (in place of the three commented SSL lines, and the origins after them)
  # SSL is off unless HOME_OFFICE_SSL is `true` or `1`, in any case. When it is
  # on, the application assumes that a proxy in front of it terminates SSL and
  # redirects plain HTTP to HTTPS: every request counts as HTTPS, every answer
  # sends Strict-Transport-Security and the cookies are marked as secure. The
  # exclusion of the health check (`/up`) is the default of Rails: it matters
  # only when `assume_ssl` is off, and then a check by plain HTTP still works.
  ssl = ENV["HOME_OFFICE_SSL"].to_s.downcase.in?(%w[1 true])
  config.assume_ssl = ssl
  config.force_ssl = ssl
  config.ssl_options = {redirect: {exclude: ->(request) { request.path == "/up" }}}

  # Action Cable accepts a connection when the Origin of the browser has the
  # scheme and the host of the request. A proxy that sends the application
  # a different host from the one the browser used, to route to one of several
  # applications for example, makes them differ, and the connection is refused.
  # HOME_OFFICE_ALLOWED_ORIGINS lists the addresses the browser uses, separated
  # by commas, such as "https://home-office.example.com:8081". When it is not
  # set, the default check stays.
  origins = ENV["HOME_OFFICE_ALLOWED_ORIGINS"].to_s.split(",").map(&:strip).compact_blank
  config.action_cable.allowed_request_origins = origins if origins.any?
```

The concern that gives the address:

```ruby
# app/controllers/concerns/core/client_address.rb
# The address a request came from, for counting requests.
#
# Rails reads the client address from X-Forwarded-For whoever sends it. A
# caller that reaches the application directly could send a different address
# in each request and never reach a limit. This concern uses the header only
# when the connection comes from a proxy that Rails trusts by default (a
# private or loopback address). Otherwise it uses the address of the
# connection.
module Core::ClientAddress
  extend ActiveSupport::Concern

  private

  def client_address
    from_proxy = ActionDispatch::RemoteIp::TRUSTED_PROXIES.any? { |proxy| proxy === request.remote_addr }
    from_proxy ? request.remote_ip : request.remote_addr
  end
end
```

In `app/controllers/mcp_controller.rb`, include it at the top of the class, and let the rate limit and the authentication share one lookup of the token:

```ruby
# app/controllers/mcp_controller.rb (at the top of the class)
  include Core::ClientAddress
```

```ruby
# app/controllers/mcp_controller.rb (the rate limit)
  rate_limit to: 120, within: 1.minute, by: -> { authenticated_token&.token_digest || client_address },
    with: -> { rpc_error(429, -32000, "Too many requests. Wait a minute and try again.") }
```

```ruby
# app/controllers/mcp_controller.rb (replaces authenticate_token and presented_digest)
  def authenticate_token
    @token = authenticated_token
    return unauthorized unless @token

    @token.touch_last_used
  end

  # Returns the token that the request presents, or nil for no token, an unknown
  # one or one of a deactivated user. It is looked up once for each request,
  # because the rate limit and the authentication both use it.
  def authenticated_token
    return @authenticated_token if defined?(@authenticated_token)

    @authenticated_token = Core::McpToken.authenticate(presented_token)
  end
```

`presented_digest` is no longer used, so delete it.

The sign-in form counts by the same address. In `app/controllers/sessions_controller.rb`:

```ruby
# app/controllers/sessions_controller.rb (the top of the class)
  include Core::ClientAddress

  allow_unauthenticated_access only: %i[new create]
  rate_limit to: 10, within: 3.minutes, by: :client_address, only: :create, with: -> { redirect_to new_session_path, alert: t("sessions.rate_limited") }
```

Run the tests of this step again. They pass. Optionally, run `bin/ci`.

If the home page of chapter 14 stops updating by itself once the application runs behind a proxy, the connection to `/cable` was refused: the log says "Request origin not allowed" and names the origin. Set `HOME_OFFICE_ALLOWED_ORIGINS` to that origin, in the environment of the application. A proxy that keeps the original `Host` needs nothing.

Commit: `Prepare for a proxy and count requests by the address of the client`.

## 5. Final touches

Four small things that the application needs before anyone else uses it: the pages for when a request fails, a file for crawlers, the description of the application for a browser that installs it, and a test that guards the way new modules plug in. They are independent of each other, and the step ends with one commit.

### Error pages

When a request fails in production, the browser shows an error page. Rails generated five of them in `public/`: 400, 404, 406 (unsupported browser), 422 and 500. They are plain HTML files in the default style of Rails, with its own words. This step replaces them with pages that look like the application.

The pages are static files for a reason: they have to work when the application is broken. They cannot use the layout, the asset pipeline, the translations or the database, because the failure may be in any of them. Each file carries everything it needs.

The design:

- Five files with the same inline style block. No script, no font and no image from another place, and no request to another server.
- English only, with `lang="en"`. A static file cannot choose the language of the user.
- Light and dark, with `prefers-color-scheme` and the colors of the theme of the application. Text and links have a contrast of at least 4.5 to 1 with the page in both.
- One heading, one sentence, and a link back to the application ("Back to Home Office").
- `noindex`, so that search engines do not keep an error page.

The tests first. Copy these files:

- [`test/integration/error_pages_test.rb`](../files/16-preparing-for-production/test/integration/error_pages_test.rb): reads the five files. Each is in English, has a title, a viewport, one heading and the link back, no script and no address of another server, and the style block of all five is the same. A second check computes the contrast of the text and the link against the page, in both color schemes.
- [`test/system/error_pages_test.rb`](../files/16-preparing-for-production/test/system/error_pages_test.rb): opens the five files in a browser, once for each color scheme and at the width of a phone, runs the accessibility check, and checks that the link goes back to the application and that the page is usable at 200% zoom.

Run them:

```bash
bin/rails test test/integration/error_pages_test.rb
bin/rails test test/system/error_pages_test.rb
```

They fail: the pages that Rails generated have another structure and another style.

Replace the five files in `public/`. They have the same style block and differ in the title, the heading and the sentence. This is the page for a missing address; copy the other four from [`files/16-preparing-for-production/public/`](../files/16-preparing-for-production/public/):

```html
<!-- public/404.html -->
<!doctype html>
<html lang="en">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="robots" content="noindex, nofollow">
    <title>Page not found | Home Office</title>
    <style>
      :root {
        color-scheme: light dark;
        --page: #ffffff;
        --text: #1b1f27;
        --link: #3a65b8;
        --line: #e4e6ea;
      }

      @media (prefers-color-scheme: dark) {
        :root {
          --page: #1a1d22;
          --text: #e2e5e9;
          --link: #719def;
          --line: #2d3137;
        }
      }

      * {
        box-sizing: border-box;
      }

      body {
        margin: 0;
        min-height: 100vh;
        display: grid;
        place-items: center;
        padding: 1rem;
        background: var(--page);
        color: var(--text);
        font-family: ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
        font-size: 1rem;
        line-height: 1.5;
        -webkit-text-size-adjust: 100%;
      }

      main {
        width: 100%;
        max-width: 32rem;
        padding: 1.5rem;
        border: 1px solid var(--line);
        border-radius: 0.5rem;
      }

      .brand {
        margin: 0 0 1rem;
        font-size: 0.875rem;
        font-weight: 600;
      }

      h1 {
        margin: 0 0 0.75rem;
        font-size: 1.5rem;
        line-height: 1.25;
        overflow-wrap: anywhere;
      }

      p {
        margin: 0 0 1rem;
      }

      a {
        display: inline-block;
        padding: 0.5rem 0;
        color: var(--link);
        font-weight: 600;
        text-underline-offset: 0.2em;
      }

      a:focus-visible {
        outline: 2px solid var(--link);
        outline-offset: 2px;
      }
    </style>
  </head>
  <body>
    <main>
      <p class="brand">Home Office</p>
      <h1>Page not found</h1>
      <p>The page you were looking for does not exist. It may have moved, or the address may have a typo.</p>
      <a href="/">Back to Home Office</a>
    </main>
  </body>
</html>
```

The words of the other four (the heading, then the sentence):

| File                           | Heading                              | Sentence                                                                                                                                                       |
| ------------------------------ | ------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `400.html`                     | That request could not be understood | Something in the request was not valid. Go back and try again.                                                                                                 |
| `422.html`                     | That change could not be made        | The page may have expired, or the request was refused. Go back, reload the page and try again.                                                                 |
| `500.html`                     | Something went wrong                 | The problem is in the app, not in anything you did. Try again in a moment. If it keeps happening, the person who runs this app can find the cause in its logs. |
| `406-unsupported-browser.html` | Your browser is not supported        | Home Office needs a recent version of Chrome, Edge, Firefox or Safari. Update your browser, or open the app in another one.                                    |

The title of each page is a short form of its heading, followed by `| Home Office`: "Request not understood", "Page not found", "Browser not supported", "Change not made" and "Something went wrong".

Run the tests of this step again. They pass.

### robots.txt

The door to search engines is closed here too. A planner for one person has nothing to show them. `public/robots.txt` is the file that well-behaved crawlers read first, and the generated one has only a comment. Replace its content, keeping the comment, so that it asks every crawler to stay away:

```text
# public/robots.txt
# See https://www.robotstxt.org/robotstxt.html for documentation on how to use the robots.txt file
User-agent: *
Disallow: /
```

It is a request to crawlers, not protection: the sign-in page is what keeps people out. A test reads the file: [`test/integration/robots_txt_test.rb`](../files/16-preparing-for-production/test/integration/robots_txt_test.rb). Copy it and run it with the other tests of this step. It fails until the file is changed.

The development server shows its own error pages for the exceptions it finds, so you will see these in production mode: chapter 17 has a check for it.

### The web app manifest

A browser can install a web application: it adds an icon to the home screen or the desktop, and opens the application in a window of its own.

The _web app manifest_ is the JSON file that tells it how to show the application: the name under the icon, the icons, the page that opens first and the colors of the title bar and of the screen while the page loads.

Browsers offer the installation only from a secure address, HTTPS or `localhost`, so over plain HTTP on a local network the file has no visible effect. It costs one file and two lines, and it is correct for an application behind SSL.

Rails generated the file, `app/views/pwa/manifest.json.erb`, with placeholders: the name `HomeOffice`, the description `HomeOffice.` and the color `red`. It also left out the two things that make a browser read it: the link in the layout is commented out, and no route serves the file.

The test first.

Copy [`test/integration/manifest_test.rb`](../files/16-preparing-for-production/test/integration/manifest_test.rb).

It requests the manifest without signing in, checks the name and the page that opens first, checks that every icon is a file in `public/`, and checks that the pages link to the manifest.

Run it:

```bash
bin/rails test test/integration/manifest_test.rb
```

It fails: no route serves the manifest.

In `config/routes.rb`, add the route next to the one of the health check. If the file still has the three commented lines that Rails generated for the PWA files, the route takes their place:

```ruby
# config/routes.rb (after the route of the health check)
  # The manifest of the web application: app/views/pwa/manifest.json.erb
  get "manifest" => "rails/pwa#manifest", :as => :pwa_manifest
```

Rails serves the file from `Rails::PwaController`, which does not ask for a user, so a browser can read it before anyone signs in. The generated `app/views/pwa/service-worker.js` has no route and stays unused.

In `app/views/layouts/application.html.erb`, replace the two commented lines about the manifest with the link:

```erb
<%# app/views/layouts/application.html.erb %>
    <%= tag.link rel: "manifest", href: pwa_manifest_path(format: :json) %>
```

Then replace the content of `app/views/pwa/manifest.json.erb` with [this file](../files/16-preparing-for-production/app/views/pwa/manifest.json.erb). What changes from the generated one is the name (`Home Office`), the description (`Events, tasks and todos.`) and the two colors (`#ffffff`, the page of the light theme). What stays: the icon `public/icon.png`, offered twice, once as `maskable` so that a system can crop it into a circle or a rounded square; `start_url` and `scope` at `/`; and `display: standalone`, which opens the application without the address bar of the browser.

Run the test again. It passes.

### A test for a new module

The application is built so that a new module (documents, say) plugs in without a change to Core or to the Planner.

A module's record includes `Core::EntityRecord`, and its manifest lists what it offers: the kinds of record that can be linked, the MCP tools, and its part of the MCP overview. In return the module gets trash, links, the purge of old trash and the tools for agents.

That is a claim about the whole application, and a later change can break it without any other test noticing. This test keeps it true: it builds a throwaway module with a table of notes, and checks what the module gets.

Copy [`test/integration/new_module_test.rb`](../files/16-preparing-for-production/test/integration/new_module_test.rb) and run it:

```bash
bin/rails test test/integration/new_module_test.rb
```

It passes at once, because the code it tests exists already. The `before` block builds the module, and the `after` block takes it away, so no other test sees it:

```ruby
# test/integration/new_module_test.rb (the before block, shortened)
  before do
    # Defined here and removed after: including the concern registers the class with the integrity test
    Object.const_set(:TestNote, Class.new(ApplicationRecord) {
      include Core::EntityRecord

      belongs_to :user
    })
    connection.create_table(:test_notes) do |t|
      # ...
    end
    # ...
    Core::Modules.register(Core::ModuleManifest.new(
      name: "test_notes",
      linkable_kinds: [
        Core::LinkableKind.new(key: "test_note", label_key: "test_notes", scope: ->(user) { TestNote.where(user_id: user.id).kept }, new_route: nil)
      ],
      mcp_tools: [notes_tool],
      mcp_overview: ->(user, _today) { {notes: TestNote.where(user_id: user.id).kept.count} }
    ))
  end
```

The examples check that a note:

- has an entity, and links to a record of another module like any other;
- is offered by the picker of the links, under its own kind;
- goes to the trash, is shown there on the other end of the link, and comes back;
- is purged with its links, and the record on the other end is left alone;
- stays out of the picker of another user.

The last two examples are about agents. The tool of the module is an anonymous subclass of `Core::Mcp::Tool`, defined in a `let`. They check that an agent sees the tool in the list, that the tool answers only with the notes of the user of the token, and that the overview reports the module under its own name:

```ruby
# test/integration/new_module_test.rb
  it "offers its tool to an agent, which sees the notes of the user of the token only" do
    note
    TestNote.create!(user: users(:other_admin), title: "Not yours")
    _(tool_names("admin_write")).must_include "list_test_notes"
    call_tool("admin_write", "list_test_notes")
    _(tool_data).must_equal({"titles" => ["Meeting minutes"]})
  end

  it "reports itself in the overview, under its own name" do
    note
    call_tool("admin_write", "overview")
    _(tool_data.dig("test_notes", "notes")).must_equal 1
  end
```

`McpHelpers` is the helper of the MCP tests of chapter 15. It registers a module of its own in a `before` block and restores the modules in an `after` block, and the test does the same around it.

Optionally, run `bin/ci`.

Commit: `Final touches: error pages, robots.txt, manifest, new module test`.

## 6. Keep the private files out of git

Chapter 17 runs the application outside development, and one file decides whether it works: `config/master.key`.

> **Keep `config/master.key` safe.**
>
> The key opens `config/credentials.yml.enc`, the encrypted file that holds the secret that the application signs its sessions with. Rails generated the key with the project, and `.gitignore` keeps it out of git (`/config/*.key`). That means the file in `config/` is the only copy that exists. Production mode, Compose and Kamal (chapter 17) all need it.
>
> Copy it now, to a place outside the project: a password manager or an encrypted drive. Do not copy it to another folder of the project, such as `backup/` or `notes/`: git would take it with the rest, because `.gitignore` only knows about `config/*.key`.
>
> If you lose it, the credentials cannot be read. In this application they hold nothing but that secret, so the loss is repaired by generating new credentials (delete `config/credentials.yml.enc` and `config/master.key`, then run `bin/rails credentials:edit`) and every user signs in again. An application that keeps other secrets there would lose them.

The same step adds two lines to `.gitignore`, for two other files that must not be committed by mistake: a database copied into the project folder (a backup, a download), and the key of a credentials file for one environment.

The test first.

Copy [`test/config/repository_hygiene_test.rb`](../files/16-preparing-for-production/test/config/repository_hygiene_test.rb). It asks git whether it ignores each of these files: the databases, a backup, the keys, `.env*`, the logs and `tmp/`.

Run it:

```bash
bin/rails test test/config/repository_hygiene_test.rb
```

Three examples fail: `backup.sqlite3` and `production.sqlite3` at the root of the project, and `config/credentials/production.key`. Add these lines at the end of `.gitignore`:

```gitignore
# .gitignore
# A database copied into the project (a backup, a download) must not be
# committed.
/*.sqlite3

# The key of a credentials file for one environment.
/config/credentials/*.key
```

Run the test again. It passes. Optionally, run `bin/ci`.

Commit: `Keep private files out of git`.

## Checks

Run `bin/ci`.

Start the development server and open [localhost:3000/manifest.json](http://localhost:3000/manifest.json): the manifest appears as JSON, with the name `Home Office`. In Chrome or Edge, the developer tools show it in a readable form: the panel _Application_, then _Manifest_, lists the name, the colors and the icons. Under _Errors and warnings_ it lists what stops the installation: on `localhost` there is nothing there but two notes about screenshots, which only make the install dialog richer. Open [localhost:3000/robots.txt](http://localhost:3000/robots.txt) too.

The error pages, the backup, the job and the proxy settings need the application in production mode. Chapter 17 runs it there and checks all of them.

## Checkpoint

Where you are: [`files/16-preparing-for-production/`](../files/16-preparing-for-production/) holds the files of this chapter.

`bin/ci` passes.

The application chooses who makes the past events of the series (the requests, a job, or nobody), backs up its database every day with a copy that is checked, runs behind a proxy with or without SSL, counts the requests with no valid token by the address of the client, has its own error pages, a `robots.txt` and a manifest, keeps its private files out of git, and has a test that proves that a new module plugs in.

Next: [Chapter 17](17-deployment.md) runs the application in production mode, in a container and on a server.
