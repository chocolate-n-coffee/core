# CNC components

Run `tools/cnc dev` from the repository root and open **Components** in Workbench.
Filter the list, select an example, and try the preview with the keyboard and mouse.
The theme switch applies to the whole gallery. Reset example restores the current
sample while keeping the search and theme. Back to records returns to the million-row demo.

The [catalogue](../apps/workbench/examples.odin) covers 66 entries from the
[shadcn/ui component index](https://ui.shadcn.com/docs/components) and 15 additional
examples for CNC. Each snippet is extracted from the compiled example. Its local
variables and handlers live in `sample_view` and [gallery.odin](../apps/workbench/gallery.odin).
The CLI embeds the library in new projects. Gallery code stays in Workbench.

## Floating controls

Wrap a group with `app.glass(ctx, child, radius=16)` to opt into native
Liquid Glass on macOS 26+. Other backends, offscreen previews and Reduce
Transparency use the root background or the theme's elevated color. Only
the root surface changes. Keep messages and code on their own surfaces.

Run `cnc add blocks` before importing blocks in generated projects.
Import `"cnc:blocks/floating"` to use `floating.sidebar`, `floating.toolbar`
and `floating.composer`. See **Components → Glass** for a stacked layout
with a scrolling thread. The caller owns selection, draft and send actions.

## Components and blocks

Import `cnc:components` for widgets without a desktop host. The same constructors
remain available through `cnc:cnc_app`. Use `app.sidebar` for a custom navigation
list with built-in resize, collapse and scrolling.

Blocks combine components for a specific task. For a searchable navigation list,
import `"cnc:blocks/sidebars"` and pass the full list and current search text.

```odin
navigation := sidebars.searchable(ctx, items, query, on_search,
    search_key=901, list_key=500, placeholder="Find component")
```

The block filters labels case-insensitively and shows the result count. The caller
owns the query and selection. Supply `details` in the original item order and an
optional `leading` widget above the search field. See the [Workbench gallery](../apps/workbench/gallery.odin)
for a complete example.

## Build a view

Import `app "cnc:cnc_app"`. A view returns one widget. Constructors receive the build
context and emit the same message type as the rest of the view. Keep editable values
and selection in your actor snapshot. Give dynamic controls stable keys.

```odin
Message :: enum { Toggle, Save }
Snapshot :: struct { pinned: bool }

view :: proc(s: Snapshot, ctx: ^app.Build_Context(Message)) -> app.Widget(Message) {
    return app.column(ctx, {
        app.titlebar(ctx, "Project", {app.button(ctx, "Save", .Save, variant = .Primary)}),
        app.toggle(ctx, "Pinned", s.pinned, .Toggle, key = 42),
        app.chart(ctx, {3, 7, -1, 8}, .Line, description = "Weekly changes"),
    }, gap = ctx.theme.space.md, align = .Stretch)
}
```

Use [widgets.odin](../packages/cnc_app/widgets.odin) for the public names and the
linked implementation files for signatures. The view allocator lasts through the
frame. Copy changed text into application storage before returning from the update.
Retained children must use the supplied build context. Include content, state and
animation revisions in their dependencies.

## Behaviour and limits

- [Primitives](../packages/application/primitives.odin) use the current theme.
  Start with `theme.LIGHT` or `theme.DARK` and adjust `components` for icon,
  avatar, popup, sheet, dialog and property-label sizes in logical units.
  Avatars display initials. Direction reverses row order and alignment for RTL.
  Bidirectional paragraph layout is outside this control. OTP is one editable
  field accepting 1–32 ASCII digits, including paste and replacement.
- [Panels](../packages/application/panels.odin) use controlled open and selection
  state. Pass an actionable trigger to hover cards. Their content is informational.
  For interactive content use a popover. Sheet and drawer share modal focus,
  Escape and outside-click dismissal. Drag a tab onto another tab in its bar
  to request a reorder. The app applies the indices to its own list.
- Use `Application.panel` for one detached window. The dock and detach buttons
  send app messages. The host owns the window. For custom chrome, call
  `app.set_drag_region(host, rect)` with the non-interactive portion of the titlebar,
  update the rectangle on resize and pass an empty rectangle to clear it.
  Standard window controls remain the host's responsibility.
- Call `app.native_select(host, choices, selected)` from a UI-thread effect with
  unique titles. The macOS popup returns the chosen index or -1 if unavailable.
  Use `select_control` for an in-canvas dropdown. `app.file_picker` opens an
  asynchronous system dialog. Its callback borrows paths until it returns.
  Preview replay intentionally skips both native effects.
- [Data table](../packages/application/visuals.odin) uses a case-insensitive substring
  filter, lexicographic sort, stable ties and zero-based paging. Set `sort = true`
  to enable sorting. A zero page size shows all matches. `query_rows` also returns
  the count before paging. Keep column and row slices alive through layout.
  Filtering and sorting scan the source. Use `virtual_table` directly for large,
  already indexed datasets.
- Charts draw a single signed series in bars, lines or a filled area. Supply a
  description for semantic inspection. For motion drive `progress` from
  `app.transition`. A spinner reads the frame clock and respects reduced motion.
  Use the application animation callback while it is visible.
- [Editors](../packages/application/editors.odin) share the text field's editing
  engine. Code highlighting is line-based and recognises common keywords, numbers,
  strings and line comments. The rich text editor pairs editable source with a
  preview of headings, lists, quotes and indented code. It supports a Markdown
  subset. Inline WYSIWYG editing and language-specific parsers remain future work.
- [Messages](../packages/application/messages.odin) expose application actions for
  attachments, answers and trace detail. Set `follow = true` to pin a message
  scroller to the end. Clear it to allow reading older messages. For long histories
  use a virtual list. Questionnaire submission requires a selection in each question.

## Sidebar

Pass [sidebar](../packages/application/sidebar.odin) as the navigation slot to
let the scaffold manage its width and toolbar. A sidebar inside a card or
custom layout remains an inline menu. The enclosing layout owns its size.

```odin
nav := app.sidebar(ctx, "WORKSPACES", choices[:])
return app.scaffold(ctx, body, navigation = nav, presets = false)
```

The default is 240 pt expanded and 56 pt collapsed. The panel icon and
Command-B hide or restore the previous mode. Drag the divider to resize,
double-click to reset, or focus it and press Left, Right or Home. A narrow
window opens navigation as a drawer. Escape dismisses it. The 144 ms
transition respects Reduce Motion. The desktop samples the upcoming refresh
so the first frame already shows movement. Width, mode and the last list offset
belong to the window session. The application supplies the selected entry.

Pass `options = {width = 260, collapsed_width = 60, resizable = false}` to
customize the defaults. Set `collapsible = false` to disable the rail. An
optional `header` can contain search and navigation controls. Each entry may
have a matching `Sidebar_Detail` with an icon, compact icon, group heading,
badge and indentation depth. Include child entries only while their parent
is expanded. Compact buttons retain the full accessible label and tooltip.

The Workbench benchmark cycles collapse, hide, show and expand five times
and reports layout and paint time after the first cycle. On an unlocked Mac,
the [presentation probe](../benchmarks/interaction/README.md#sidebar-presentation)
also measures synthetic input through Metal presentation. OS input delivery
is outside the measurement.

```sh
python3 packages/platform/macos/build.py test apps/workbench -define:CNC_SIDEBAR_BENCH=true -define:ODIN_TEST_INLINE=true -o:speed -out:build/sidebar-bench
```

## Verify

```sh
python3 packages/platform/macos/build.py build apps/workbench -define:CNC_DEV=true -out:build/gallery
python3 tools/verify_gallery.py
python3 tools/verify_gallery.py --compare tools/gallery-macos-arm64.json
build/cnc test --native
```

The script renders each example in both themes and exercises input, filtering
and modal dismissal. The optional baseline compares exact PNG hashes, including
the local canvas and font rasterizer output. Compare on a matching machine. Use
`--record build/candidate.json` to inspect changes before updating the baseline.
For a single image run `build/gallery --preview click=Components "click=Find component" "type=Chart" click=Chart screenshot`
and inspect `build/preview.png`. Native tests render each entry and a detached
panel. They do not automate the OS file and selection dialogs.

## Example index

| Workbench | Public API | Try it |
| --- | --- | --- |
| Button | `button` | Try the primary and outline variants, then disable the action. |
| Accordion | `accordion` | Expand a section to read its content. |
| Alert | `alert` | Switch between success and error feedback. |
| Alert Dialog | `alert_dialog` | Confirm or cancel an operation. Escape cancels. |
| Aspect Ratio | `aspect_ratio` | The frame follows its available width at 16:9 or 4:3. |
| Attachment | `attachment` | Open a file or remove the attachment. |
| Avatar | `avatar` | Initials are drawn at the current display scale. |
| Badge | `badge` | Display a compact status label. |
| Breadcrumb | `breadcrumb` | Navigate back to a parent folder. |
| Bubble | `bubble` | Change the alignment of an incoming or outgoing bubble. |
| Button Group | `button_group` | Group related actions horizontally or vertically. |
| Calendar | `calendar` | Navigate months and select a day. |
| Card | `card` | Compose a heading, body and action. |
| Carousel | `carousel` | Use the previous and next controls to switch slides. |
| Chart | `chart` | Compare signed values in bars, lines and filled areas. |
| Checkbox | `checkbox` | Click or press space to toggle. |
| Code Block | `code_block` | Syntax colours follow the active theme. |
| Collapsible | `collapsible` | Show and hide supporting information. |
| Combobox | `combobox` | Open the list and filter by typing a team name. |
| Command | `search_commands` | Search and choose a command in a modal. |
| Context Menu | `context_menu` | Right-click the trigger or activate it from the keyboard. |
| Data Table | `data_table` | Filter the rows or click Name to sort. |
| Date Picker | `date_picker` | Choose a date in the calendar popup. |
| Dialog | `dialog` | Open a modal and dismiss it with Escape. |
| Direction | `direction` | Change the order of a horizontal group between LTR and RTL. |
| Drawer | `drawer` | Open a bottom panel and dismiss it outside the panel. |
| Dropdown Menu | `dropdown_menu` | Select an action from the menu. |
| Empty | `empty_state` | Invite the user to create their first item. |
| Field | `field` | Toggle the validation message with State B. |
| Glass | `glass` | Float controls over scrolling content. |
| Hover Card | `hover_card` | Hover or focus the trigger for a preview. |
| Input | `text_field` | Enter text. Undo and redo use the platform shortcuts. |
| Input Group | `input_group` | Compose an editable field with leading and trailing actions. |
| Input OTP | `input_otp` | Type or paste up to six digits. |
| Item | `item` | Combine an avatar, description and action. |
| Kbd | `kbd` | Show the keyboard shortcut next to a command. |
| Label | `label` | Use the second state to mark a required field. |
| Marker | `marker` | Separate activity by date. |
| Menubar | `menubar` | Open the workspace menu to switch accounts. |
| Message | `message` | Display the sender, message and time. |
| Message Scroller | `message_scroller` | State B follows the latest message. State A allows manual scrolling. |
| Native Select | `native_select` | Choose an option in the macOS system popup. Requires a native window. |
| Navigation Menu | `navigation_menu` | Select a workspace from a horizontal menu. |
| Pagination | `pagination` | Move between two pages. |
| Popover | `popover` | Show a panel anchored below the trigger. |
| Progress | `progress` | Switch between partial and complete progress. |
| Questionnaire | `questionnaire` | Choose a plan and submit the form. |
| Radio Group | `radio_group` | Use arrow keys to select an option. |
| Resizable | `split_pane` | Drag the divider or adjust it with the keyboard. |
| Scroll Area | `scroll_view` | Scroll the clipped list. |
| Select | `select_control` | Choose the active workspace. |
| Separator | `separator` | Divide neighbouring content. |
| Sheet | `sheet` | Open a side panel. State B changes the edge. |
| Sidebar | `sidebar` | Collapse, hide, resize and navigate grouped items. |
| Skeleton | `skeleton` | Show placeholders while loading. |
| Slider | `slider` | Drag or use the arrow keys to adjust the value. |
| Spinner | `spinner` | Animation honours the reduced motion preference. |
| Switch | `switch_control` | Change the notification preference. |
| Table | `table` | Use Name to sort the rows. |
| Tabs | `tabs` | Select an active tab with the mouse or keyboard. |
| Textarea | `textarea` | Edit multiple lines of text. |
| Toast | `toast` | Show a temporary notice and dismiss it. |
| Toggle | `toggle` | Switch a button between active and inactive. |
| Toggle Group | `toggle_group` | Choose one of two related actions. |
| Tooltip | `tooltip` | Hover the action for a hint. |
| Trace | `trace` | Expand a step to inspect the result. |
| Typography | `typography` | Compare the theme type scale. |
| Icons | `icon` | Vector symbols use the Canvas API and inherit theme colours. |
| Titlebar | `titlebar` | Custom title row with window actions supplied by the app. |
| Toolbar | `toolbar` | Group frequently used actions. |
| Status Bar | `status_bar` | Show document and cursor status. |
| Inspector | `inspector` | Group related properties. |
| Dock Panel | `dock_panel` | Detach the Workbench inspector into a separate window. |
| Tree View | `tree` | Expand a folder to reveal its children. |
| Tab Bar | `tab_bar` | Drag a tab onto its neighbour to reorder or detach the selected tab. |
| Color Picker | `color_picker` | Choose a theme colour. |
| File Picker | `file_picker` | Choose a file through the platform dialog. |
| Rich Text Editor | `rich_text_editor` | Edit Markdown on the left and preview the result on the right. |
| Code Editor | `code_editor` | Edit Odin code with a line gutter and syntax highlighting. |
| Property Grid | `property_grid` | Edit the document title and visibility. |
| Virtual Data Grid | `virtual_table` | Only visible rows are built. Scroll to inspect more records. |

## Compact controls

### Compact button and menu item

Set `picker.icons = {leading=app.Icon.Settings, trailing=app.Icon.Down, size=14, gap=5}` on a button, or set the same `icons` field on a menu `Choice`. The single actionable widget owns its label, key and accessible name. Switch `picker.icons.icon_only` on to show just the leading glyph (or the trailing one if alone). Use `app.sized(picker, core.fixed(156), core.fixed(29))` for a stable target. The trailing glyph gets space before the label truncates. Custom child widgets replace default content. Keep them decorative.

For Button, Menu_Item and Tab, `widget.foreground` overrides even selected and disabled ink. Omit it to inherit state colors. Borders, fills and adjacent controls still use the theme.

### Compact icons

Use `app.Icon_Asset` with a positive integer `side`, a row-major square slice of straight RGBA8 `theme.Color` pixels and an optional `retina` slice at twice the side length. Keep the buffers alive through painting. Pass a pointer to `app.asset_icon(ctx, &mark, 20)` or assign it to either icon slot. The renderer uses the larger source above 1×, falling back to the base source when omitted. Logical size stays fixed. With `mask=true`, source alpha multiplies the tint alpha. Otherwise original color and transparency survive disabled states. The canvas backend maps fractional coordinates to device pixels once. Do not round origins or multiply dimensions by display scale.

### Compact typography

Set `tokens.styles[.Message] = {size=13, weight=400, line_height=20, face=.UI}` and apply `app.styled(widget, .Message)` inside that theme. Text, buttons, menu items and fields share the same roles. Other slots are Navigation, Metadata, Heading and Code. Use `.Mono` for code. The line box is at least the natural font height. Zero size inherits the existing widget or theme size. Weights below 600 resolve to regular and higher values to bold. macOS uses the system bold and monospace faces. Web uses CSS font matching, including synthesized bold. SDL falls back to the bundled regular face for unavailable variants.

### Compact textarea

Use `app.textarea(ctx, value, change, "Notes", key=42, min_rows=1, max_rows=7)` in a column with `box.justify = .End` and available vertical space. Keep the key stable. Editor metrics, available width, soft breaks and trailing newlines determine height. Beyond the limit the caret scrolls inside the field. A maximum below the minimum becomes the minimum. Omit `min_rows` for the original three-row layout, or set a fixed box height to bypass intrinsic sizing.

## Workspace stories

Run the same seven examples from the repository root with Odin on PATH.

```sh
python3 packages/platform/macos/build.py run apps/storybook/workspace -out:build/workspace
python3 packages/platform/web/build.py apps/storybook/workspace build/stories
python3 -m http.server 8080 --bind 127.0.0.1 --directory build/stories
```

Open http://127.0.0.1:8080 in a browser. Each window owns its presentation state. Keep handles alive across frames, including the frame that removes a row. Use stable, nonzero keys. Keep mutable controls outside immutable retained subtrees. Read revisions from the next view or attach an `on_change` callback. Callbacks run after measurement and should enqueue work without starting another layout.

### Workspace feed and scroll anchors

Attach a persistent `app.Scroll_Handle` to `scroll_view.scroll_handle`. Its `metrics` report vertical offset, inner viewport height and remaining distance in logical points. Set `preserve_anchor=true` for a column of keyed rows. The first visible keyed descendant keeps its position through prepend and reflow. If it disappears the offset is clamped. Use unique keys for anchor rows and leave their wrapper unkeyed. The handle targets mounted items.

Enable `stick_to_end` to start at the bottom and follow appends until the reader scrolls up. Keep the unconditional `follow_end` off in this mode. Use `app.jump_scroll(&feed, .Start)`, `.End` or `app.jump_scroll(&feed, .Item, key)` before the next frame. The Feed story supports manual appends, a timed stream, prepend and resume.

### Workspace focus

Attach `root.focus_handle = &focus` and call `app.request_focus(&focus, key)` in the action that opens a dialog or reveals an editor. The next layout resolves Pending to Focused or Unavailable. Only enabled, visible controls in the current scope qualify. Use a unique key within that scope. Read `focus.key` or observe `focus.on_change`. Key zero indicates no keyed focus. Each dialog restores its trigger on dismissal and falls back to the first available control when the trigger disappears.

### Workspace surfaces and panels

Set `tokens.panel` for cards or call `app.panel(child, theme.Panel_Style{fill=p.surface, radius=16, clip=true})` on a container. A local style replaces the theme style. Set `border` and `border_width` together, or `shadow` and `elevation` together. Zero widths and elevation remove decoration. Existing unstyled cards retain their defaults. The shadow takes no layout or hit-test space. Native canvas approximates blur with four translucent rounded fills. DOM uses CSS blur. A canvas layer cannot draw outside its backing store. Rounded clipping on portable canvases uses device-pixel bands near corners, so custom paint callbacks should be side-effect free.

### Workspace rows

Bind `row.row_interaction` to an `app.Row_Interaction` per stable row key. Combine `hovered`, `focus_within` and application menu state to decide whether to reveal actions. Make the main button keyboard reachable and let a click or tap pin the actions. The Rows example also clears stale hover when recycling or scrolling a row away.

Keep each handle at a stable address across reordering and filtering. Release it only after the first frame without the row has completed, when the session has cleared hover and focus. For cached rows, invalidate any tile retaining the handle before releasing it. Change the tile revision on reorder, filtering, expansion, selection, label or action changes. Allocate retained strings in the row builder's context or keep them alive for the entire cache lifetime.

### Workspace motion

Keep one `app.Transition` for each property. Call `app.retarget(&width, ctx.clock, target, 240)` during layout and return `width.running` from the application animation callback. The first target initializes immediately. Later changes sample the old curve at the current time before reversing. A repeated target leaves timing alone. Reduced motion and zero duration settle immediately.

### Workspace commands

Pass a separate `app.Selection` to each `app.suggestions` or `app.command_palette`. Filter the choices before building the view. Disabled choices and zero keys are skipped. Up and Down wrap, Enter activates one choice, and Escape sends the dismiss message. Preserve the same field slot when hiding the inline list so the draft and focus survive. During IME composition the editor owns the keys.

For a custom layout, use `parts := app.suggestion_parts(ctx, field, choices, &selection, dismiss)`. Place `parts.field` and `parts.results` in the same frame. Both share selection and keyboard handling. The existing `app.suggestions` arranges them vertically.

### Workspace split panes

Pass `options=app.Split_Options{min_left=200, min_right=160, max_right=440, mode=mode}` to `app.split_pane`. Zero maxima are unbounded. The default divider takes up to nine points. If minimums exceed the remaining space, both shrink proportionally. If both maxima fit with space left over, the unused strip stays at the end. Use Collapse_Left, Collapse_Right, Maximize_Left or Maximize_Right to hide one side. Keep the last ratio in the model and return to Normal to restore it at the current width. Only user resizing emits a new ratio.

Set `options.divider = app.Divider_Style{hit_width=12, thickness=1, normal=p.border, hover=p.ink, dragging=p.focus}` to keep a thin rule easy to grab. A custom `paint` callback replaces the whole divider drawing and receives `data`. Layout and keyboard resizing remain built in.

### Custom sidebar content

Pass `app.sidebar_container(ctx, content, header=search, footer=account, compact=rail, options=options)` as scaffold navigation. The middle widget fills the remaining height. Supply a scroll view or virtual list there for long content. The scaffold handles resizing, animation, reduced motion and narrow drawers. Omitting the compact widget disables collapse. Hiding the sidebar remains available.

### Web integration

Set `widget.integration_id = "tools-panel"` to select a DOM widget with `[data-cnc-id="tools-panel"]` in development and production. Choose a unique, stable value independent of the label. Keep using widget keys for framework identity. Wrapped text with an explicit line height supports DOM selection. Use `app.on_surface(widget, .Native)` inside a canvas parent to request a DOM element. Canvas-only drawing has no per-item DOM selector.
