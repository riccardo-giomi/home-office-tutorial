# 17 - Deployment

The application is ready for production. This chapter runs it: in production mode on your computer, in a Docker container, or on a server through [Kamal](https://kamal-deploy.org).

The first step needs nothing but Ruby, and everyone follows it. The others are options. They are independent, and you follow the ones you will use.

The tutorial does not teach Docker, Compose, Kamal or container registries, and it does not show how to set up a server. Each option lists what it needs and then covers only what the application needs: the files and the settings. If you do not have what an option needs, skip it. The documentation of each tool is the place to learn it.

## What you will have at the end

- The application running in production mode on your computer.
- Optional: a `compose.yaml` that runs the application in a container on your computer or on a server, and a `config/deploy.yml` that deploys it to a server with Kamal. The values of your server stay in files that git ignores.
- One list of checks that is the same for every option: the error pages, the catch-up job, a backup and a restore, SSL, and the MCP endpoint.

## The files for this chapter

Every file this chapter adds or changes is in [`files/17-deployment/`](../files/17-deployment/), at the same path it has in the application: five files.

The text shows the parts that teach something. When in doubt, compare your file with the copy there. `config/deploy.yml` is the state at the end of the chapter, and so are `.gitignore` and `test/config/repository_hygiene_test.rb`, which chapter 16 started.

The steps of this chapter add configuration files, and the Kamal step adds the Kamal part of one test. This chapter adds no texts for the screens, so there are no Italian twins to copy.

## Decisions of this chapter

- The application is configured by environment variables. The same variables work in production mode, in Compose and in Kamal.
- The options assume that you know the tool: the chapter shows the configuration and a few commands, not how to install or set up Docker, a registry or a server.
- What identifies your server stays out of the repository: Kamal destinations keep it in files that git ignores, and `config/deploy.yml` holds only placeholders.
- The checks are the same for every option, with one table for the commands that differ.

---

## 1. Run it in production mode

The first way to see the application run for real needs nothing but Ruby: production mode on your computer. It is the quickest way to see the application as it will run anywhere else.

Production mode needs `config/master.key`, the file that chapter 16 asks you to keep safe. It differs from development in what it needs ready: the assets are built once, the databases are created in `storage/` under the names `production`, and the jobs run in the web server's process.

The settings are environment variables. All of them, with the defaults:

| Variable                         | Default                      | What it does                                                                                                                                      |
| -------------------------------- | ---------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| `RAILS_MASTER_KEY`               | the file `config/master.key` | The key that opens the encrypted credentials. A container does not have the file, so it is given as a variable.                                   |
| `SOLID_QUEUE_IN_PUMA`            | not set                      | When set, the job queue runs inside the web server. Without it nothing runs the jobs, and the scheduled ones (purge, backup, catch-up) never run. |
| `HOME_OFFICE_CATCH_UP`           | `lazy`                       | `lazy`, `job` or `off` (chapter 16, step 1).                                                                                                      |
| `HOME_OFFICE_CATCH_UP_SCHEDULE`  | `every hour at minute 5`     | The schedule of the catch-up job, in `job` mode.                                                                                                  |
| `HOME_OFFICE_PURGE_SCHEDULE`     | `every hour`                 | The schedule of the purge of the trash.                                                                                                           |
| `HOME_OFFICE_BACKUP_SCHEDULE`    | `every day at 3am`           | The schedule of the backup.                                                                                                                       |
| `HOME_OFFICE_BACKUP_KEEP`        | `14`                         | How many copies stay.                                                                                                                             |
| `HOME_OFFICE_BACKUP_DIR`         | `storage/backups`            | The directory of the copies.                                                                                                                      |
| `HOME_OFFICE_SCHEDULE_TIME_ZONE` | not set (UTC)                | The time zone in which the schedules are read, such as `Europe/Rome` (chapter 16, step 3).                                                        |
| `HOME_OFFICE_SSL`                | not set                      | `true` or `1` when a proxy in front terminates SSL (chapter 16, step 4).                                                                          |
| `HOME_OFFICE_ALLOWED_ORIGINS`    | not set                      | The addresses that browsers use, separated by commas, when a proxy sends the application a different host (chapter 16, step 4).                   |
| `HOME_OFFICE_ENABLE_HARD_DELETE` | not set                      | `true` or `1` allows an administrator to delete a deactivated user for good (chapter 9).                                                          |
| `HOME_OFFICE_ADMIN_PASSWORD`     | a hidden prompt              | The password that `home_office:setup` gives to the first administrator.                                                                           |

A schedule is any text that Solid Queue accepts: `every day at 3am`, `every 2 hours`, or a cron line such as `0 3 * * *`. It is read in UTC, or in the zone of `HOME_OFFICE_SCHEDULE_TIME_ZONE`.

Stop the development server if it is running, because production mode listens on the same port. Then build the assets and create the databases:

```bash
RAILS_ENV=production bin/rails assets:precompile
RAILS_ENV=production bin/rails db:prepare
```

A browser keeps the cookies and the local storage of an address, and your computer is `localhost` for every option of this chapter, including the development server. Cookies are shared between ports on the same host, so the browser sends the cookies of your last attempt to the next one.

The sign-in page can show the theme of the development server, and a session from before is not valid in the new application. Delete the site data for `localhost` in your browser before you open the application (the cookies and the local storage), or use a private window.

Start the server. Run the catch-up as a job, so that you can see it work:

```bash
RAILS_ENV=production SOLID_QUEUE_IN_PUMA=true HOME_OFFICE_CATCH_UP=job bin/rails server
```

It listens on port 3000, like the development server. The databases are new and empty, so there is nobody to sign in as. In another terminal, create the first administrator:

```bash
RAILS_ENV=production bin/rails home_office:setup
```

The task prompts for the email and for a password, which it does not show. Open [localhost:3000](http://localhost:3000) and sign in.

Stop the server with `Ctrl+C` when you are done. Two things to clean up:

- `bin/rails assets:clobber` removes the assets that you built. While `public/assets` exists, development uses those files instead of your current ones, so your changes to styles and scripts do not show.
- The production databases stay in `storage/` (`production*.sqlite3`). Keep them if you want to continue, or delete them to start again.

There is nothing to commit in this step. Go on with the checks in step 5 if this is the option that you use, or continue to the options below.

## Choose where it runs

The options below run the same application in other places. Each is independent of the others, needs something that you must already have, and ends with the checks of step 5.

| Option                            | Steps   | You need                                                                                                                       | You get                                                    |
| --------------------------------- | ------- | ------------------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------- |
| This computer, in production mode | 1       | Nothing                                                                                                                        | The quickest way to see the application. You have done it. |
| A container, with Docker Compose  | 2 and 3 | Docker, on this computer or on a server                                                                                        | The application in a container, with its data in a volume. |
| A server, with Kamal              | 2 and 4 | Docker on your computer and on a server that you reach by SSH, and a container registry (step 4 has one that needs no account) | The application on a server, updated by one command.       |

Step 2 is the image, which Compose and Kamal share. Steps 3 and 4 are the options, and you can follow both to try them.

To try one option after another, undo the first one before you start the second. Work on `master` and commit each option, so that `git revert` of its commit takes it away, or make a branch for each option (`git switch -c deploy-compose`) and go back to `master` when you are done. Either way, the changes of one option never get in the way of another: they are different files.

## 2. The image

Compose and Kamal build the same image, from the `Dockerfile` that Rails generated. You change nothing in it. This step lists what the application depends on, so that you know what the options must provide.

- **The user.** The container does not run as root: it runs as the user `rails`, with id 1000. Everything it writes must be writable by that id.
- **The data.** The databases and the backups are in `/rails/storage`. It must be a volume, or the data disappears with the container. A Docker volume that is created empty receives the owner of the directory in the image, so the user 1000 can write to it. A directory of the host that you mount instead must exist and belong to the user 1000.
- **The start.** The entrypoint (`bin/docker-entrypoint`) runs `db:prepare` before it starts the server, so the databases are created and migrated when the container starts. A new version with new migrations migrates itself.
- **The port.** The server listens on port 80 inside the container (`bin/thrust` in front of Puma), and `/up` answers 200 when the application is up. That is the check that Kamal uses.
- **The key.** `config/master.key` is excluded by `.dockerignore`, so the image does not hold the key that opens the credentials. The container receives it in the variable `RAILS_MASTER_KEY`. Keep a copy of the key outside the project, as chapter 16 says: without it the credentials cannot be read.
- **The jobs.** Set `SOLID_QUEUE_IN_PUMA` in the container. The `Dockerfile` does not set it, and without it the scheduled jobs never run.

If you want to see the image on its own, the `Dockerfile` itself has the commands in its first lines.

For example, with Docker installed:

```bash
docker build -t home-office .
docker run -d -p 3000:80 \
  -e RAILS_MASTER_KEY=$(cat config/master.key) \
  -e SOLID_QUEUE_IN_PUMA=true \
  -v home-office-storage:/rails/storage \
  --name home-office home-office
```

The container starts with new, empty databases, so there is nobody to sign in as. Create the first administrator inside the running container. The `-it` is needed for the prompts of the task:

```bash
docker exec -it home-office bin/rails home_office:setup
```

Open [localhost:3000](http://localhost:3000) and sign in. The browser keeps the cookies of your earlier attempts on `localhost`, as step 1 explains.

Compose (next step) and Kamal (the one after) do the same with a file, and add what is needed to keep it running.

Remove the container if you tried it: `docker rm -f home-office`. The data is in the volume, and `docker volume rm home-office-storage` removes it.

The image stays in Docker after that. The next option builds the same image from the same `Dockerfile`, and Docker's build cache makes that build faster. The image from this step is not what it reuses, so remove it if you want the space back: `docker image rm home-office`. The build cache is cleared with `docker builder prune`.

There is nothing to commit in this step.

## 3. Docker Compose

Compose describes the container in a file and runs it with one command. The file for the application:

```yaml
# compose.yaml
# The production image on this computer:
#   export RAILS_MASTER_KEY=$(cat config/master.key)
#   docker compose up --build -d
# Every `docker compose` command needs the variable, because Compose reads this
# file for each one.
services:
  app:
    build: .
    ports:
      - "3000:80"
    environment:
      RAILS_MASTER_KEY: ${RAILS_MASTER_KEY:?Set RAILS_MASTER_KEY, for example from config/master.key}
      SOLID_QUEUE_IN_PUMA: "true"
      HOME_OFFICE_CATCH_UP: job
      # The time zone in which the schedules are read; UTC if it is not set.
      # HOME_OFFICE_SCHEDULE_TIME_ZONE: Europe/Rome
      # The other settings, with their defaults:
      # HOME_OFFICE_CATCH_UP_SCHEDULE: every hour at minute 5
      # HOME_OFFICE_PURGE_SCHEDULE: every hour
      # HOME_OFFICE_BACKUP_SCHEDULE: every day at 3am
      # HOME_OFFICE_BACKUP_KEEP: 14
      # HOME_OFFICE_BACKUP_DIR: storage/backups
      # True when a proxy in front ends SSL.
      # HOME_OFFICE_SSL: "true"
      # The addresses that browsers use, separated by commas, when a proxy
      # sends the application a different host from the one in the browser.
      # HOME_OFFICE_ALLOWED_ORIGINS: https://home-office.example.com:8081
      # True lets an administrator delete a deactivated user for good.
      # HOME_OFFICE_ENABLE_HARD_DELETE: "true"
    volumes:
      - storage:/rails/storage
    restart: unless-stopped
    healthcheck:
      test: ["CMD", "curl", "--fail", "--silent", "http://localhost/up"]
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 30s
    logging:
      options:
        max-size: 10m
        max-file: "3"

volumes:
  storage:
```

What each key does:

- `build: .` builds the image from the `Dockerfile` of the project.
- `ports: "3000:80"` makes port 80 of the container reachable at port 3000 of the host. Change the first number if 3000 is taken.
- `RAILS_MASTER_KEY` comes from your shell. The `${...:?message}` form stops Compose with the message when the variable is not set, so the key is never written in the file. Keep the key itself safe, as chapter 16 says. Compose reads the file for every command, `exec`, `logs` and `down` included, so the variable must be set for all of them.
- `SOLID_QUEUE_IN_PUMA` runs the jobs, and `HOME_OFFICE_CATCH_UP: job` makes the catch-up a job.
- The volume `storage` holds the databases and the backups. It survives `docker compose down`.
- `restart: unless-stopped` starts the container again after a crash or a reboot of the machine.
- `healthcheck` requests `/up` every 30 seconds with `curl`, which the image has. `docker compose ps` then shows whether the application is `healthy`. It only reports: Compose does not restart a container because it is unhealthy.
- `logging` keeps the log of the container to three files of 10 MB. Without it Docker keeps the whole log, and a container that runs for months can fill the disk. Kamal sets the same limit by itself.

Create `compose.yaml`. Set the key in your shell, once for each terminal, and start the container:

```bash
export RAILS_MASTER_KEY=$(cat config/master.key)
docker compose up --build -d
```

On a server, set the variable in its environment once, for example in the profile of the user that runs Compose.

The first build takes a few minutes. When it is up, create the first administrator inside the container:

```bash
docker compose exec app bin/rails home_office:setup
```

Open [localhost:3000](http://localhost:3000) and sign in. If you run Compose on a server, the address is the one of the server and the port that you chose.

The commands that you will use again:

```bash
docker compose logs -f                              # follow the log
docker compose exec app bin/rails home_office:backup # a backup now
docker compose up --build -d                         # a new version
docker compose down                                 # stop and remove the container, keep the data
docker compose down -v                              # the same, and delete the data
```

To use SSL behind a proxy, add `HOME_OFFICE_SSL: "true"` under `environment`.

Do the checks of step 5 now.

Commit: `Add a Compose file`.

## 4. Kamal

Kamal deploys the image to a server and replaces it by the next version without downtime. It runs on your computer: it builds the image there, pushes it to a registry, and sends commands over SSH to the server, which pulls the image and starts it behind `kamal-proxy`. The application is the same one: the work is the file `config/deploy.yml`.

Kamal needs:

- Docker on your computer, to build the image.
- A server that you reach by SSH with a key, and Docker on it. If Docker is missing, `bin/kamal setup` tries to install it; installing it yourself first avoids surprises.
- A registry that the server can pull from. The file that Rails generated already uses the simplest one, `localhost:5555`: when the name of the registry starts with `localhost`, Kamal starts a registry on your computer, pushes the image to it, and forwards its port over SSH to the server. It needs no account and no password. The image stays on your computer, so a deployment from another computer builds it again.
- Ports 80 and 443 of the server free, because `kamal-proxy` listens on them.
- The architecture of the server. The generated file builds an `amd64` image, which suits most servers; an ARM server, such as a Raspberry Pi, needs `arm64`.

The file that Rails generated needs few changes for the application. Some are the same for everyone and go in `config/deploy.yml`, which you commit. Others are yours alone: the address of your server, the user that connects to it, the account of a registry. If the repository will be public, they should not be in it, and Kamal has _destinations_ for this.

A destination is a name that you choose; the examples use `production`. With `bin/kamal deploy -d production`, Kamal reads `config/deploy.yml` and merges `config/deploy.production.yml` over it, and it reads the secrets from `.kamal/secrets-common` and `.kamal/secrets.production`. Without a destination it reads `.kamal/secrets-common` and `.kamal/secrets`. `config/deploy.yml` and `.kamal/secrets-common` hold what everyone shares. The two `production` files hold your values, and `.gitignore` ignores them.

The tests first. In [`test/config/repository_hygiene_test.rb`](../files/17-deployment/test/config/repository_hygiene_test.rb), add the block `describe "the Kamal files"` at the end of the `describe "the repository"` block. It checks that `config/deploy.production.yml` and `.kamal/secrets.production` are ignored, and that `config/deploy.yml` and `.kamal/secrets-common` are not.

Run it:

```bash
bin/rails test test/config/repository_hygiene_test.rb
```

The first two examples of the new block fail. Add these lines to `.gitignore`:

```gitignore
# .gitignore
# The files of a Kamal destination hold the values of a real server.
/config/deploy.*.yml
/.kamal/secrets.*
```

The pattern `/config/deploy.*.yml` does not match `config/deploy.yml`, and `/.kamal/secrets.*` does not match `.kamal/secrets-common`. The other two examples need the file to exist: rename `.kamal/secrets` to `.kamal/secrets-common`. It holds no value, it only reads `config/master.key`, so it can be committed:

```bash
git mv .kamal/secrets .kamal/secrets-common
```

Run the test again. It passes.

In `config/deploy.yml`, make Kamal refuse to run without a destination, so that the placeholders of the committed file are never deployed by mistake:

```yaml
# config/deploy.yml (after service:)
# Kamal commands need a destination (-d production): the values of a real
# server are in config/deploy.production.yml, which is not committed.
require_destination: true
```

Create `config/deploy.production.yml` with the values of your server. It is merged over `deploy.yml`.

Leave the values that Rails generated in `config/deploy.yml` as they are: the address `192.168.0.1` and the registry `localhost:5555` are placeholders, and the values of your file replace them when Kamal merges the two. A list such as `servers: web:` is replaced, not extended.

So that nobody takes the placeholder for the real address, add a line to the comment above `servers:` in `config/deploy.yml`:

```yaml
# config/deploy.yml
# Deploy to these servers.
# Placeholder: the real address is in config/deploy.production.yml.
servers:
```

```yaml
# config/deploy.production.yml (not committed)
servers:
  web:
    - 192.168.0.1
```

Put the address of your server. If you do not connect to it as root, add the user:

```yaml
# config/deploy.production.yml
ssh:
  user: app
```

If your server is not `amd64`, say so in the same file:

```yaml
# config/deploy.production.yml (an ARM server)
builder:
  arch: arm64
```

The registry is already `localhost:5555` in `config/deploy.yml`. To use a registry with an account instead (Docker Hub, GitHub, your own), put the section in `config/deploy.production.yml` and give the password through the environment:

```yaml
# config/deploy.production.yml (a registry with an account)
registry:
  server: ghcr.io
  username: your-user
  password:
    - KAMAL_REGISTRY_PASSWORD
```

```bash
# .kamal/secrets.production (not committed)
KAMAL_REGISTRY_PASSWORD=$KAMAL_REGISTRY_PASSWORD
```

Set `KAMAL_REGISTRY_PASSWORD` in your shell before you run Kamal.

Back to `config/deploy.yml`, for what everyone shares. The environment of the container: in `env: clear:` the generated file already has `SOLID_QUEUE_IN_PUMA`. Add the catch-up:

```yaml
# config/deploy.yml
env:
  clear:
    SOLID_QUEUE_IN_PUMA: true

    # What runs the catch-up that saves the occurrences of series as events once
    # they are in the past: lazy (the requests of the users), job (an hourly job,
    # and one when the application starts) or off.
    HOME_OFFICE_CATCH_UP: job

    # The time zone in which the schedules (the backup at 3am, for example) are
    # read. UTC if it is not set.
    # HOME_OFFICE_SCHEDULE_TIME_ZONE: Europe/Rome

    # The other settings, with their defaults.
    # HOME_OFFICE_CATCH_UP_SCHEDULE: every hour at minute 5
    # HOME_OFFICE_PURGE_SCHEDULE: every hour
    # HOME_OFFICE_BACKUP_SCHEDULE: every day at 3am
    # HOME_OFFICE_BACKUP_KEEP: 14
    # HOME_OFFICE_ENABLE_HARD_DELETE: true

    # The addresses that browsers use to reach the application, separated by
    # commas. Needed for live updates when a proxy sends the application a
    # different host from the one in the browser.
    # HOME_OFFICE_ALLOWED_ORIGINS: https://home-office.example.com:8081
```

Two aliases make the tasks of the application one command each. Add them to `aliases`:

```yaml
# config/deploy.yml
aliases:
  # ... console, shell, logs and dbc stay as they are
  admin: app exec --interactive --reuse "bin/rails home_office:setup"
  backup: app exec --reuse "bin/rails home_office:backup"
```

The application keeps its data in SQLite files inside the same container, in `/rails/storage`, so this file describes one service and has no `accessories` for a database. The generated file already mounts a Docker volume there (`home_office_storage`). Keep it. If you want the backups on a directory of the server that you copy from, mount one and point the backup to it. The directory must exist and belong to the user with id 1000:

```yaml
# config/deploy.yml (optional)
volumes:
  - "home_office_storage:/rails/storage"
  - "/srv/home-office/backups:/rails/backups"

env:
  clear:
    HOME_OFFICE_BACKUP_DIR: /rails/backups
```

**SSL.** Without a domain, the application runs over plain HTTP at the address of the server, and you change nothing. There are two ways to have SSL:

- A domain name that points to the server. Kamal gets a certificate for it: add `proxy: ssl: true` and `host: planner.example.com` (the generated file has the lines, commented), and `HOME_OFFICE_SSL: true` under `env: clear:`.
- Another proxy in front of the server that terminates SSL. Add `HOME_OFFICE_SSL: true` under `env: clear:` and `proxy: forward_headers: true`, so that `kamal-proxy` passes the original address and protocol on.

The commands below all take the destination: add `-d production` to each of them.

Check the files before you deploy. This prints the configuration that Kamal reads, with `config/deploy.production.yml` merged, and does not connect to the server:

```bash
bin/kamal config -d production
```

The first deployment prepares the server and deploys:

```bash
bin/kamal setup -d production
```

It builds the image, which takes a few minutes the first time, starts `kamal-proxy`, and starts the application.

Then create the first administrator. The alias runs the task in the running container, and the task prompts for the password:

```bash
bin/kamal admin -d production
```

Open the address of the server and sign in.

The commands that you will use again:

```bash
bin/kamal deploy -d production    # a new version
bin/kamal logs -d production      # follow the log
bin/kamal backup -d production    # a backup now
bin/kamal console -d production   # a Rails console
bin/kamal rollback VERSION -d production   # go back (bin/kamal app containers -d production lists the versions)
```

Kamal keeps the last containers on the server and removes its old images, but it does not remove old versions from the registry. They take space there until you clean the registry, with its own tools: for a registry of your own that is its garbage collection, and for a hosted one its settings or its web page.

Do the checks of step 5 now.

Commit: `Configure Kamal for a server`. Your `config/deploy.production.yml` and `.kamal/secrets.production` are ignored, so they are not part of it.

## 5. Checks on the whole

The same checks apply to every option. Where each option differs, this table has the commands:

|                     | Production mode here                                | Compose                                                | Kamal                                          |
| ------------------- | --------------------------------------------------- | ------------------------------------------------------ | ---------------------------------------------- |
| Address             | `http://localhost:3000`                             | `http://localhost:3000`                                | the address of the server                      |
| First administrator | `RAILS_ENV=production bin/rails home_office:setup`  | `docker compose exec app bin/rails home_office:setup`  | `bin/kamal admin -d production`                |
| Log                 | the terminal                                        | `docker compose logs -f`                               | `bin/kamal logs -d production`                 |
| Backup now          | `RAILS_ENV=production bin/rails home_office:backup` | `docker compose exec app bin/rails home_office:backup` | `bin/kamal backup -d production`               |
| Backups are in      | `storage/backups`                                   | the volume `storage`, in `backups`                     | the volume (or the directory that you mounted) |

Run `bin/ci`, then check what the tests cannot.

If you tried more than one option on `localhost`, the browser sends the cookies of the last one to the next, as in step 1. Delete the site data for `localhost`, or use a private window for each option.

### It works like the development version

Sign in as the administrator. Make an event, a task and a todo. Make a series that repeats every day, and a link between two records. Trash something and restore it. Open the home page in two windows and change something in one: the numbers of the other change by themselves.

If they do not, and the application is behind a proxy, the connection of the page to Action Cable may be refused. The log shows "Request origin not allowed" with the origin of the browser. Action Cable accepts a connection when the `Origin` of the browser has the scheme and the host of the request, and a proxy that sends the application a different host from the one in the browser makes them differ.

Set `HOME_OFFICE_ALLOWED_ORIGINS` to the address that the browser uses, and deploy again. With Kamal, put it in the file of your destination, so that it stays out of the repository:

```yaml
# config/deploy.production.yml (not committed)
env:
  clear:
    HOME_OFFICE_ALLOWED_ORIGINS: https://home-office.example.com:8081
```

A proxy that keeps the original `Host` needs nothing, and neither does the application on your computer.

### Error pages

Open an address that does not exist, such as `/nothing-here`. The 404 page of chapter 16 appears, in the colors of the application, with a link back. In production mode the application renders it from `public/404.html`; the development server shows its own page instead.

### The manifest and robots.txt

Open `/manifest.json` and `/robots.txt` on the address. The first is the JSON with the name `Home Office`, and the second asks every crawler to stay away. Neither needs a user.

### The application is up

Open `/up` on the address. It answers with a green page. It is also the address to give to an uptime check, if you use one: it answers 200 while the application runs, and it does not need a user. Stop the application and start it again (`docker compose restart`, `bin/kamal app boot -d production`, or Ctrl+C and the command of step 1): everything you made is still there. A new version with a migration (`bin/kamal deploy`, `docker compose up --build -d`) keeps the data too.

### The catch-up

In `job` mode a request does not make the past events of a series. Make a series that repeats every day, starts a week ago and has "Show a done checkbox" turned on. The "Missed events" count in the sidebar stays at zero: do not open the page of the missed events yet, because it makes the events itself.

Stop the application and start it again. The job runs when the job queue starts: look at the log for a line about `Core::CatchUpJob`. The count in the sidebar now shows the missed events. After that, the job runs every hour.

> **Nerd corner: is there a dashboard for the jobs?**
>
> Not by default: Rails does not come with a web interface for Solid Queue, and the application does not add one. The log is where the jobs show up, as the lines about `Core::CatchUpJob` and `Core::BackupJob` that you looked for above. If you want a page with the queues, the failed jobs and the recurring tasks, the Rails team maintains a separate gem for it, [Mission Control - Jobs](https://github.com/rails/mission_control-jobs).

### A backup

Make a backup with the command of the table. A file with `production-` and the date and time in its name is in the directory of the backups. If you have the `sqlite3` command, `sqlite3 <file> 'PRAGMA integrity_check'` answers `ok`.

The image has no `sqlite3`, so for Compose copy the file out of the volume first, check the copy, and delete it:

```bash
docker compose cp app:/rails/storage/backups/production-20261105-030000.sqlite3 .
sqlite3 production-20261105-030000.sqlite3 'PRAGMA integrity_check'
rm production-20261105-030000.sqlite3
```

The file name is an example: `docker compose exec app ls storage/backups` lists the real ones.

The job makes one copy a day, and none when the day already has one. With `HOME_OFFICE_BACKUP_SCHEDULE=every hour` you can see it within the hour: a line in the log for `Core::BackupJob`, and no second file.

### SSL

If you set `HOME_OFFICE_SSL`, the application answers as if every request came over HTTPS: the cookie of the session is marked secure, and every answer carries `Strict-Transport-Security`, which tells the browser to use only HTTPS for this address from now on. The redirect from plain HTTP to HTTPS is the work of the proxy: the application never sees the plain request.

### The MCP endpoint

Make a token in Settings, and call the endpoint of chapter 15 on the address of the application:

```bash
curl -s https://planner.example.com/mcp \
  -H "Authorization: Bearer ho_..." \
  -H "Content-Type: application/json" \
  -H "Accept: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```

It lists the tools. With `-H "Origin: https://other.example"` added, the answer is a 403.

### The restore drill

A backup is worth what you know about restoring it. Do it once, with data that you can lose.

Stop the application. Replace `production.sqlite3` in the storage with a backup, and delete `production.sqlite3-wal` and `production.sqlite3-shm` if they exist, because they belong to the file that you replace. Start the application and sign in: it has the data of the backup.

For each option:

```bash
# Production mode here (stop the server first)
cp storage/backups/production-20261105-030000.sqlite3 storage/production.sqlite3
rm -f storage/production.sqlite3-wal storage/production.sqlite3-shm
```

```bash
# Compose
docker compose stop
docker compose run --rm --no-deps --entrypoint sh app -c \
  'cp storage/backups/production-20261105-030000.sqlite3 storage/production.sqlite3 && rm -f storage/production.sqlite3-wal storage/production.sqlite3-shm'
docker compose start
```

```bash
# Kamal
bin/kamal app stop -d production
bin/kamal app exec -d production \
  'sh -c "cp storage/backups/production-20261105-030000.sqlite3 storage/production.sqlite3 && rm -f storage/production.sqlite3-wal storage/production.sqlite3-shm"'
bin/kamal app start -d production
```

The file name is an example: use one that `ls` shows. The backups are on the same machine as the database, so they protect against a mistake and not against a lost disk. Copy them somewhere else now and then.

### Cleaning up

If you tried an option only to see it, sign out of the application first, so that the browser does not keep your session.

Then stop the application, remove it and the data with it:

- Production mode here: `bin/rails assets:clobber`, and delete `storage/production*` (the databases) and `storage/backups`.
- Compose: `docker compose down -v --rmi local` removes the container, the volume (backups included) and the image that Compose built.
- Kamal: `bin/kamal remove -d production` removes the containers and the images from the server. It does not remove the volume with the database and the backups: delete it on the server with `docker volume rm home_office_storage`. The image that Kamal built on your computer stays in your Docker as well: find it with `docker images` and remove it with `docker image rm`.

## Checkpoint

Where you are: [`files/17-deployment/`](../files/17-deployment/) holds the files of this chapter.

`bin/ci` passes.

The application has run in production mode on your computer. If you chose them, it also runs in a Compose container and on a server through Kamal, with the values of the server in files that git ignores. One list of checks covers all of them.

Next: [Chapter 18](18-publishing-the-repository.md) prepares the repository for publication and publishes it on GitHub.
