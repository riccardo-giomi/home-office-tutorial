# Home Office: how I did it

[![License: MIT](https://img.shields.io/github/license/riccardo-giomi/home-office-tutorial)](LICENSE)
[![Latest tag](https://img.shields.io/github/v/tag/riccardo-giomi/home-office-tutorial)](https://github.com/riccardo-giomi/home-office-tutorial/tags)

> [!NOTE]
> This tutorial's text is still in the draft stage. The code examples, reference files and the instructions strictly related to code have been tried and tested, except for deployment: Kamal was tried with a local server that also acts as the registry (the setup I currently use). The Docker Compose installation was tested locally.

This is a tutorial written after the development of an existing application, [Home Office](https://github.com/riccardo-giomi/home-office/tree/v0.1.2), and describes how to build it again from scratch, one step at a time.

The application itself is a personal planner with a calendar, tasks, todos, a trash, links between items, repeating events, a dashboard and an MCP server so an AI assistant can read and edit it.

> [!NOTE]
> Home Office does not implement notifications: while they are expected in an application like this, the original was developed for my use and carries my own quirks, like the fact that I find notifications distracting.

The planner is a vehicle for building a Rails application meant to last: small steps, tests before code, accessibility from the first page, translations from the first string, and a structure that lets a second module join the first without a rewrite.

You write every line that matters yourself. The tutorial explains why each piece is there and what the alternatives were.

## Who it is for

You know Ruby and have seen Rails. You can read a controller and a migration. You want to see a whole application grow instead of a feature in isolation, and you are willing to follow it for a few days.

You do not need to know Hotwire, ViewComponent, Tailwind, or anything about deployment with Kamal. They are introduced when they are needed.

## How it works

- The tutorial is a sequence of **chapters**. Each one ends with a working, tested application and a `bin/ci` that passes.
- Every step leaves the whole test suite passing. At the end of each step you can run `bin/ci`, the command that runs every check, to confirm it. It is optional because it takes longer as the application grows. The last step of each chapter asks you to run it.
- The text shows the code that teaches something: models, controllers, routes, the shape of a component, the commands to run. Files that are long, repetitive or generated (stylesheets, translations, most tests, fixtures, icons) are not pasted into the text.
- Those files are in [`files/`](files/), one directory per chapter, laid out exactly like the application. A chapter's directory holds only the files that chapter adds or changes, in their state at the end of the chapter. Copy them into your project, or compare yours with them.
- Every chapter suggests commit messages. They are the ones used in the finished application, so your history will resemble it.

### Files, not generators

This tutorial rebuilds an existing application, so it shows each file as it ends up and mostly does not use generators or scaffolding.

Most generated files would be rewritten almost completely anyway: tests come first, views are components, text goes through i18n, and models follow the conventions of chapter 1. In your own projects, generators are a fine starting point, and you can find plenty of tutorials or guides on how to use them.

## Before you start

Read [Before you start](before-you-start.md) first. It lists what to install and explains the conventions in more detail.

## Contents

| #  | Chapter                                                               | You build                                            |
| -- | --------------------------------------------------------------------- | ---------------------------------------------------- |
|  1 | [Setup](chapters/01-setup.md)                                         | The skeleton, the test and quality tooling, `bin/ci` |
|  2 | [Look and components](chapters/02-look-and-components.md)             | Themes, the first interface components, the favicon  |
|  3 | [Users and authentication](chapters/03-users-and-auth.md)             | Sign-in, roles, user administration                  |
|  4 | [Preferences and shell](chapters/04-preferences-and-shell.md)         | Per-user settings, the page shell, the sidebar       |
|  5 | [Entities and events](chapters/05-entities-and-events.md)             | The shared record, events, forms                     |
|  6 | [Calendar](chapters/06-calendar.md)                                   | Month, week and day views, the agenda                |
|  7 | [Tasks and schedule](chapters/07-tasks-and-schedule.md)               | Tasks, states, the schedule                          |
|  8 | [Todos](chapters/08-todos.md)                                         | Priorities, ordering, drag and drop                  |
|  9 | [Trash](chapters/09-trash.md)                                         | Soft delete, restore, purge                          |
| 10 | [Navigation](chapters/10-navigation.md)                               | Day hours, grouped preferences, back to top          |
| 11 | [Links](chapters/11-links.md)                                         | Linking items, from a selection or to a new item     |
| 12 | [Recurrence](chapters/12-recurrence.md)                               | Repeating events and their scopes                    |
| 13 | [Extra views](chapters/13-extra-views.md)                             | Important, missed and forgotten items, "Show in"     |
| 14 | [Home dashboard](chapters/14-home-dashboard.md)                       | The home page as cards of numbers                    |
| 15 | [MCP server](chapters/15-mcp-server.md)                               | Tokens and tools for an AI assistant                 |
| 16 | [Preparing for production](chapters/16-preparing-for-production.md)   | Catch-up job, backups, proxy, error pages, manifest  |
| 17 | [Deployment](chapters/17-deployment.md)                               | Production mode, Docker Compose, Kamal               |
| 18 | [Publishing the repository](chapters/18-publishing-the-repository.md) | License, README, GitHub, CI                          |

## License

MIT. See `LICENSE`. Third-party files in `files/` keep their own licenses: daisyUI (MIT) and the Inter font (SIL Open Font License, in `files/02-look-and-components/app/assets/fonts/Inter-LICENSE.txt`).
