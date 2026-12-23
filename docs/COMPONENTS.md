# CNC components

Run `tools/cnc dev` from the repository root and open **Components** in Workbench.
Filter the list, select an example, and try the preview with the keyboard and mouse.
The theme switch applies to the whole gallery. Reset example restores the current
sample while keeping the search and theme. Back to records returns to the million-row demo.

The [catalogue](../apps/workbench/examples.odin) covers 66 entries from the
[shadcn/ui component index](https://ui.shadcn.com/docs/components) and 14 additional
examples for CNC. Each snippet is extracted from the compiled example. Its local
variables and handlers live in `sample_view` and [gallery.odin](../apps/workbench/gallery.odin).
The CLI embeds the library in new projects. Gallery code stays in Workbench.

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

## Verify

```sh
odin build apps/workbench -collection:cnc=packages -define:CNC_DEV=true -out:build/gallery
python3 tools/verify_gallery.py
python3 tools/verify_gallery.py --compare tools/gallery-macos-arm64.json
build/cnc test --native
```

The script renders each example in both themes and exercises input, filtering
and modal dismissal. The optional baseline compares exact PNG hashes, including
the local SDL and font rasterizer output. Compare on a matching machine. Use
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
| Sidebar | `sidebar` | Navigate between workspaces. |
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
