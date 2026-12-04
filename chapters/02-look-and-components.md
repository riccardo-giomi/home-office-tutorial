# 2 - Look and components

This chapter gives the application its look and builds the generic interface components every later page uses: buttons, form fields, a modal, the sidebar, the header, and more. All of them are `Core::UI` components, each with tests and a preview in Lookbook.

At the end, the home page is unchanged. What exists is a library of tested components that works in a light and a dark theme, and a test that checks every preview for accessibility in both.

## What you will have at the end

- A light and a dark theme, and Inter as the application's font.
- A custom favicon, different from the Rails default ones.
- Eighteen `Core::UI` components, from the button to the sidebar, and a preview for each.
- Stimulus controllers for the components that need JavaScript: modal, sidebar, theme switch, clock, and two small helpers.
- Tests that render every preview, check each one with axe in both themes, and check it at the width of a small phone.

## The files for this chapter

Every file this chapter adds or changes is in [`files/02-look-and-components/`](../files/02-look-and-components/), at the same path it has in the application: 99 files, plus a `REMOVED.md` file. This last file, as the name suggests, lists the files that will be removed during the chapter.

The text here shows the interesting parts. The previews, most tests, the locale files and the long CSS are in the directory only; each step says which. When in doubt, compare your file with the copy there.

Components take plain values, never users, sessions or preferences, because none of those exist yet. Previews use a small stand-in model where a form is needed.

---

## 1. The favicon

Rails generated `public/icon.png` and `public/icon.svg`, a red circle, and the layout already links both. Replace them with a monitor with a check mark: a favicon needs one bold shape that stays readable at 16 pixels.

```xml
<!-- public/icon.svg -->
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512">
  <style>
    .body { fill: #3b5bdb; }
    .screen { fill: #eef1ff; }
    .check { stroke: #3b5bdb; }
    @media (prefers-color-scheme: dark) {
      .body { fill: #91a7ff; }
      .screen { fill: #1c2340; }
      .check { stroke: #91a7ff; }
    }
  </style>
  <rect class="body" x="48" y="64" width="416" height="288" rx="40"/>
  <rect class="screen" x="80" y="96" width="352" height="224" rx="16"/>
  <path class="check" d="M168 212l64 64 112-120" fill="none" stroke-width="44" stroke-linecap="round" stroke-linejoin="round"/>
  <rect class="body" x="226" y="352" width="60" height="56"/>
  <rect class="body" x="132" y="408" width="248" height="40" rx="20"/>
</svg>
```

The `@media` block gives the icon its own dark variant in browsers that honor it. The PNG is the one the Apple touch icon uses, and it must be opaque. Make it from the SVG with `rsvg-convert` (any tool that renders SVG to a 512 by 512 PNG works):

```bash
rsvg-convert --width 512 --height 512 --background-color white public/icon.svg --output public/icon.png
```

If you have no such tool, copy [`public/icon.png`](../files/02-look-and-components/public/icon.png) from the chapter's files.

Start `bin/rails server` and check the browser tab. Browsers cache favicons for a long time; if the red circle stays, reload the page bypassing the cache.

Optionally, run `bin/ci`. It passes.

Commit: `Favicon: a monitor with a check mark`.

## 2. Themes and Inter

The look comes from daisyUI themes: named sets of colors, radii and sizes, switched by a `data-theme` attribute. This application has two, `light` and `dark`. With no attribute, the browser's own color scheme decides.

Replace the contents of `app/assets/tailwind/application.css`. The first part turns off daisyUI's built-in themes and defines the light one:

```css
/* app/assets/tailwind/application.css (the start) */
@import "tailwindcss";
@plugin "./daisyui.mjs" {
  themes: false;
}
@plugin "./daisyui-theme.mjs" {
  name: "light";
  default: true;
  color-scheme: light;
  --color-base-100: oklch(100% 0 0);
  --color-base-200: oklch(97.5% 0.003 260);
  --color-base-300: oklch(92.5% 0.006 260);
  --color-base-content: oklch(24% 0.015 260);
  --color-primary: oklch(52% 0.14 262);
  --color-primary-content: oklch(99% 0.005 262);
  /* ...secondary, accent, neutral, info, success, warning, error, each with its -content color... */
  --radius-selector: 0.375rem;
  --radius-field: 0.375rem;
  --radius-box: 0.5rem;
  --size-selector: 0.25rem;
  --size-field: 0.25rem;
  --border: 1px;
  --depth: 1;
  --noise: 0;
}
```

- `default: true` makes light the theme when the browser has no preference; the dark theme sets `prefersdark: true` and applies when the browser asks for dark.
- Every color is a token (`base-100`, `primary`, `error`, ...), written in `oklch`, whose first value is the perceived lightness. Views and components use tokens only, never Tailwind's palette colors such as `bg-red-500`, so both themes keep working. A test enforces this below.
- Each `-content` color is the text color for its background, meant to pass the WCAG AA contrast ratio against it.

The rest of the file defines the dark theme with the same tokens and different values, then the font and two base rules. Copy [`application.css`](../files/02-look-and-components/app/assets/tailwind/application.css) for the complete file; these are the last four blocks:

```css
/* app/assets/tailwind/application.css (the end) */
@font-face {
  font-family: "Inter";
  src: url("InterVariable.woff2") format("woff2");
  font-weight: 100 900;
  font-style: normal;
  font-display: swap;
}
@theme {
  --font-sans: "Inter", ui-sans-serif, system-ui, sans-serif;
}
html {
  font-size: 106.25%;
}
table,
time {
  font-variant-numeric: tabular-nums;
}
```

The theme values are a starting point; the axe check in step 9 is what decides whether a color is good enough. The base font size is 17 pixels, a little above the browser default, and tabular numbers keep times and table columns aligned.

[Inter](https://rsms.me/inter/) is vendored like daisyUI in chapter 1: the application serves it, so nothing loads from a third party. Download the release, keep the variable font and the license (the SIL Open Font License asks that the license travels with the font):

```bash
mkdir -p app/assets/fonts
curl -fsSLo inter.zip https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip
unzip -j inter.zip web/InterVariable.woff2 LICENSE.txt -d app/assets/fonts
mv app/assets/fonts/LICENSE.txt app/assets/fonts/Inter-LICENSE.txt
rm inter.zip
```

Propshaft, the asset pipeline, rewrites `url("InterVariable.woff2")` to the fingerprinted path when the stylesheet is served.

Two tests guard the result. `themes_test.rb` reads the stylesheet Tailwind builds and checks the two themes, the automatic scheme and the font; `palette_test.rb` fails when app code uses a palette color. Copy both from the chapter's files ([`themes_test.rb`](../files/02-look-and-components/test/themes_test.rb), [`palette_test.rb`](../files/02-look-and-components/test/palette_test.rb)). The palette test is the shorter one:

```ruby
# test/palette_test.rb
require "test_helper"

# Raw palette colors bypass the themes (and dark mode); colors come from daisyUI tokens
describe "colors" do
  it "uses theme tokens, never Tailwind palette colors, in app code" do
    palette = /\b(?:text|bg|border|ring|fill|stroke|from|to|via)-(?:red|green|blue|gray|slate|zinc|neutral|stone|orange|amber|yellow|lime|emerald|teal|cyan|sky|indigo|violet|purple|fuchsia|pink|rose)-\d{2,3}\b/
    offenders = Dir[Rails.root.join("app/{views,components,helpers}/**/*.{erb,rb}")].select { |file| File.read(file).match?(palette) }
    _(offenders.map { |file| Pathname(file).relative_path_from(Rails.root).to_s }).must_be_empty
  end
end
```

The tests read the built stylesheet, and `bin/rails test` rebuilds it only when you run the whole suite. With file arguments it does not. Build it yourself first, then run the two tests:

```bash
bin/rails tailwindcss:build
bin/rails test test/themes_test.rb test/palette_test.rb
```

Then start the server and open <http://localhost:3000>: the heading is now in Inter. If the server is already running stop it and restart, otherwise you will not see the font change.

Switch your system to dark mode to see the dark theme.

Optionally, run `bin/ci`. It passes.

Commit: `Add the light and dark themes and Inter`.

## 3. The first component: the button

A component is a Ruby class with a template, rendered on its own and tested on its own. This chapter keeps them all under `Core::UI`: `Core` is the application's first module, and `UI` stands for the generic interface pieces any module may use. The constant is `Core::UI`, not `Core::Ui`, so tell Rails' inflector that "UI" is an acronym by replacing the contents of `config/initializers/inflections.rb` with:

```ruby
# config/initializers/inflections.rb
ActiveSupport::Inflector.inflections(:en) do |inflect|
  inflect.acronym "UI"
end
```

Remove the `hello_controller.js` Rails generated in `app/javascript/controllers/`; step 9 adds a test that keeps generator leftovers out.

Start with the tests. A button is a `<button>` that does something; with `href:` it is a link drawn as a button, because it goes somewhere:

```ruby
# test/components/core/ui/button_component_test.rb
require "test_helper"

describe Core::UI::ButtonComponent do
  include ViewComponent::TestHelpers

  it "renders a button with the variant class and the block content" do
    render_inline(Core::UI::ButtonComponent.new(type: :submit, variant: :secondary)) { "Save" }
    assert_selector "button.btn.bg-base-100.border-base-300[type=submit]", text: "Save"
  end

  it "defaults to a primary button of type button" do
    render_inline(Core::UI::ButtonComponent.new) { "Go" }
    assert_selector "button.btn.btn-primary[type=button]", text: "Go"
  end

  it "rejects an unknown variant" do
    _ { render_inline(Core::UI::ButtonComponent.new(variant: :flashy)) { "x" } }.must_raise KeyError
  end

  it "is a link that looks like a button when it is given an address" do
    render_inline(Core::UI::ButtonComponent.new(href: "/planner/events/1/edit")) { "Edit event" }
    assert_selector "a.btn.btn-primary[href='/planner/events/1/edit']", text: "Edit event"
    assert_no_selector "button"
  end
end
```

[The complete test](../files/02-look-and-components/test/components/core/ui/button_component_test.rb) has three more examples: the danger variant, the secondary look and a small square icon button.

Leave out the example named "shares the secondary look with the tabs and the period navigation, so there is one gray" for now. It uses the tabs component of step 7, which does not exist yet, and the suite would fail until then. Step 7 says when to add it back.

Run it, see it fail, then write the component:

```ruby
# app/components/core/ui/button_component.rb
class Core::UI::ButtonComponent < ApplicationComponent
  SIZES = {xs: "btn-xs", sm: "btn-sm"}.freeze
  VARIANTS = {primary: "btn-primary", secondary: "bg-base-100 border-base-300 hover:bg-base-300", ghost: "btn-ghost", danger: "btn-error"}.freeze

  # With href it is a link drawn as a button (it goes somewhere), without href
  # it really is a button (it does something).
  #
  # size: :xs and square: true make it small and icon-only (24 px, the least a
  # target may be)
  def initialize(variant: :primary, type: :button, href: nil, size: nil, square: false, **html_options)
    @variant = variant
    @size = size
    @square = square
    @href = href
    @type = type
    @html_options = html_options
  end

  def call
    classes = ["btn", VARIANTS.fetch(@variant), (SIZES.fetch(@size) if @size), ("btn-square" if @square)].compact
    return link_to(content, @href, class: classes, **@html_options) if @href

    tag.button(content, type: @type, class: classes, **@html_options)
  end
end
```

- `primary` is the page's one main action. `secondary` is a quiet gray built from tokens: daisyUI's own default button takes the page color in the dark theme, so this one rests on `base-100` and hovers on `base-300`.
- `fetch` raises on an unknown variant, so a typo fails in the test and not as a button without a style.
- The component has no template: `call` returns the markup. A template file is only worth it when the markup is long.
- Extra options (`data:`, `aria-*`, `id:`) pass through to the element.

Every component has a preview, a page of its own showing each state. Previews live in `test/components/previews/`, and Lookbook lists them.

Write plain `def` methods, one per example: Lookbook finds examples by reading the file, and a test in step 9 enforces it.

```ruby
# test/components/previews/core/ui/button_component_preview.rb
class Core::UI::ButtonComponentPreview < ViewComponent::Preview
  def primary
    render(Core::UI::ButtonComponent.new(type: :submit)) { "Save" }
  end

  def secondary
    render(Core::UI::ButtonComponent.new(variant: :secondary)) { "Show as list" }
  end

  def ghost
    render(Core::UI::ButtonComponent.new(variant: :ghost)) { "Sign out" }
  end

  def danger
    render(Core::UI::ButtonComponent.new(variant: :danger)) { "Delete event" }
  end

  # A link drawn as a button: it goes somewhere (a button does something)
  def as_a_link
    render(Core::UI::ButtonComponent.new(href: "#")) { "Edit event" }
  end
end
```

Run the server and open <http://localhost:3000/lookbook>. The Button previews are there. If Lookbook shows "There isn't much to see yet", the server was started before the previews directory existed: stop it and start it again.

From here on, a component is done when it has a test, a preview with every state, and a look in Lookbook.

## 4. Link, Icon and the page title

**Link.** A link is at least 24 by 24 pixels, the minimum WCAG 2.2 asks of a target (success criterion 2.5.8):

```ruby
# app/components/core/ui/link_component.rb
class Core::UI::LinkComponent < ApplicationComponent
  # min-h-6/min-w-6: WCAG 2.5.8 asks for targets of at least 24x24 CSS px
  def initialize(href:, **html_options)
    @href = href
    @html_options = html_options
  end

  def call
    link_to(content, @href, class: "link inline-flex items-center min-h-6 min-w-6", **@html_options)
  end
end
```

**Icon.** The icons are [Heroicons](https://heroicons.com) "outline" paths, kept in one hash so that every icon in the application comes from one place and is always decorative (`aria-hidden`): the text next to it, or a visually hidden label, carries the meaning.

```ruby
# app/components/core/ui/icon_component.rb (the paths are shortened here)
class Core::UI::IconComponent < ApplicationComponent
  PATHS = {
    home: "m2.25 12 8.954-8.955c.44-.439 ...",
    cog: "M9.594 3.94c.09-.542.56-.94 ...",
    # ...users, swatch, sun, moon, calendar, bars, x_mark, check, warning
  }.freeze

  def initialize(name:, **html_options)
    @name = name
    @html_options = html_options
  end

  def call
    tag.svg(tag.path(d: PATHS.fetch(@name), "stroke-linecap": "round", "stroke-linejoin": "round"),
      xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
      "stroke-width": "1.5", "aria-hidden": "true", class: "size-5 shrink-0", **@html_options)
  end
end
```

Copy [`icon_component.rb`](../files/02-look-and-components/app/components/core/ui/icon_component.rb) for the real paths.

A second component, `IconGalleryComponent`, draws every icon at two sizes so that a new one can be judged next to the others; it lists `PATHS`, so a new icon appears in the preview without touching it. Copy it and the specs and previews of Link and Icon:

- `app/components/core/ui/icon_gallery_component.rb`
- `test/components/core/ui/{link,icon,icon_gallery}_component_test.rb`
- `test/components/previews/core/ui/{link,icon}_component_preview.rb`

**The page title.** A page title reads "Page | Home Office": the specific part first, the application name last. A helper builds it, and the layout uses it:

```ruby
# app/helpers/core/page_title_helper.rb
module Core::PageTitleHelper
  # "Page | Home Office": the specific part first, the app name last
  def page_title
    [content_for(:title), t("core.app_name")].compact_blank.join(" | ")
  end
end
```

```erb
<%# app/views/layouts/application.html.erb (inside <head>) %>
<title><%= page_title %></title>
...
<meta name="application-name" content="<%= t("core.app_name") %>">
```

The helper needs a translation. Add `app_name` under `core:` in both locale files:

```yaml
# config/locales/core/en.yml (add)
en:
  core:
    app_name: Home Office
```

The Italian file has the same line under `it:`.

Run `bundle exec i18n-tasks normalize` after every locale edit in this chapter, as described in [Before you start](../before-you-start.md#locale-files-and-i18n-tasks); the final files are [`en.yml`](../files/02-look-and-components/config/locales/core/en.yml) and [`it.yml`](../files/02-look-and-components/config/locales/core/it.yml). Copy the helper's test from [`page_title_helper_test.rb`](../files/02-look-and-components/test/helpers/core/page_title_helper_test.rb).

**No prefetch on hover.** Turbo fetches the page of a link when the pointer rests on it for 100 milliseconds, so the page is ready if the user clicks. The application is [personal](../before-you-start.md#a-personal-application), and for one or a few users the time saved is small. Turn it off in the same `<head>`, after `csp_meta_tag`:

```erb
<%# app/views/layouts/application.html.erb (inside <head>, after csp_meta_tag) %>
<%# No prefetch on hover: with a single user it saves little, and its request would read the notice meant for the refresh that follows a change %>
<meta name="turbo-prefetch" content="false">
```

> **Nerd corner: what a prefetch costs**
>
> A prefetch is an ordinary GET request. The server runs the action and renders the page, and Turbo keeps the response for 10 seconds, in case the user clicks the link. Two side effects follow. A notice that Rails keeps for the next request goes into the prefetched page, which may never be shown, so the notice is lost. And the response to a prefetch can arrive after the response to a later click, carrying the page as it was before that click.
>
> In this application, many changes respond with a notice and a refresh of the page. When the new content puts a link under the resting pointer, the prefetch reaches the server before the refresh, and the notice disappears. The system tests would also need to stop the prefetch to stay reliable. Turning it off removes both problems, for the cost of a 100-millisecond head start on a click.
>
> To keep prefetch in another application, mark only the links that must not be fetched in advance with `data-turbo-prefetch="false"`. The attribute works on a link and on any element that contains links.

## 5. Form fields and error summaries

Two components carry most of a form's accessibility.

**Field** renders a label, a control, an optional hint and the field's errors. It connects them the way assistive technology needs: the label points at the control, and `aria-describedby` points at the hint and the error, with `aria-invalid` set when there is an error. An error message starts with an icon, so color is never the only signal.

```ruby
# app/components/core/ui/field_component.rb
class Core::UI::FieldComponent < ApplicationComponent
  CLASSES = {select: "select w-full", check_box: "checkbox", text_area: "textarea w-full"}.freeze

  def initialize(form:, attribute:, label:, as: :text_field, hint: nil, choices: nil, **input_options)
    @form = form
    @attribute = attribute
    @label = label
    @as = as
    @hint = hint
    @choices = choices
    @input_options = input_options
  end

  def field_id = @form.field_id(@attribute)

  def errors
    object = @form.object
    object.respond_to?(:errors) ? object.errors.messages_for(@attribute) : []
  end

  def control
    if @as == :select
      @form.select(@attribute, @choices, {}, input_attributes)
    else
      @form.public_send(@as, @attribute, input_attributes)
    end
  end

  private

  def input_attributes
    describedby = [@hint && "#{field_id}_hint", errors.any? && "#{field_id}_error"].select(&:itself).join(" ").presence
    {
      class: CLASSES.fetch(@as, "input w-full"),
      "aria-describedby": describedby,
      "aria-invalid": ("true" if errors.any?)
    }.merge(@input_options).compact
  end
end
```

`as:` is the name of the form builder's method (`text_field`, `email_field`, `password_field`, `select`, `check_box`, `text_area`), so the component does not need one branch per input type. The template is in [`field_component.html.erb`](../files/02-look-and-components/app/components/core/ui/field_component.html.erb): a label above the control (to its right for a check box), then the hint, then the errors, each with the id that `aria-describedby` names.

**ErrorSummary** sits at the top of a form that failed validation. It is an alert listing every message, and each message links to its field. Two details make it usable:

```ruby
# app/components/core/ui/error_summary_component.rb
class Core::UI::ErrorSummaryComponent < ApplicationComponent
  def initialize(record:, id: "error-summary", autofocus: true)
    @record = record
    @id = id
    @autofocus = autofocus
  end

  def render? = @record.errors.any?

  # [message, field id or nil]; the id matches form_with's default for a model
  def items
    @record.errors.map do |error|
      [error.full_message, (error.attribute == :base) ? nil : "#{@record.model_name.param_key}_#{error.attribute}"]
    end
  end
end
```

- `render?` makes the component render nothing for a valid record, so a view can always include it.
- `autofocus` is honored by Turbo after a 422 response, so keyboard and screen reader users land on the summary. Errors on `:base` have no field to link to.
- Turbo scrolls to a same-page anchor but leaves focus on the link. A small Stimulus controller moves focus to the field the link names:

```js
// app/javascript/controllers/focus_link_controller.js
import { Controller } from "@hotwired/stimulus"

// Turbo scrolls to a same-page anchor but leaves focus on the link, so keyboard and
// screen reader users would not land in the field the link names.
// We focus it ourselves.
export default class extends Controller {
  focus(event) {
    const target = document.getElementById(event.currentTarget.hash.slice(1))
    if (!target) return

    event.preventDefault()
    target.focus()
  }
}
```

Copy the summary's template ([`error_summary_component.html.erb`](../files/02-look-and-components/app/components/core/ui/error_summary_component.html.erb)); it renders the translated title, `"1 error prevented saving"` or `"N errors prevented saving"`.

Add the keys:

```yaml
# config/locales/core/en.yml (add under core: ui:)
error_summary:
  title:
    one: 1 error prevented saving
    other: "%{count} errors prevented saving"
```

The Italian text is in [`it.yml`](../files/02-look-and-components/config/locales/core/it.yml).

No model with a form exists yet, so the previews and tests use a stand-in: any `ActiveModel` object works as a record.

```ruby
# test/components/previews/example_user.rb
# A stand-in record for previews and component tests: the components take any ActiveModel object,
# and this one has the shape of the sign-in and user forms without needing a table
class ExampleUser
  include ActiveModel::Model

  attr_accessor :email_address, :password, :role

  validates :email_address, presence: true
  validates :password, length: {minimum: 12}, allow_blank: true
end
```

Copy the specs and previews: `field_component_test.rb`, `error_summary_component_test.rb`, and the two previews, from the chapter's files.

## 6. Flash messages

A flash is a short message after an action. A success notice is a polite `role="status"`; an error is an assertive `role="alert"`. Anything else, or an empty message, renders nothing:

```ruby
# app/components/core/ui/flash_component.rb
class Core::UI::FlashComponent < ApplicationComponent
  KINDS = {
    "notice" => {role: "status", css: "alert-soft alert-success", icon: "M9 12.75 11.25 15 15 9.75M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0Z"},
    "alert" => {role: "alert", css: "alert-soft alert-error", icon: "M12 9v3.75m9-.75a9 9 0 1 1-18 0 9 9 0 0 1 18 0Zm-9 3.75h.008v.008H12v-.008Z"}
  }.freeze

  def initialize(kind:, message:)
    @kind = kind.to_s
    @message = message
  end

  def render? = KINDS.key?(@kind) && @message.present?

  def config = KINDS.fetch(@kind)
end
```

The keys are the names of Rails' own flash types, so a later layout can render `flash` entries directly. Copy [`flash_component.html.erb`](../files/02-look-and-components/app/components/core/ui/flash_component.html.erb), the spec and the preview. A message can hold a title with no space to break at, so the template lets the text wrap anywhere (`wrap-anywhere`), and the preview has an example with the longest title.

Run `bin/rails test` and fix what fails. The full suite includes the i18n tests, which means every key must exist in both languages and be used.

Optionally, run `bin/ci`. It passes.

Commit: `Add the first Core::UI components`.

## 7. The shape of a page

Five components give pages the same shape: a heading with the way back right under it, a toolbar, the content, and an actions row at the end of a form.

| Component              | What it does                                                                                        |
| ---------------------- | --------------------------------------------------------------------------------------------------- |
| `PageHeaderComponent`  | The `<h1>` and, under it, an optional back link.                                                    |
| `PageToolbarComponent` | A row of actions under the heading: the main action at the start, a way to another view at the end. |
| `FormActionsComponent` | The buttons at the end of a form: the main action at one end, the dangerous one at the other.       |
| `TabsComponent`        | A choice between views of the same thing, as links.                                                 |
| `ModalComponent`       | A dialog opened by a button.                                                                        |

Copy `page_header_component.rb` and `page_toolbar_component.rb` with their specs and previews. They are short but worth reading, since they implement two decisions about the application:

- The back link sits under the heading, far from the buttons at the page's end, so one is not hit by mistake for the other.
- The toolbar is a plain group, not `role="toolbar"`: that role promises arrow-key navigation inside it, which a row of links and buttons does not have.

**FormActions** uses ViewComponent slots, `renders_one`, so the caller names the two buttons:

```ruby
# app/components/core/ui/form_actions_component.rb
class Core::UI::FormActionsComponent < ApplicationComponent
  renders_one :primary
  renders_one :danger

  CLASSES = "mt-8 flex flex-col gap-8 sm:flex-row sm:items-center sm:justify-between " \
    "[&>.btn]:w-full [&>div>.btn]:w-full sm:[&>.btn]:w-auto sm:[&>div>.btn]:w-auto".freeze

  def call
    tag.div(safe_join([primary, danger].compact), class: CLASSES)
  end
end
```

On a phone the buttons stack and stretch with a wide gap, so the dangerous one cannot be tapped by accident. A form's primary button can sit outside the `<form>` element when the dangerous action is a separate form; give it `form: "<form id>"` for that.

**Tabs** are links, not buttons: every tab has an address of its own, so it can be bookmarked and reached with the back button. The current tab is a solid button with a check mark, so the state is not carried by color alone.

```ruby
# app/components/core/ui/tabs_component.rb
class Core::UI::TabsComponent < ApplicationComponent
  # The same quiet gray as a secondary button; the current tab is the one solid button
  BUTTON = "btn btn-sm #{Core::UI::ButtonComponent::VARIANTS.fetch(:secondary)}".freeze
  CURRENT = "btn btn-sm btn-neutral".freeze

  # items: [[label, href, current?], ...]
  def initialize(items:, label: nil)
    @items = items
    @label = label
  end

  def call
    tag.ul(class: "flex flex-wrap gap-2", "aria-label": @label) do
      safe_join(@items.map { |text, href, current| tag.li(link(text, href, current)) })
    end
  end

  private

  def link(text, href, current)
    link_to(href, class: (current ? CURRENT : BUTTON), "aria-current": ("true" if current)) do
      safe_join([(render(Core::UI::IconComponent.new(name: :check)) if current), text].compact)
    end
  end
end
```

Add back to `test/components/core/ui/button_component_test.rb` the example you left out in step 3, "shares the secondary look with the tabs and the period navigation, so there is one gray". Run the file again: all of its examples pass now.

**Modal** is a native `<dialog>`. The browser provides what a hand-made modal gets wrong: the focus trap, the Escape key and the return of focus to the trigger. A small Stimulus controller opens and closes it:

```ruby
# app/components/core/ui/modal_component.rb
# A native <dialog>: the browser provides the focus trap, Escape and focus return to the trigger
class Core::UI::ModalComponent < ApplicationComponent
  def initialize(id:, title:, trigger:, trigger_variant: :secondary, trigger_size: nil)
    @id = id
    @title = title
    @trigger = trigger
    @trigger_variant = trigger_variant
    @trigger_size = trigger_size
  end
end
```

```erb
<%# app/components/core/ui/modal_component.html.erb %>
<%# turbo:before-cache closes it, so a cached page never comes back with the dialog open but not modal %>
<div data-controller="modal" data-action="turbo:before-cache@document->modal#close">
  <%= render(Core::UI::ButtonComponent.new(variant: @trigger_variant, size: @trigger_size, "aria-haspopup": "dialog", data: {action: "modal#open"})) { @trigger } %>
  <dialog id="<%= @id %>" class="modal" aria-labelledby="<%= @id %>-title" data-modal-target="dialog" data-action="click->modal#backdrop">
    <div class="modal-box">
      <h2 id="<%= @id %>-title" class="text-lg font-bold"><%= @title %></h2>
      <div class="py-4"><%= content %></div>
      <form method="dialog" class="modal-action">
        <%= render(Core::UI::ButtonComponent.new(type: :submit, variant: :ghost)) { t("core.ui.modal.close") } %>
      </form>
    </div>
  </dialog>
</div>
```

```js
// app/javascript/controllers/modal_controller.js
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog"]

  open() {
    this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }

  // daisyUI's .modal fills the viewport, so a click on the dialog itself is a click on the backdrop
  backdrop(event) {
    if (event.target === this.dialogTarget) this.close()
  }
}
```

Add the close label:

```yaml
# config/locales/core/en.yml (add under core: ui:)
modal:
  close: Close
```

Copy the specs and previews of the five components. The modal's preview shows the trigger button; click it to open the dialog. A second example has long content, to check that the dialog scrolls inside its box on a small screen.

Optionally, run `bin/ci`. It passes.

Commit: `Add the page-shape components`.

## 8. The page itself

The last group is the page-level pieces: what every full page has around its content. Most need a Stimulus controller.

| Component                 | What it does                                                                       | Controller            |
| ------------------------- | ---------------------------------------------------------------------------------- | --------------------- |
| `SkipLinkComponent`       | "Skip to main content", visible on focus, for keyboard users and readers.          | `focus-link` (step 5) |
| `LiveRegionComponent`     | One persistent region that screen readers announce updates from.                   |                       |
| `NoscriptNoticeComponent` | Covers the page with a notice when JavaScript is off.                              |                       |
| `HeaderComponent`         | The top bar: the menu button, the application name, the page title.                | `sidebar`             |
| `SidebarComponent`        | The navigation: always shown from 1280 px up, a panel the menu button opens below. | `sidebar`             |
| `ThemeSwitchComponent`    | A switch between the light and the dark theme.                                     | `theme-switch`        |
| `ClockComponent`          | The date and the time, kept current.                                               | `clock`               |

Copy the components, the templates, the controllers, the specs and the previews of all seven from the chapter's files. The text covers the decisions.

**The sidebar's breakpoint.** `xl` (1280 pixels) is the width from which the sidebar is always visible. Below it, the menu button in the header opens the sidebar as a panel over a backdrop. The controller marks the rest of the page `inert` while the panel is open, so focus stays inside it, and sends focus back to the button when the user closes it. A resize back to a wide window closes the panel quietly.

```js
// app/javascript/controllers/sidebar_controller.js (the start)
import { Controller } from "@hotwired/stimulus"

// Below the xl breakpoint (1280 px) the navigation is a panel the menu button opens
export default class extends Controller {
  // "page" is everything behind the panel (the header and the main content)
  static targets = ["panel", "backdrop", "button", "page"]

  open() {
    this.panelTarget.setAttribute("data-open", "")
    this.backdropTarget.setAttribute("data-open", "")
    this.buttonTarget.setAttribute("aria-expanded", "true")
    this.pageTargets.forEach((element) => {
      element.inert = true
    })
    this.panelTarget.querySelector("a, button").focus()
  }
  // ...
}
```

The sidebar takes its entries as data (`Group` and `Item` values with a label, a path and an icon) and marks the current one with `aria-current="page"`, so no module's links are written into the component. Chapter 4 supplies the real entries.

**The theme switch.** It is the button in the page header that toggles between the light and the dark theme. The header, the sidebar and the other parts that stay the same on every page are the application's _shell_: the frame around each page's content. This chapter builds its pieces, and chapter 4 assembles them into the layout.

The button is a `role="switch"`; the icon and the text carry the state, and `aria-checked` follows the page's color scheme. The controller applies the theme at once and saves it with a background `PATCH` to the URL the component receives. That URL does not exist yet; chapter 4 adds the preference it saves to, and wires the switch into the page shell.

**The clock.** The component draws the date and time once on the server, so it starts with the correct value, and its controller then follows the clock in the user's own zone and formats.

It is not a [live region](https://www.w3.org/TR/wai-aria-1.2/#aria-live) (an element whose changes a screen reader announces without the user moving focus to it; [MDN's guide](https://developer.mozilla.org/en-US/docs/Web/Accessibility/ARIA/ARIA_Live_Regions) explains it with examples), because announcing every minute would be useless and annoying.

The patterns of the date and time formats a user can choose live in one place, shared with the helper that chapter 4 adds:

```ruby
# app/models/core/date_time_patterns.rb
# The strftime patterns of the date and time formats a user can choose.
module Core::DateTimePatterns
  DATE = {"dmy" => "%d/%m/%Y", "mdy" => "%m/%d/%Y", "ymd" => "%Y-%m-%d"}.freeze
  TIME = {"24h" => "%H:%M", "12h" => "%-I:%M %p"}.freeze
end
```

The clock needs the abbreviated day names of each locale. Italian ones are not in Rails; the `rails-i18n` gem provides them:

```bash
bundle add rails-i18n --version "~> 8.1"
```

[rails-i18n](https://github.com/svenfuchs/rails-i18n) supplies those keys at runtime, so i18n-tasks, which reads only the application's files, reports them as missing. Tell it to ignore them in `config/i18n-tasks.yml`:

```yaml
# config/i18n-tasks.yml (uncomment and fill ignore_missing)
ignore_missing:
  - "date.{day_names,abbr_day_names}"
```

**The page's focus.** After a Turbo visit the focus stays on `<body>`. The `page-focus` controller, with the small `page_start.js` module, moves it to the new page's heading.

Copy both. Nothing uses them yet: chapter 4 puts `data-controller="page-focus"` on the layout.

**The translations.** Add the strings of this group, under `core: ui:`:

```yaml
# config/locales/core/en.yml (add under core: ui:)
header:
  menu: Menu
noscript:
  body: Home Office needs JavaScript. Turn it on in your browser settings and reload the page.
  title: JavaScript is required
sidebar:
  close: Close
  label: Main
skip_link: Skip to main content
theme_switch:
  label: Dark theme
```

Take the Italian text from [`it.yml`](../files/02-look-and-components/config/locales/core/it.yml), then run `bundle exec i18n-tasks normalize`.

Some of these components are hidden or fixed in place at rest, so their previews force them visible: the no-JavaScript notice takes `shown: true`, the live region `visible: true`, and the sidebar `open: true`. Those arguments exist only for previews. The sidebar's first example is blank in a frame narrower than 1280 pixels, Lookbook's default; `open_panel` shows the small-screen look at any width.

Optionally, run `bin/ci`. It passes.

Commit: `Add the page-level components`.

## 9. Check every preview in both themes

A component has to render every state, look right in both themes, pass axe, fit a phone and keep the conventions. Tests make each of these fail in `bin/ci` instead of in front of a user.

The application layout needs a request, a user and preferences that a preview does not have. Create a plain layout for the previews that has the stylesheet and the scripts, and the theme Lookbook asks for:

```erb
<%# app/views/layouts/component_preview.html.erb %>
<!DOCTYPE html>
<%# Lookbook's display option "theme" (config/environments/development.rb); without it the browser's own scheme applies %>
<html lang="<%= I18n.locale %>" <%= tag.attributes("data-theme": (params.dig(:lookbook, :display, :theme) if %w[light dark].include?(params.dig(:lookbook, :display, :theme)))) %>>
  <head>
    <title>Preview</title>
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <%= stylesheet_link_tag :app %>
    <%= javascript_importmap_tags %>
  </head>
  <body class="bg-base-100 text-base-content p-4">
    <%= yield %>
  </body>
</html>
```

Only `light` and `dark` are accepted; anything else is ignored. A test below checks that.

Register the layout, and add a theme switch to Lookbook's toolbar:

```ruby
# config/application.rb (inside the Application class, after the i18n settings)
# Previews (Lookbook, /rails/view_components) have no request, user or preferences for the shell
config.view_component.previews.default_layout = "component_preview"
```

```ruby
# config/environments/development.rb (inside configure)
# A theme switch in Lookbook's toolbar ("auto" follows the browser); the preview layout reads it
config.lookbook.preview_display_options = {theme: %w[auto light dark]}
```

**Tests of the conventions.** Copy these four from the chapter's files; each guards one rule:

| Test                                                                                                                         | What it enforces                                                                                                                                                                     |
| ---------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| [`test/integration/component_previews_test.rb`](../files/02-look-and-components/test/integration/component_previews_test.rb) | Every preview example renders on its own, in the preview layout (no shell), with the theme from the Lookbook option and none for an unknown value.                                   |
| [`test/components/preview_discovery_test.rb`](../files/02-look-and-components/test/components/preview_discovery_test.rb)     | Every example is a plain `def`, which Lookbook needs to find it.                                                                                                                     |
| [`test/javascript_conventions_test.rb`](../files/02-look-and-components/test/javascript_conventions_test.rb)                 | Every `data-controller` in a template or component has a controller file, and the generator's `hello` controller is gone. A typo in `data-controller` fails silently in the browser. |
| [`test/system/component_previews_test.rb`](../files/02-look-and-components/test/system/component_previews_test.rb)           | Every preview passes axe in both themes and fits a 320 pixel screen.                                                                                                                 |

The system test is the one that decides whether the theme colors are good enough:

```ruby
# test/system/component_previews_test.rb
require "application_system_test_case"

# The previews are the components' own pages: each one, in both themes, is checked by axe, and at 320 px
# by the layout assertions. A preview is a fragment, so the rules about whole pages (one main landmark,
# a level-one heading, content inside landmarks) are left to the system tests of real pages.
class ComponentPreviewsTest < ApplicationSystemTestCase
  PAGE_RULES = %w[region landmark-one-main page-has-heading-one].freeze

  def examples
    ViewComponent::Preview.all.flat_map { |preview| preview.examples.map { |example| "/rails/view_components/#{preview.preview_name}/#{example}" } }
  end

  %w[light dark].each do |theme|
    it "has no axe violations in any preview, in the #{theme} theme" do
      examples.each do |path|
        visit "#{path}?lookbook[display][theme]=#{theme}"
        assert_selector "body"
        result = Axe::Core.new(page).call(Axe::API::Run.new.skipping(*PAGE_RULES))
        assert result.passed?, "#{path} (#{theme}): #{result.failure_message}"
      end
    end
  end

  it "fits a 320 px screen in every preview" do
    page.current_window.resize_to(320, 900)
    examples.each do |path|
      visit path
      assert_selector "body"
      assert_fits_small_screen
    rescue Minitest::Assertion => error
      raise Minitest::Assertion, "#{path}: #{error.message}"
    end
  end
end
```

Fragments cannot satisfy the rules about whole pages, so the test skips three of them; the system tests of real pages, from chapter 3 on, check those.

The 320 pixel check uses a new helper module, `LayoutAssertions`, with two checks from the WCAG: no horizontal scroll at 320 pixels (success criterion 1.4.10, reflow) and no interactive element under 24 by 24 pixels (2.5.8).

Copy [`test/support/layout_assertions.rb`](../files/02-look-and-components/test/support/layout_assertions.rb) and include it in the system test base class, together with two changes to that class:

```ruby
# test/application_system_test_case.rb
class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  include AxeAssertions
  include LayoutAssertions

  # Headless Chrome has no pointer that can hover, which switches every hover: style off; say it has a mouse
  driven_by :selenium, using: :headless_chrome, screen_size: [1400, 1400] do |options|
    options.add_argument("--blink-settings=primaryHoverType=2,availableHoverTypes=2,primaryPointerType=4,availablePointerTypes=4")
  end

  # A test that resizes the window must not leave the next one narrow
  setup { page.current_window.resize_to(1400, 1400) }
end
```

This is the whole class. Compared with chapter 1, it adds `include LayoutAssertions`, a block on `driven_by` and the `setup` line.

The hover options make Chrome report a mouse, because Tailwind turns `hover:` styles off for devices that cannot hover.

`AxeAssertions` also changes: `assert_accessible` takes a `within:` selector, to check what is on top of the page while a modal is open (the page behind it is inert and dimmed, which axe would report as low contrast).

Copy [`test/support/axe_assertions.rb`](../files/02-look-and-components/test/support/axe_assertions.rb).

Run `bin/rails test:system`. If axe reports a contrast failure, adjust the color token of the theme named in the message and run it again.

Optionally, run `bin/ci`. It passes.

Commit: `Check every preview in both themes`.

## 10. Final checks

Run `bin/ci`, then do what the tests cannot:

- Open <http://localhost:3000/lookbook> and go through every component in the three theme settings (auto, light, dark).
- Press Tab in a few previews and check that the focus is visible, in both themes.
- Narrow the window to a phone's width and check that nothing scrolls sideways.

Lookbook previews have a "Notes" section, usually at the bottom, as a tab next to "Source". It's worth looking at them if present, especially when the component does not seem to behave correctly or is not showing.

They are easy to miss (or at least I always forget about them...), but they can save you a headache or two.

## Checkpoint

Where you are: [`files/02-look-and-components/`](../files/02-look-and-components/) holds the 99 files of this chapter, plus `REMOVED.md`, which lists `app/javascript/controllers/hello_controller.js`. `bin/ci` passes, and Lookbook shows eighteen components in two themes. The application's only page is still the placeholder.

Next: [Chapter 3](03-users-and-auth.md) adds users, sign-in and roles.
