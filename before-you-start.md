# Before you start

## What to install

- **Ruby 4.0.10**, ideally through [mise](https://mise.jdx.dev), which the project pins in `mise.toml`.
- **Rails 8.1** (`gem install rails -v "~> 8.1"`).
- **Git**.
- **SQLite 3** with its development headers, if your system packages them separately.
- **Chromium and its driver (chromedriver)**, for the system tests that `bin/ci` runs. Any Chrome-compatible browser with a matching driver works.
- **curl**, to download two files in chapter 1.
- Later, and only if you follow those parts: **`rsvg-convert`** or any tool that turns an SVG into a PNG (chapter 2), **Docker** (chapter 17).

You do not need Node.

## The files directory

[`files/`](files/) contains one directory per chapter, named like the chapter (`01-setup`, `02-look-and-components`, ...). Inside, files have the path they have in the application: `files/03-users-and-auth/test/models/user_test.rb` goes to `test/models/user_test.rb`.

- A chapter's directory holds only what the chapter adds or changes. A file that changes in a later chapter appears again there, complete.
- Copy a chapter's files over your project to catch up, or to check your own work. Applying the directories in order, 01 to 16, gives the finished application. The directories of chapters 17 and 18 hold choices: the deployment options and the files for publishing, which those chapters tell you how to pick from and adapt.
- A `REMOVED.md` in a directory lists files the chapter deletes.
- `Gemfile.lock` and `db/schema.rb` are not included: your own commands generate them.

## Conventions

- Every code block starts with the path of its file. When a block shows only part of a file, the text says so and links the full file.
- A block that shows part of a file starts at the left margin. Indent it as a whole to the place it goes; `bin/rails standard:fix` catches a line left behind.
- Shell commands assume the project's root directory.
- Tests are written first when they teach something, and described afterwards when they only guard. Most tests are in `files/` and not in the text; the text says what the omitted ones cover.
- Commit messages are suggestions. The default branch is `master`.

## Minitest expectations

The tests use Minitest::Spec, and every expectation goes through the `_()` wrapper: `_(value).must_equal x`. The aliases `value(...)` and `expect(...)` do the same. Older tutorials call the expectation directly on the object, as in `value.must_equal x`. Minitest deprecated that form in 5.12 (2019) and removed it in 6.0 (2025), so it raises an error on the version this project uses. The wrapped form works from Minitest 5.6 onward, whichever version you have. The [Minitest README](https://github.com/minitest/minitest) documents it in the "Specs" section.

## Languages

The application has two languages, English and Italian. You do not need to know Italian or type any of its letters. The tutorial is in English, and the one Italian file you create by hand, in chapter 1, repeats the English title. Every other Italian file is in [`files/`](files/) with the rest: copy each chapter's `config/locales/**/it.yml` as it is.

Keep the Italian files. The configuration declares both languages, and the tests check that every English key has an Italian one and every Italian key an English one. Several tests, from the preferences in chapter 4 onward, also check that Italian text appears on the page. The second language is what catches a hard-coded string or a missing key as a failure.

If you know another language, add it as a third one after you finish the tutorial. Copy a module's `en.yml` to a new file named after the language code, translate it, add the code to `config.i18n.available_locales`, to `locales` in `config/i18n-tasks.yml` and to the two expectations in `test/i18n_test.rb`, and run `bundle exec i18n-tasks normalize`. Check the preferences page, which lists the languages. Replacing Italian instead means changing every place that names it, and the tutorial does not cover that. A search for `it` as a locale code (`:it`, `"it"`, `it.yml`, `[en, it]`) finds them.

## Locale files and i18n-tasks

The tutorial's locale files are already normalized: they start with `---` and keep their keys in the order i18n-tasks writes them. The text never asks you to run `bundle exec i18n-tasks normalize` on them, because they need no change. Your own labels are different. A key you add by hand, or in a different position, makes the "has normalized locale files" test fail, and the same goes for a missing `---`. Run `bundle exec i18n-tasks normalize` after editing locale files, and the test passes again. Rails itself does not care about either detail; the requirement comes from i18n-tasks.

## The database is SQLite

The tutorial uses SQLite 3. It needs no server, so you can start right away, and for a personal planner it is more than enough. Some code and some tests are written for it: the database tests call `PRAGMA foreign_key_check`, and the backup in chapter 16 uses SQLite's `VACUUM INTO` and `PRAGMA integrity_check`. If you follow the tutorial with another database, such as PostgreSQL or MySQL, expect to change that code. The tutorial does not say how.

## Standards the application follows

The application follows public standards where one exists, so you can check a choice against the source instead of taking the tutorial's word for it.

### Accessibility

The application targets [WCAG 2.2](https://www.w3.org/TR/WCAG22/) level AA.

It is checked with automated tests (axe, in every component preview and in system tests, in both themes) and by hand at the end of each chapter: keyboard only, and a narrow window or 200% zoom. Screen readers are not part of these checks; where it matters, the chapters suggest trying one. Automated tools catch only some problems, so the tutorial says "targets", not "complies with".

The [quick reference](https://www.w3.org/WAI/WCAG22/quickref/) lists every success criterion with its techniques.

These criteria come up most often:

- **Structure and navigation:** landmarks, a skip link, a heading hierarchy, and a unique page title on every page (WCAG 2.4.1 and 2.4.2).
- **Contrast and color:** AA contrast in both themes, and state never shown by color alone (WCAG 1.4.1 and 1.4.3).
- **Keyboard and focus:** everything works from the keyboard, focus is visible and never trapped or hidden behind other content (WCAG 2.1.1, 2.1.2, 2.4.7 and 2.4.11).
- **Pointers:** touch targets of at least 24 by 24 pixels, and no interaction that needs a gesture or a drag; each has a button alternative (WCAG 2.5.1, 2.5.7 and 2.5.8).
- **Layout:** the page reflows at 320 px wide and at 200% zoom (WCAG 1.4.4 and 1.4.10), and respects `prefers-reduced-motion`.
- **Forms and messages:** visible labels, an error summary that links to each invalid field, and changes announced through a live region (WCAG 3.3.1, 3.3.2 and 4.1.3).

For markup and widgets, the references are the [HTML Standard](https://html.spec.whatwg.org/), [WAI-ARIA 1.2](https://www.w3.org/TR/wai-aria-1.2/) and the [ARIA Authoring Practices Guide](https://www.w3.org/WAI/ARIA/apg/). The first rule of ARIA applies: use a native element (`<dialog>`, `<button>`, `<nav>`) when one exists, and add ARIA only where HTML has no equivalent. The engine behind the axe tests is [axe-core](https://github.com/dequelabs/axe-core), whose rule descriptions explain each failure.

### Other standards

- **Dates and times:** stored times are UTC, written in ISO 8601 in queries and in the MCP server's output. Each item also keeps an [IANA time zone](https://www.iana.org/time-zones) name for its local day. Pages use `<time datetime>`.
- **Repeating events:** the recurrence rules are based on iCalendar, [RFC 5545](https://www.rfc-editor.org/rfc/rfc5545).
- **Security:** a [Content Security Policy](https://www.w3.org/TR/CSP3/) with a nonce per request, and bearer tokens ([RFC 6750](https://www.rfc-editor.org/rfc/rfc6750)) for the MCP endpoint.
- **MCP server:** the [Model Context Protocol](https://modelcontextprotocol.io/specification), whose messages are [JSON-RPC 2.0](https://www.jsonrpc.org/specification).
- **Themes and motion:** the light and dark themes follow the browser through the `prefers-color-scheme` media feature of [Media Queries Level 5](https://www.w3.org/TR/mediaqueries-5/), which also defines `prefers-reduced-motion`.

## A personal application

The application is personal: one person or a few use it, on their own computer or on a server. Some choices follow from that, and the text names each one where it is made. The first is in chapter 2: Turbo does not fetch the page of a link while the pointer rests on it.

## A note on system tests

The system tests drive a real browser, and browser tests are the most fragile part of any Rails + Turbo + JavaScript project. Timing between the browser, the server and Turbo can make a correct test fail now and then, mostly on a slower or busier machine. The tutorial adds small helpers where such problems first appear, and each one explains what it prevents.

> [!NOTE]
> This tutorial cannot promise that every test passes on every machine: if a system test fails once, run it alone and run `bin/ci` again. A failure that comes back every time is real.
