# 18 - Publishing the repository

The application works, and it is ready for production.

This chapter makes the repository something that a stranger can open, understand and run: a license, a README, a file for the agents that use the application, a check that nothing private is in it, and a proof that a fresh copy builds and passes its tests.

The last part is about GitHub: putting the repository there, a report channel for security problems, and a workflow that runs `bin/ci` on every push.
That part is optional. The first part is not: a repository that you keep on your computer, or share some other way, needs the same things.

## What you will have at the end

- A `LICENSE` (MIT), a `README.md` for people and an `AGENTS.md` for the agents that use the application, with a test that keeps `AGENTS.md` in step with the application.
- A repository without private files or private values, in its current state and in its history.
- A fresh clone of the repository, built from nothing and passing `bin/ci`.
- Optional: the repository on GitHub, tagged with its version, with private vulnerability reporting, a CI workflow, and Dependabot.

## The files for this chapter

Every file this chapter adds is in [`files/18-publishing-the-repository/`](../files/18-publishing-the-repository/), at the same path it has in the application: `LICENSE`, `README.md`, `AGENTS.md`, `test/integration/agents_doc_test.rb`, `.github/workflows/ci.yml` and `.github/dependabot.yml`. The copies of `.erb_lint.yml` and `.gitattributes` are the whole files, each with one addition to what the earlier chapters left. For `.gitattributes` the addition is optional: it is the language bar of step 6.

`LICENSE`, `README.md` and `AGENTS.md` are drafts for you to make your own: the text below says what each holds and why, and the copies in `files/` are one possible version. Read them, and rewrite what does not sound like you. The tests only need the facts to stay.

This chapter adds no texts for the screens, so there are no Italian twins to copy.

## Decisions of this chapter

- The license is MIT: short, permissive, and understood everywhere. Another license is a change to one file.
- `README.md` is for people who want to run, deploy or change the application. `AGENTS.md` is a short reference for whoever runs or uses an instance (settings, commands, MCP), not for an agent that changes the code.
- Each of the two files stands alone. The people who use the application may not know what `AGENTS.md` is and read only the README, and an agent that reads only `AGENTS.md` should not need the README. So the settings and the commands are in both, and a test keeps them complete: both files must name every `HOME_OFFICE_` setting that the application has, and `AGENTS.md` every MCP tool.
- Nothing about your own server is in the repository, in any commit. A repository that is public cannot take it back.
- CI runs `bin/ci` itself, on the runner, so the check on GitHub is the check on your computer.

---

## 1. The license

Without a license, nobody is allowed to copy or change your code, whatever the repository says.

Create `LICENSE` with the text of the MIT license, in [`files/18-publishing-the-repository/LICENSE`](../files/18-publishing-the-repository/LICENSE).

Replace `YOUR NAME` with the name that should hold the copyright, and the year if it is not the current one.

The first line is `MIT License`: the test of step 2 checks it, and GitHub recognizes the license by its text. If you prefer another license, [choosealicense.com](https://choosealicense.com) compares the common ones.

Change the `README.md` line of step 3 to match.

Commit: `Add the license`.

## 2. AGENTS.md

An MCP client that connects to the application learns the tools from `tools/list`.

It does not learn what the application expects around them: how to authenticate, which requests are refused, what the settings of the instance are. `AGENTS.md` is that note, written for an agent that has to use a running instance. It says nothing about the code, and it doubles as a short reference for the settings and the commands.

The test first, [`test/integration/agents_doc_test.rb`](../files/18-publishing-the-repository/test/integration/agents_doc_test.rb).

It checks that:

- `AGENTS.md` exists and names, in backticks, every tool that `Core::Modules.mcp_tools` lists. A tool that is not documented fails the test.
- it names in backticks every `HOME_OFFICE_` variable that the code under `app/`, `config/`, `lib/` and `bin/`, and the `Dockerfile`, mentions. The files are read as binary, because fonts and images live in the same directories.
- `LICENSE` starts with `MIT License`.

The file in `files/` has two more examples, about the README. Leave them out for now: they belong to step 3, and without the README they would fail.

Run it:

```bash
bin/rails test test/integration/agents_doc_test.rb
```

The examples about `AGENTS.md` fail, because the file does not exist. The license example passes. Create `AGENTS.md`: [the copy in `files/`](../files/18-publishing-the-repository/AGENTS.md) has the sections below, each one short.

- **Settings of the instance.** One table with every `HOME_OFFICE_` variable and its default. The values come from the tables of chapters 16 and 17: check them against your code if you changed any.
- **Commands.** The first administrator, a backup now, a restore.
- **MCP**, last and under its own title, because it is the only part that is about agents. It has four short parts:
  - the endpoint: the address and method (`POST /mcp`), the headers, the size limit, and what the application answers to a wrong token (401), a foreign `Origin` (403), another method (405) and too many requests (429);
  - tokens: where a person makes one, that it is shown once, what a read-only token can do, and that nothing done through MCP deletes data for good;
  - the tools: one table with the nine tools, their kind (read or write), and what each is for. The arguments are not repeated: `tools/list` has them and cannot go stale;
  - how an item is named: an id, and the form of one occurrence or a whole series. Without it an agent has to guess.

The settings and the commands come first because they are useful to any agent, or any person, that has to run the application. The file is short on purpose: that is what makes it work as a reference.

Run the test again. It passes.

> **Nerd corner: agents that look for another file**
>
> `AGENTS.md` is a convention that many agents read by themselves, but not all. Some look for a file with a name of their own, and need a pointer to this one: a short file of theirs that imports it, a link, or a setting. If your agent does not read `AGENTS.md`, its documentation says how to point it there.

Commit: `Add AGENTS.md and a test that keeps it complete`.

## 3. README.md

Rails generated a `README.md` with a list of headings to fill. Replace all of it.

The [copy in `files/`](../files/18-publishing-the-repository/README.md) is relatively short on purpose: the shorter a README is, the more likely it is to be read.

It answers, in this order:

1. **What is it?** A paragraph, what it does and what it is made of.
2. **How do I run it?** `bin/setup`, the Ruby version, and the demo users that the seeds create in development, with their password. They exist only in development.
3. **How do I check it?** `bin/ci`.
4. **How do I deploy it?** The `Dockerfile`, one section for each option you actually use (Compose, Kamal), and the key: that it is not in the repository, how to make a new one, and to keep a copy.
5. **What can I set?** The table of the settings, with their defaults, and the commands that you will use on a running instance. The same tables are in `AGENTS.md`: copy them, the test checks that neither file misses a setting.
6. **How do I use it from an agent?** A token and a pointer to `AGENTS.md`.
7. **Can I help? May I use it?** Contributing, and the license.

Two things that do not belong in it: anything that the code already says, and the name or address of your own server.

The deployment section depends on what you did in chapter 17. The copy in `files/` has a section for Compose and one for Kamal. Keep the sections for the options you actually have, delete the others, and adjust the commands to your files. If you deploy some other way, write that instead.

The master key deserves its own paragraph. `config/master.key` is not in the repository, so say what a new owner does without it: delete `config/credentials.yml.enc` and run `bin/rails credentials:edit`, which writes a new key and a new credentials file. Sessions end, and nothing else is lost, because the application keeps nothing in its credentials. Right after it, ask them to keep a copy of the key outside the project.

Now the test. Add the other two examples of the copy in `files/` to `test/integration/agents_doc_test.rb`: the `describe "README.md"` block, which checks that the README names every `HOME_OFFICE_` variable, and the example "has a README that is not the generated one" in the last block.

Run it and the whole suite. Then read the README as if you had never seen the project, and rewrite whatever sounds like it was written by somebody else.

Commit: `Add the README`.

## 4. Nothing private, ever

A file that is ignored today may have been committed last month. The `.gitignore` of chapter 16 and its test cover the present. Publishing exposes every commit, so look at the past too.

List the files that are tracked, and read the list:

```bash
git ls-files
```

Look for anything that is yours alone: a database, a backup, a `.env`, a key, a `config/deploy.production.yml`, an editor folder.

The list will include `.kamal/secrets`, which Rails generated, or `.kamal/secrets-common` if you followed the Kamal option of chapter 17, which renames it. It holds no value, it only reads `config/master.key` from the file.

Then ask the history for the files that were ever added and should not have been:

```bash
git log --all --diff-filter=A --name-only --pretty=format: \
  | grep -E 'master\.key|\.env|\.sqlite3|secrets\.|deploy\..+\.yml|\.pem$' \
  | sort -u
```

Nothing should be printed. Any file that is listed is a finding.

Last, search for the values themselves: the address of your server, the user you connect with, the host name of your server if it has one (such as `planner.example.com`), and your home directory. Skip what you do not have. Replace the examples with yours (`"$HOME"` is already your home directory):

```bash
git log --all -p -S'192.168.' --oneline
git log --all -p -S"$HOME" --oneline
git grep -nIw -e 'your-user' -e 'your-host-name' $(git rev-list --all) | head
```

`-S` finds the commits that add or remove the text, and `-w` makes `git grep` match whole words only, so a short user name does not match inside another word. Nothing printed means nothing found, with one exception: the placeholder address `192.168.0.1` that Rails put in `config/deploy.yml` makes the first commit match the first search. It is not an address of yours.

If something is there, the simplest fix is also the most complete one: a repository that has never been public can start its history again. Copy the files into a new repository (without `.git`), and commit them. If you want to keep the history, `git filter-repo` rewrites it, which is a tool to learn on a copy.

Either way, a key or a password that was ever committed counts as published: replace it too (`bin/rails credentials:edit` after changing the key, a new token or password for the service).

There is nothing to commit in this step unless you found something.

## 5. A fresh clone

The repository on your computer has files that the repository does not: `config/master.key`, your databases, the assets you built, the gems that you installed once and forgot. The only way to know that a stranger can run the application is to be a stranger.

Clone it into an empty directory and use only what the README says:

```bash
git clone . ../home-office-fresh
cd ../home-office-fresh
bin/setup --skip-server
bin/ci
```

`bin/setup` has to install the gems and prepare the databases, and `bin/ci` has to pass. Neither may read `config/master.key`, which the clone does not have: tests and development use no credentials.

If something fails, read the error and check whether you missed something in an earlier step or chapter. Typical causes are a file that the tests read but git ignores, a step that `bin/setup` does not do, a version that is not pinned, and a test that depends on the data in your databases. Fix it in your repository, commit, and clone again. Do not copy the missing file into the clone.

The system tests drive a real browser, and a test can fail by timing, with nothing wrong in your files. The tests of this tutorial already carry the helpers for the failures we met, and they are in `test/support/`: the clock of the browser, the wait for transitions and the retry on a replaced document. A slower or busier machine can still show a failure that nobody saw. If a single system test fails and the error does not point to anything you did, run that test alone with `bin/rails test test/system/<file>.rb`, then run `bin/ci` again. A failure that comes back every time is real.

If the cause is not in your files, the tutorial may be wrong or incomplete. Please consider opening an issue on GitHub to let me know what failed.

The clone is also the place to try what the README says about the master key, because the clone has no key to lose. Delete `config/credentials.yml.enc` and run `bin/rails credentials:edit`. Rails writes a new key and a new credentials file and opens it in your editor: save and close.

> **Nerd corner: git shows the credentials in clear text**
>
> In the clone, `git diff` of `config/credentials.yml.enc` after the command above shows the decrypted content instead of the encrypted text. The file in the repository is encrypted. Rails adds a line to `.gitattributes` that tells git to run a converter on the file before it shows a difference, and the first `bin/rails credentials:edit` in a clone sets the converter (`diff.rails_credentials.textconv`) in that clone's git configuration. The converter decrypts with `config/master.key`, which the command created. It is meant for reviewing changes, and it works only where the key exists.
>
> Nothing in the repository or on GitHub is affected, but anything that displays the difference shows the secrets: a terminal or an editor during a screen share or a recording, a pasted `git diff`, a copied log. `git log -p` and `git show` do the same. To see the encrypted text, add `--no-textconv`: `git diff --no-textconv config/credentials.yml.enc`. To turn the conversion off in a clone, run `git config --unset diff.rails_credentials.textconv`.

Open the application too, with `bin/dev`, and sign in as a demo user. When you are done, remove the clone:

```bash
cd ..
rm -rf home-office-fresh
```

The repository is ready. If you do not want it on GitHub, this is the end of the chapter's required part: go on to "Keeping it healthy".

---

## Publishing on GitHub (optional)

The rest of this chapter puts the repository on GitHub. Read it if you are interested. It needs a GitHub account and nothing else.

## 6. Push the repository

Pushing needs a way to prove who you are to GitHub. In order of preference:

- **An SSH key.** Make a key on your computer and add its public half to your GitHub account (the [GitHub documentation](https://docs.github.com/en/authentication/connecting-to-github-with-ssh) has the steps). Nothing expires, nothing is pasted into a command, and the remote in this step (`git@github.com:…`) is already the SSH form.
- **The `gh` command** ([GitHub CLI](https://cli.github.com)). `gh auth login` signs in through the browser and keeps its own token, so you never handle one.
- **A fine-grained personal access token**, for an HTTPS remote or a script. Limit it to the one repository, give it only the permissions the job needs (pushing code needs Contents: read and write), and set an expiry. Name it for its purpose and machine, so that you can revoke one token without breaking the others. Avoid classic tokens: their `repo` scope opens all your private repositories.

A token is a password. If one leaks, revoke it in your GitHub settings and make a new one.

Create an empty repository on GitHub. Choose its name and visibility, and leave out the README, the `.gitignore` and the license: yours are in the project already. Then add it as the remote and push. The default branch of the project is `master`:

```bash
git remote add origin git@github.com:YOUR-USER/home-office.git
git push -u origin master
```

With the `gh` command, one command creates the repository and sends the branch: `gh repo create home-office --public --source . --push`. Use `--private` to start private; you can make it public later.

Open the page of the repository. GitHub shows the README, recognizes the license, and offers the topics and a description in the sidebar: fill them.

> **Nerd corner: "Your master branch isn't protected"**
>
> GitHub may show this warning on the page of the repository. Branch protection is a set of rules for a branch: changes only through a pull request, required status checks (the CI run, for example), no force-pushes, no deletion. It exists for repositories where several people can push, so that one mistake or one unreviewed change does not reach the branch everybody uses.
>
> A project that only you push to can leave it off. If you want a cheap safeguard, a rule that only forbids force-pushes and deletion of the branch stops accidents without getting in your way. The rules live under Settings, in the Rules section.

> **Nerd corner: the language bar**
>
> The repository page shows the share of each language, computed from the files in the repository. The vendored files count too: the two daisyUI files of chapter 1 and `sortablejs` together are about nine tenths of all the JavaScript, so the bar can show a quarter of the repository as JavaScript when your own scripts are a few kilobytes. Rails generates the line `vendor/* linguist-vendored` in `.gitattributes`, but `*` does not match a slash, so it covers only the files directly in `vendor/` and not `vendor/javascript/`. Mark the vendored files at any depth, and the daisyUI files, which live in `app/assets/tailwind/`: replace the generated line with these two.
>
> ```gitattributes
> # .gitattributes
> vendor/** linguist-vendored
> app/assets/tailwind/daisyui*.mjs linguist-vendored
> ```
>
> GitHub recalculates the bar after the next push to the default branch.

### Private vulnerability reporting

Someone who finds a security problem in a public repository has two bad options: to open a public issue, or to guess an address. GitHub has a third: private vulnerability reporting, where the reporter writes to you in private and the report stays between you until you publish a fix.

In the repository, open Settings (under the More menu if the tab is hidden), then Advanced Security in the "Security and quality" section of the sidebar, and click Enable next to Private vulnerability reporting. The option appears only when the repository is public, so enable it after you make the repository public. Its two settings can stay as they are: requiring a CWE (the catalog of weakness types) makes reporting harder for people who do not know which one applies, and the daily limit of reports is there against spam. Reports then arrive under the Security tab. The [GitHub documentation](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/configure-vulnerability-reporting/configuring-private-vulnerability-reporting-for-a-repository) has the current steps, because the page changes.

Nothing in the repository changes in this step, so there is nothing to commit.

## 7. CI and Dependabot

The workflow runs on every pull request and every push to `master`. It does what you do by hand: `bin/ci`.

```yaml
# .github/workflows/ci.yml
name: CI

on:
  pull_request:
  push:
    branches: [master]

# The workflow may read the repository and nothing else.
permissions:
  contents: read

jobs:
  ci:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7

      # Reads the Ruby version from .ruby-version and caches the gems.
      - uses: ruby/setup-ruby@v1
        with:
          bundler-cache: true

      # The same command as on your computer: security audits, linters, tests,
      # system tests and the seeds.
      - run: bin/ci
```

Why it is this short:

- `bin/ci` already runs the setup (`bin/setup --skip-server`), audits the gems, lints, and runs the tests, the system tests and the seeds. A workflow with one job per check would repeat that list in a second place.
- `permissions` limits the token that GitHub gives to each run (`GITHUB_TOKEN`, which is deleted when the run ends) to reading the repository, which is all `bin/ci` needs. A workflow that says nothing gets the default of the repository, and it is better to ask for what you need.
- `ruby/setup-ruby` reads `.ruby-version` and, with `bundler-cache`, installs and caches the gems.
- The system tests need a browser. The runner image of `ubuntu-latest` includes Chrome and its driver.
- The workflow does not need `config/master.key`, as the fresh clone of step 5 proved. It has no secrets.

Dependabot opens a pull request when a gem or an action has a new version, and your CI checks it:

```yaml
# .github/dependabot.yml
version: 2
updates:
  - package-ecosystem: bundler
    directory: "/"
    schedule:
      interval: weekly
    open-pull-requests-limit: 5
    groups:
      minor-and-patch:
        update-types:
          - minor
          - patch
  - package-ecosystem: github-actions
    directory: "/"
    schedule:
      interval: weekly
```

The `groups` block puts all the minor and patch updates of the gems that come in a week in a single pull request, and so in a single CI run. Major updates stay separate, because they are the ones that may break something. The second entry keeps the versions in the workflow (`actions/checkout@v7`) current too, so they need no attention from you.

One more change belongs to this step. `ruby/setup-ruby` with `bundler-cache` installs the gems inside the project, in `vendor/bundle`, and `erb_lint --lint-all` lints every `.erb` file under the project, the templates of the gems included. On your computer the gems live elsewhere, so you never saw it. Tell `erb_lint` to skip them, at the top of `.erb_lint.yml`:

```yaml
# .erb_lint.yml (after the line with the three dashes)
# The files of installed gems are not ours to lint. A CI run installs the gems
# inside the project, in vendor/bundle.
exclude:
  - vendor/**/*
  - node_modules/**/*
```

The patterns are relative to the directory where you run the command. Run `bundle exec erb_lint --lint-all` on your computer to check that nothing changed. The other checks of `bin/ci` already skip `vendor/`.

Commit the files and push:

```bash
git add .github .erb_lint.yml
git commit -m "Add CI and Dependabot"
git push
```

Open the Actions tab of the repository: the workflow is running. The first run builds the gem cache and takes longer. When it is green, you have the same guarantee on GitHub as on your computer. If it fails and `bin/ci` passes on your computer, read the log: the usual causes are a version of Ruby, Chrome or a system library that differs from yours.

GitHub Actions is free for public repositories. A private repository has a monthly quota of minutes that depends on your plan: the [billing page of GitHub](https://docs.github.com/en/billing/concepts/product-billing/github-actions) has the current numbers.

> **Nerd corner: why not a workflow for each check?**
>
> Separate jobs run in parallel and show which check failed at a glance, and that is a fine trade for a team with a long suite. Here the suite is the one you already run, in one command, and there is nobody waiting for it. One job keeps a single definition of "the build passes". If the system tests become slow enough to matter, move them to their own job with `bin/rails test:system`.

## 8. Tag the release

When the workflow is green, GitHub has checked the commit the same way your computer did. That commit is the release. Tag it with the number in `VERSION`, as chapter 1 describes. If `VERSION` still says `0.1.0`, which is the first release:

```bash
git tag -a v0.1.0 -m "Version 0.1.0"
git push origin v0.1.0
```

An _annotated_ tag (`-a`) records who made it, when, and a message. A tag is a name for one commit: it stays on that commit while the branch moves on. A plain `git push` never sends tags, which is why the second command names the tag. (`git push --follow-tags` sends the annotated tags of the commits that it pushes.)

Open the page of the repository. The tag is listed under Tags, and a link such as `https://github.com/YOUR-USER/home-office/tree/v0.1.0` shows the code as it was at that version.

Do not move a tag after you have made the repository public: others may have fetched it, and git does not update a tag that someone already has. If you find a mistake in a release, fix it, raise the number in `VERSION` (`0.1.1`), and tag the new commit.

---

## Keeping it healthy

A published application needs a little attention after you stop working on it:

- **Dependencies.** `bin/ci` runs the gem audit, and that is how a new vulnerability in a gem shows up: as a failing build. Run `bin/bundler-audit` now and then, even when you have not changed anything, or let the CI do it with a weekly schedule. With Dependabot, the updates come to you as pull requests; without it, `bundle outdated` lists them and `bundle update` applies them. Run `bin/ci` after each.
- **Rails and Ruby.** Rails publishes security releases for the current versions. Update within the same minor version when one comes out. Moving to a new Ruby changes `.ruby-version` and `mise.toml`, and the `Dockerfile` has the version too.
- **The running application.** `/up` answers 200 while the application runs. An uptime check on that address tells you when it stops. The backups protect against a mistake and not against a lost disk, so copy them somewhere else now and then, and restore one once in a while to know that it works (chapter 17).
- **The key.** `config/master.key` is the one file that you cannot get back from the repository. If you lose it, make a new one as the README says. Check that your copy exists anyway.

## Checkpoint

Where you are: [`files/18-publishing-the-repository/`](../files/18-publishing-the-repository/) holds the files of this chapter.

`bin/ci` passes, in your project and in a fresh clone of it.

The repository has a license, a README and an `AGENTS.md` that a test keeps complete. No commit holds a private file or a private value. If you chose to publish it, it is on GitHub with private vulnerability reporting, a workflow that runs `bin/ci`, Dependabot, and a tag with the version.

This is the end of the tutorial. The application is the one that the chapters built: events, tasks and todos, trash, links, repeating events, a home page, an MCP endpoint, and a path to production.
