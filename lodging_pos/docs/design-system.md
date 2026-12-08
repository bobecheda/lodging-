# Design system v2 — lodging_pos

The build spec for the v2 redesign. Decisions and their reasons live in
`docs/ui-redesign-brief.md`; designs in Figma file `CVc42Uc4UyoQr366bP3Bca`,
page "Redesign v2 — Nov 2026" (node 22:447).

**Status (12 Nov 2026): not built.** Until a part ships, `docs/design.md`
describes what is built. Each section below names the PR that builds it;
when that PR merges, this file becomes the truth for that part and the
matching section of design.md is marked superseded.

| PR | Branch | Builds |
|---|---|---|
| 1 | `story/ui-1-docs` | This file, `.ux-profile.md`, pointers |
| 2 | `story/ui-2-tokens` | Colours, type, motion tokens; Manrope 400 |
| 3 | `story/ui-3-shell` | Top bar, breakpoints, focused flows, phone Reports hidden |
| 4 | `story/ui-4-category-colours` | `bed_categories.colour`, swatch menu in Prices |
| 5 | `story/ui-5-bed-board` (+ `ui-5b-bed-board-fixes`) | Now strip, chips, room cards, v2 tiles; the fixes: Now strip as a summary, no board search, top bar labels never cut |
| 6 | `story/ui-6-check-in` | Check-in restyle, summary card, confirm line |
| 7a | `story/ui-7a-cash` | Cash takes over Shifts: hero, On shift, To review, History; `/shifts` redirects to `/cash` |
| 7b | `story/ui-7b-cash-flows` | The focused flows: Count drawer, Collect cash, Starting cash (co-signed), Close shift, Open shift |
| 8a | `story/ui-8a-receipts` | Receipts as a full-width table with keyset paging and Print per row; the side panel; `viewReceipts` (the owner sees receipts, never prints) |
| 8b | `story/ui-8b-void-on-receipt` | Void… on the receipt (the bed panel's Void stay came with PR 5); Voids and More ▾ removed; bed panel receipt rows; Today's link |
| 9 | `story/ui-9-owner-phone` | Phone Today (with Drawer should hold), Money, Beds, Prices, More |
| — | `story/ui-floating-nav` | The floating top bar (asked 28 Nov) |

PR 5 waits for the owner to confirm the quiet occupied tile and the
category colours. Screens not designed yet take the new tokens and shell
and keep their layout.

## Principles

The 14 principles in the brief are binding. The ones that most often
decide a build question:

- **Problems first**: what needs action, then totals, then detail.
- **Blind where it must be**: a receptionist never sees a cash total or a
  hero card. Every existing "receptionist never sees totals" test stays.
- **Hierarchy from size and space**: three weights (400, 500, 600), none
  above 600.
- **Fewer words**: no explanatory sentences on screen; no visible page
  title that only repeats the active tab (keep a semantic heading).
- **Redesign never removes function** (principle 14): anything a screen
  does today that a design doesn't show is kept and restyled, unless the
  brief lists it under Dropped.

## Colour (PR 2; categories PR 4)

`LodgingColors` keeps its existing tokens; each colour has one meaning.

| Token | Hex | Meaning |
|---|---|---|
| `marine` | `#0B2E59` | Brand and action: primary buttons, active tab and indicator, Ready border, hero card, links, focus ring |
| `marineTint` | `#EAF1FA` | Occupied bed (quiet), selected chip |
| `red` | `#D62839` | Overstay and urgent only |
| `butter` | `#F7E3A1` | Needs cleaning, warnings, count badges, offline |
| `green` (new) | `#1E7B4F` | Good: online, money up, count matched, saved |
| `greenTint` (new) | `#E6F4EC` | Background for good notes |
| `butterTint` (new) | `#FDF6DE` | Soft warning background (Figma `status/butter-tint`) |

**Retired:**
- `gold` `#C9962E` (M-Pesa on money bars). Money split bars use two shades of one hue: M-Pesa `marine`, cash `marineTint` with a marine outline. The phone's 14-day bars: today solid marine, earlier days `marineTint` with a marine outline (until PR 9 restyles Money).
- `navActive` (the sidebar's active row) went with the sidebar in PR 3. `navText` and `navMuted` stay for text on the marine gate panels; `syncOnline` for the phone's header.
- Brand colours stay for the wordmark only: `brandCream`, `brandGoldOnDark`, `brandGoldOnLight`.

**Never used:**
- cream on surfaces;
- red for count badges (the tabs' `CountBadge`, and beside a title one widget, `TitleCount` in `app/widgets/title_count.dart`: butter with butterText, for Cash's To review and Today's Needs you, phone and desk; Needs you was red until 8 Dec 2026);
- gradients;
- shadows on cards (menus may have a soft shadow, alpha ≤ 0.08).

**Category colours**: a palette key per category, stored on
`bed_categories.colour`, with a stripe colour (3:1 on white) and a label
text colour (4.5:1 on white). `test/app/theme/contrast_test.dart` checks
every pair.

| Key | Stripe | Label text | Seed category |
|---|---|---|---|
| `gold` | `#B8862B` | `#7A5A12` | VIP |
| `violet` | `#5B4B9A` | `#5B4B9A` | Deluxe |
| `teal` | `#1F7A86` | `#1F7A86` | Comfort |
| `slate` | `#6B7A90` | `#4A5568` | Normal |
| `plum` | `#8A3F7A` | `#8A3F7A` | spare (5th) |
| `bronze` | `#6E5B3E` | `#6E5B3E` | spare (6th) |

Category colour appears only on room cards (4 px stripe and the label) and
category charts. The label always stays: colour is never the only signal.

**Hero card:**
- At most one per screen: marine background, white money, light labels.
- Buttons on it: white primary, outlined secondary.
- Never on a receptionist screen.

**Trends:** `▲ 8% vs usual Wed` in green, `▼` in red-text. Always arrow plus number, never colour alone.

### Category colour data (PR 4)

- **Desk (schema v12):** `bed_categories.colour` text, not null, default `slate`, checked against the palette keys.
  - The migration fills it in by seed id: `SeedIds.vip` gold, `deluxe` violet, `comfort` teal, `normal` slate. Any other category gets slate.
  - It needs a migration test.
- **New category:** `addCategory` gives it the first unused key in palette order, or `slate` once all six are used.
- **Change:** the owner picks from a swatch menu on the category row in Prices (`editPrices`).
  - Written as `category.update` through `writeWithAudit` and the outbox; not cloud-first, since a colour needs no clash check.
- **Cloud:** a migration adds the column with the same check, plus a BEFORE INSERT/UPDATE trigger that keeps the old value or `slate` when the key is missing.
  - Why: `jsonb_populate_record` gives NULL for a missing key, and outbox rows queued before the desk upgraded have none. Same pattern as `20261110000100_cash_drawer_defaults.sql`.
  - pgTAP tests cover it.
- **Pull:** none. The desk is the only writer of the colour.
- **Phone:** adds `colour` to the columns it reads where categories are shown (PR 9).

## Type (PR 2)

Manrope (interface) and IBM Plex Mono (money, receipt numbers, codes).
Weights 400, 500 and 600 only. PR 2 adds `manrope-regular.ttf` (400) with
its source in `assets/fonts/README.md`. The 700 and 800 files are removed
in PR 3 from the app's Manrope family (done); they stay as plain assets for
the receipt PDF's headings. Minimum size 12.

| v2 style (`LodgingType`) | Size / weight | Replaces |
|---|---|---|
| `pageTitle` | 24/600 | `pageTitle` 24/800, `heroTitle` 36/800, `cardTitle` 28/800 (panel and card headings) |
| `sectionTitle` | 18/600 | `sectionTitle` 17/800 |
| `body` | 16/400 | `body` 14/500 |
| `bodyMedium` | 16/500 | `bodyStrong` 14/700 |
| `secondary` | 14/400 | `small` 13/500, `cardHeading` 13/800 caps (card headings, now sentence case, still muted) |
| `secondaryMedium` | 14/500 | `fieldLabel` 13/700, `button` 15/800, `nav` 14/600 |
| `meta` | 12/500 | `capsLabel` 11/800 caps, `smallStrong` 12/700 |
| `moneyHero` | mono 30/600 | `moneyHero` 30/600 |
| `money` | mono 18/600 | `moneyLarge` 22/600, `stepperValue` 22/600 |
| `moneySmall` | mono 14/500 | `mono` 13/500, `monoStrong` 14/600 |

`button` 15/800 and `nav` 14/600 are replaced by `secondaryMedium`
(14/500) on buttons and tabs:
- Buttons (`v2/Button`): 44 px tall, 16 px horizontal padding.
- Top tabs (`v2/Top tab`): 64 px tall, 12 px padding, 18 px icon, 8 px gap
  between icon and label.

**The wordmark is a logo, not UI text.** Pirata One and IM Fell English SC
stay exempt from the three-weight rule and the type scale; their sizes
stay in `wordmark_style.dart`.

**Removed names:** `heroTitle`, `cardTitle`, `bodyStrong`, `small`,
`smallStrong`, `fieldLabel`, `cardHeading`, `capsLabel`, `button`, `nav`,
`mono`, `monoStrong`, `moneyLarge`, `stepperValue`.

**Policy tests (PR 2):** no `FontWeight` above w600 anywhere in `lib/`
except the receipt PDF (`receipt_print_style.dart`); the scale itself has
nothing below 12 and no letter-spacing (`test/app/theme/type_scale_test.dart`).
Caps headings and status labels become sentence case ("Needs your
attention", "Ready", "Waiting for owner approval"). Receipt marks stay in
capitals, as on paper: RECEIPT, REFUND, VOID, COPY.

## Motion (PR 2 tokens; used from PR 3)

`LodgingMotion` (`lib/app/theme/lodging_motion.dart`), read with
`LodgingMotion.of(context)`. Its tokens don't vary by theme, so it is two
constants (`standard`, `instant`) picked by reduced motion, not a
`ThemeExtension`.

| Moment | Animation | Tokens |
|---|---|---|
| Tab change | Indicator slides; content out, new content fades in and rises 8 px | indicator 200 ms ease-out; out 120 ms ease-in; in 180 ms ease-out |
| Open a flow (check-in, drawer count, a decision) | Fade + 16 px slide in the direction of travel; back reverses | 250 ms ease-out / 200 ms ease-in |
| Menu (Setup ▾, 768 menu) | Fade + 4 px drop | open 150 ms ease-out, close 120 ms ease-in |
| Bed panel (dialog) | Slides in from the right; scrim fades | 220 ms ease-out; scrim 150 ms |
| Counts and badges | Cross-fade | 150 ms |
| A banner appearing, a decided review card leaving (PR 7) | Fade (`fade`) | 150 ms |
| A History row expanding inline (PR 7) | Size (`expand`); other rows move only by its height | 200 ms ease-out |

**Rules:**
- Only opacity and transform animate.
- The top bar never moves.
- Input is never blocked.
- No bounce, and money never counts up.
- Esc closes menus and panels and returns focus to the control that opened them.

**Reduced motion:**
- When `MediaQuery.disableAnimationsOf(context)` is true, `LodgingMotion.of` returns zero durations and no offsets: changes are instant, opacity only.
- PR 3 checks on the desk PC that Windows' "Show animations" reaches Flutter. If it doesn't, a desk setting (`settingDefaults`) turns motion off.

**How (PR 3):**
- `DeskShell` stays a `ShellRoute`, so the top bar keeps its state.
- Routes inside it use `pageBuilder: CustomTransitionPage`, with one page type for tabs and one for flows. Each route is marked tab or flow, so the slide goes the right way.
- The indicator is an `AnimatedPositioned` over the measured tab.
- Menus are an `OverlayPortal` with fade and slide transitions.
- The bed panel keeps `showBedPanel`'s dialog, with its own transition.
- Counts use `AnimatedSwitcher`.

## Layout and responsive (PR 3)

Breakpoints come from one pure function, unit-tested at 767, 768, 1279 and 1280:

| Width | Name | Desk |
|---|---|---|
| < 768 | narrow | Room grid 2 columns, Now strip stacked |
| 768–1279 | medium | Room grid 4 (landscape) or 3 (portrait); Now strip side by side from 1024, stacked below |
| ≥ 1280 | wide | Room grid 6; Now strip side by side; content capped at 1280 px and centred, top bar full width |

**Never:**
- horizontal page scroll (wide tables scroll inside their card);
- text below 12;
- targets below 44 px (36 px for compact table actions and chips).

**Tests:**
- `screen_layout_test.dart` runs every screen at 1366×768, 1024×768 and 768×1024 (`deskSizes`), with the real fonts and a pixel ratio of 1. Bed board column counts per width come with PR 5.
- The narrow layout (below 768, not drawn) isn't tested yet.

**Tokens (built in PR 3):** `Sizes.topBar` 64, `tabIndicator` 3, `tabIcon` 18, `avatar` 36, `menuWidth` 240, `menuIcon` 20, `drawerWidth` 304, `drawerRow` 48, `focusRing` 2 and `focusGap` 2, `contentMax` 1280; `Radii.tab` 8; `WordmarkSize.topBar` 22 (the sidebar's 30 is gone, with `Sizes.sidebarWidth`). The category stripe (4 px) comes with PR 5.

## Desk navigation (built in PR 3)

Code: `lib/app/shell/` (`desk_shell.dart` with its parts `top_bar.dart`, `shell_menus.dart`, `nav_drawer.dart`; the pure rules in `shell_layout.dart`).

**The top bar:**
- Floating (story/ui-floating-nav): 12 px clear of the window's top and sides (`Sizes.topBarMargin`), 64 px tall, marine-tint (`marineTint`, since story/ui-bars-tint), radius 16 (`Radii.floatingBar`), a 1 px `fieldBorder` line all round and a soft shadow (`LodgingShadows.floatingBar`: ink 6%, 16 blur, 4 down); 8 px inside its border (`Sizes.topBarInset`), the wordmark 8 px further in. The page starts under it. It never moves; pages change under it.
- Tabs 8 px apart (`tabSpacing`); 16 px either side of the divider before the user. With these, a role's tabs need no more room than before the bar floated, so they fold into the drawer at the same widths as before.
- Left: the UB40 wordmark (`LodgingWordmark`, Pirata One, the lodging name from settings, name only) in marine, about 22 px tall, with the role subtitle under it in `meta`, muted: "Front desk", "Supervisor" or "Owner". The wordmark is a logo, exempt from the type rules.
- Tabs (Figma `v2/Top tab`): 44 px pills, radius 8, centred in the bar; 12 px padding, an 18 px Lucide icon, 8 px gaps, the label in `secondaryMedium`, then a butter count badge and, for a menu tab, a 16 px chevron.
  - Default: ink-soft text and icon, see-through over the bar. Active: a solid marine 44 px pill (radius 8) behind the tab, white text and icon; the pill slides between tabs (`shell.indicator`, `tabIndicator`: 200 ms ease-out, instant with reduced motion). No underline.
  - Hover (mouse only, inactive tabs): a white pill, ink text.
  - Keyboard focus on the active pill: a 2 px white ring against it inside the marine ring (`FocusRing(onMarine:)`), so the focus still shows.
- Right, in order:
  - the backup pill (butter, only when the main backup failed or is overdue; a supervisor's tap opens Prices & settings);
  - the sync status (below);
  - a divider;
  - the user button: initials avatar (marine-tint for a receptionist, butter for the supervisor, marine with white initials for the owner), the name and "Shift since 07:02" or the role;
  - Lock (44 px, a white chip, a marine lock).
  - The status pills, the user button and Lock all sit on white chips ("Online" too); a warning keeps its butter, a problem its red tint; count badges stay butter.

**Sync status** (`syncBarText` in `core/sync/sync_status_text.dart`), all opening the Cloud sync panel:

| State | Look |
|---|---|
| Online | Green dot, "Online" |
| Syncing (online, changes still waiting) | Muted dot, "Syncing · 3", counting down |
| Uploading | Muted dot, "Uploading 3,400 of 12,880" |
| Offline | Butter pill, "Offline · 3 waiting" |
| Sync not set up, Not connected, Owner sign-in needed, N records not in the cloud, PC clock 12 min slow | Butter pill |
| Sync problem | Red-tint pill, red text: the one urgent sync state |

The full sentence ("Online · synced 2 min ago") stays in the drawer and the Cloud sync panel.

**The user menu:** clicking the avatar and name opens a menu in the Setup ▾ style with Close shift (only with this user's own shift open) and Change my password (the owner). A supervisor without a shift of their own has nothing to open.

**Menus** (Setup ▾, More ▾, the user menu; `showShellMenu`): a 240 px white card, 1 px line border, soft shadow (alpha 0.08), 44 px rows with 20 px icons, the hovered row marine-tint, the current page's row marine-tint with marine text. They drop 4 px as they fade in (150 ms) and fade out (120 ms). Escape or a tap outside closes them; focus goes back to the tab.

**Collapsing:** no tab label and no role line under the wordmark is ever cut or ellipsized. Widths are measured with the real text scale (`MediaQuery.textScaler`, so Windows text scaling counts) and rounded up to whole pixels; every text style sets letter spacing 0, so what is drawn is what was measured (a null spacing took Material's 0.1–0.5 px a letter and cut labels, 25 Nov). When space runs short the user's name hides first; then the tabs collapse into a menu button left of the wordmark (`barLayout`), the name staying hidden; the avatar, the status and Lock stay.

**The drawer** (`showNavDrawer`): 304 px from the left, full height, white, a 1 px line on its right and a soft shadow, over the 35% ink scrim.
- Head (`shell.drawer.head`): marine-tint with a `fieldBorder` line under it, like the bar; the wordmark and role, and Close (X, 44 px, a white chip).
- Rows: 48 px, a 20 px icon and `bodyMedium`, radius 8; the active row solid marine with white text and icon (since story/ui-bars-tint); badges at the right. A menu card's (Setup ▾, the user menu) active row stays marine-tint, the cards white.
- Groups (Setup, the temporary More) are plain sections: a `meta` label, then their pages.
- Foot (above a 1 px line): the full sync sentence, the avatar, name and shift or role, the user menu's rows, then a full-width "Lock screen".
- It slides in (220 ms) and out (200 ms) as the scrim fades (150 ms). It closes on X, the scrim, Escape or choosing a page; focus stays inside while it's open and returns to the menu button.

**Groups:** rarely used pages sit under a tab with a menu (`NavGroup`). Future pages (reports, expenses, stock) join a group once a role passes about 6 tabs. **More ▾** held Shifts and Voids for the supervisor and the owner; it went in PR 8b, once Cash took over Shifts (PR 7a) and voiding moved onto the receipt.

**Focused flows** (close shift, sign-in, change password, first run) have no navigation and sit outside the shell (`FocusedFlow`). Close shift has its own way back: "Back to beds", or "Back to Cash" when closing someone else's shift.

**Keyboard focus:** a 2 px marine ring, 2 px outside the control (`FocusRing`), shown only for the keyboard. In PR 3 it is on the tabs, Lock, the user and menu buttons, the menus and drawer rows, the status pills, `AppButton` and `SegmentedChoice`; each screen's own controls get it when the screen is restyled.

**Motion between pages** (`deskPage` in `lib/app/page_transitions.dart`): a tab's page fades out, then the new one fades in rising 8 px; a flow (check-in, a drawer count, a refund decision) slides 16 px in from the right and back. Side panels (`showSidePanel`) slide in from the right over the scrim.

**Reduce motion:** Windows' "Show animations" doesn't reach Flutter, so the supervisor has a "Reduce motion" switch in Prices & settings (`reduce_motion`, stored on this desk PC; settings are never pulled). On, the app runs as if the system asked for reduced motion: everything switches at once.

**Icons:** Lucide (`lucide_icons_flutter` 4.0.1, MIT; the font is ISC), bundled and offline.

**Permissions** still drive every item (`NavItem.permissions`, `Routes.permissions`). Tabs, menu rows and drawer rows keep the `nav.<route>` keys; tests use `tapNav` and `tapUserMenu`.

| Role | Desk tabs (home first) | Built in |
|---|---|---|
| Receptionist | Beds, Receipts, Guests, Refunds | PR 3 |
| Supervisor | Beds, Receipts, Guests, Refunds, Cash, Setup ▾ (Rooms & beds, Prices & settings, Staff) | PR 3; More ▾ goes in PR 8 |
| Owner | Today, Cash, Receipts (view and void, no printing), Prices, Staff; Receipts (view and void; no printing) comes in PR 8 | PR 3; Receipts in PR 8 |

**Removed as destinations:**
- Shifts, merged into Cash (PR 7). Cash takes its open shifts with Close, its needs-review rows and its voided-after-close marks.
- Voids, now actions: Void stay in the bed panel (PR 5, the supervisor) and Void on the receipt view (PR 8). The Voids screen goes in PR 8.
- The phone's Reports placeholder, hidden until AD-9 (PR 3).

Until AD-11, Cash's "Review" opens the existing approve/reject box.

## Components

- **Bed tiles** (PR 5):
  - Ready: white with a 1.5 px marine border.
  - Occupied: marine-tint with a field border (quiet).
  - Overstay: red.
  - To clean: butter with a dashed butter border.
  - As built: one line, 44 px tall (a hit target): "Ready"; the guest's surname and the paid-until weekday ("Otieno · Thu"), or the time when it's today ("Kamau · 11:30"); "Kamau · 2 h" past checkout; "To clean", or "To clean · Mary" once someone has it. Screen readers hear the full name and paid-until.
- **Room card** (PR 5): white, with a 4 px category stripe along the top, the room number, and the category label in its text colour. A room whose beds are in two categories gets a stripe in two halves and both labels.
- **Now strip** (PR 5, fixed 25 Nov; brief "Bed board — fixes after the first build"): a summary, never a list.
  - Overstay and To clean cards, each with a 28 px tinted icon circle (red or butter), the title and the count; a card shows only when its count is above 0, and with both at 0 the strip is gone.
  - Overstay: up to 3 rows, oldest first, 44 px and tappable (the bed panel, where Extend and Check out are): "A9 A · Bobe" left, how long right in red text ("2 h" under a day, then "32 days"). No buttons on the rows. More than 3: the title line reads "Overstay 11 · Show all", and "Show all" (a 44 px target) turns on the Overstay chip; no "+ N more" row.
  - To clean: 36 px butter chips that hug their text, 8 px apart, wrapping, at most 2 lines; when they don't fit, the last is "+ 6 more", which turns on the To clean chip. A chip opens that bed's cleaning panel.
  - Side by side, the same height, in a window 1024 wide or more; stacked below. The room grid's first row is always on the first screen (layout tests with 26 overstays and 26 beds to clean, at text scale 1, 1.25 and 1.5).
  - "Due out" is dropped.
- **Menus**: white card, 1 px line border, soft shadow (alpha ≤ 0.08), 44 px rows, hovered row marine-tint.
- **Buttons**: Primary (marine), Secondary (white, field border), Danger, per `v2/Button`. On the marine hero only (Cash): Inverse (white fill, marine text) and Inverse outline (white outline and text) (`AppButton.inverse`, `AppButton.inverseOutline`).
- **Fields and filter chips**: per `v2/Field` and `v2/Filter chip` (`FilterPill`, `lib/app/widgets/filter_pill.dart`: the bed board's filters and Cash's History).
- **Icons**: per `v2/Icon/*`. They are 24 px line icons.

## Screens (each built in its PR)

| Screen | Figma frame | Notes |
|---|---|---|
| Bed board (PR 5) | Desk · Bed board — top nav (receptionist), — 1024 wide, — 768 wide | See below |
| Check-in (PR 6) | Desk · Check-in (full), Check-in · variants | See below |
| Close shift, Open shift, the count flows (PR 7b) | Desk · Close shift — count / — second count | See below |
| Cash (PR 7a) | Desk · Cash — top nav (supervisor), …, Setup open | See below |
| Receipts (PR 8) | Desk · Receipts (receptionist) | See below |
| Owner Today, phone (PR 9) | Phone · Owner Today | See below |

**Bed board:**
- Date and time; New check-in. (The "Guest or receipt" search, its receipt results and "/" were dropped on 25 Nov: guests on Guests, receipts on Receipts.)
- Now strip, filter chips with counts (All, Ready, Occupied, Overstay, To clean) and a last chip "Category ▾" whose menu narrows the board to one category, the room grid (6 columns at 1366, 4 at 1024, 3 at 768).
- The Now strip as described under Components.
- A Ready tile goes straight to check-in (no Ready panel); the check-in's bed shows "Cleaned 08:15 · Mary" when it was cleaned through the desk.
- Shortcuts: N for new check-in (not while a field has the cursor), Esc to close.

**Bed panel (PR 5, Figma "Bed panel · states"):**
- The 440 px side panel with a head (bed "106 A", category and price in the category's colour, status badge, Close), a scrolling body and the actions at the foot.
- Occupied: the guest (masked phone), checked in, paid until, nights, receipts (number, method, amount); Extend stay and Check out; "Void this stay" for the supervisor (`voidRecords`).
- Check out: early (nights paid and used, the refund card, "Check out and request KES …") or on time; Back.
- Extend: nights with the new checkout, the check-in price, Cash or M-Pesa, a confirm line, "Extend and print receipt". During an overstay the panel opens here with the red banner ("2 h past 10:00 · paid to Wed 11 Nov"), and the second button charges the nights started and checks out with the same payment.
- To clean (the cleaning panel): the butter banner with the last checkout, the housekeeper, Assign cleaning and Mark clean (already cleaned: both at once); once assigned, Mark clean and Reassign.
- Void stay: the Story A rules as built (`void_rules.dart`, `VoidsRepository.voidStay`): the receipts it voids, the other bed's stay when one payment paid both (even once that payment was voided: either bed's panel voids both, brief 3 Dec), the bed after ("To clean"), a reason; the rule that stops it (e.g. you checked the guest in yourself) shows instead of the button.

**Check-in (PR 6, Figma "Desk · Check-in (full)" and "Check-in · variants"; as built):**
- A form card (Bed, Guest, Nights, Payment) and a 360 px summary card. The frame's state fits 1366×768 without scrolling; longer states scroll inside the form card while the summary stays put. Side by side from about 860 px of content; narrower (768), the summary sits under the form.
- Bed: the chosen bed as a row with a 1.5 px marine border, a letter box, "104 A" and "Comfort · KES 600 a night · cleaned 08:15 · Mary" in the category's colour, and Change. With no bed yet: "Choose a bed" and Choose. Change opens the bed chooser (`showShellCard`, the menu card style): "Ready beds · 6", Ready and clean beds only (BR-5) by category, dearest first, each an 80×44 mono chip, the chosen one solid marine; "Only Ready and clean beds are listed."
- Whole room: a switch under the bed row for 2-bed rooms, off at the start, disabled with the reason ("· 104 B has a guest"). On: "107 A + 107 B · KES 500 a night each", or "KES 700 + KES 600 a night" at two prices; the summary says "2 beds × 2 nights × KES 500 · one receipt", or one line per bed ending "· one receipt". Two stays, one payment (BR-4).
- Guest: one search box (phone or ID number, as you type). Matches list with masked phones and IDs, then "New guest with this phone" (families share phones). The chosen guest: a marine-tint row with a check, the name, the **full** phone (to confirm with the guest), the masked ID, "3 stays", and "Not this guest". No match: "No guest with this phone or ID — new guest", then Phone and Full name side by side (Phone filled when the search was a phone, ID number when it was an ID), "ID (optional)" National ID / Passport / Alien ID (none chosen until tapped) and ID number. The shared-phone notice as before. A registered ID: "This National ID is already registered to Grace Wanjiru · 0722 ••• 310." with "Use this guest". The new guest is registered by the check-in's own save.
- Nights: the stepper (typable, 1–30) and "Out Fri 13 Nov, 10:00".
- Payment: Cash / M-Pesa, 48 px, none chosen at the start; the chosen one solid marine with white text. "M-Pesa code" only for M-Pesa.
- Summary: Total (Money hero), the price lines, the confirm line (grey and naming the first thing missing: "Choose a bed", "Find or add the guest", "Add the new guest’s name and phone", "Choose Cash or M-Pesa"; then "M-Pesa · KES 1,200 · out Fri 10:00"), any refusal, "Save and print receipt" (off until all is chosen), Cancel.
- No open shift of your own: a centred card instead of the form: butter clock circle, "Open your shift first", "Check-ins and payments need an open shift.", Open shift (with `openShift`; returns to the same bed) and Back to beds.
- After saving (not redesigned): "Checked in" with the receipt and Print, Back to bed board, Check in another guest. No print dialog opens by itself.
- Gone: the step pills, the "← Bed board" link (Cancel), the check-in / check-out-by box, "The bed becomes Occupied only after this is saved.", "Still to choose: …" (now the grey confirm line), the M-Pesa helper text.

**Cash (PR 7a, brief "Cash (PR 7)"; as built):**
- No page title or explanation line. At 1280 and wider: a 400 px column (the hero, then On shift) and the rest (To review, then History). Narrower: To review, the hero, On shift, History in one column. The page scrolls as one.
- Hero (marine): "Drawer should hold" and the amount (Money hero), "Last check · Mon 23 Nov 14:10 · Mary" and "Last collection · Mon 23 Nov · KES 18,000 taken" when there are any; Count drawer (Inverse) and Collect cash (Inverse outline) for those with the permission; the buttons sit beside the amount from 900 px of card, else under it. Before the first count: "Not counted yet" and only "Count the starting cash", which opens its focused flow (PR 7b).
- On shift: avatar, name, "since Wed 18 Nov 08:00", Float · Cash taken · M-Pesa (Money small); "Close this shift" for `closeOtherShifts` on someone else's shift (never the owner, never your own); "No shift open" when none.
- To review (only when there is one): the title with a butter count, then one card per undecided close or count, oldest first, with a 4 px butter left edge: the head ("Shift close · Akinyi", "Drawer check · Mary, Akinyi present", "Collection · …") and when; Expected, Counted, First count and the gap in red text; "2 voided after close · now Short KES 700"; the reason; "closed by Mary". Approve and Reject (the "Reject this?" dialog: a reason, at most 200 characters, "The owner sees it."). Someone who can't decide gets one Meta line instead ("You’re named in this — someone else decides." · "A supervisor is named in this — the owner decides." · "The owner decides the owner’s own counts."). A connected desk that is offline disables both and says "Needs internet"; a desk without the cloud decides locally. A refusal (decided on the phone first, say) shows in red on the card, which is read again. A decided card fades out.
- History: chips All · Shift closes · Checks · Collections · Needs review (starting cash and openings under All only; a break under Needs review too). Rows at least 56 px: a 32 px icon circle (red tint for a break or a missed close), the title, "date · who" with the flags (butter "Needs review" until decided, "Matched on recount", "Approved by Mary" or red "Rejected by Mary: …"), the result on the right (green "Exact", red "Short KES 200", "KES 18,000 taken", or a red "Break" pill). Tapping a row with detail expands it inline (tap again or Esc collapses): starting cash (counted by, present); a break (float and what the drawer should hold); a close (Expected, Counted, First count → recount, M-Pesa, Cash taken, Reason, Closed by, Voided after close); a check (present, counted, expected, first count, reason); a collection (present, counted, expected, gap, left in the drawer). 30 rows, then "Show older" adds 30 (keyset on the chain's order, `domain/cash_page.dart`). "Nothing yet. The chain starts with the starting cash." when empty; "Nothing yet." when a chip has nothing; "The drawer couldn’t be loaded." with Try again.
- Shifts is gone: `/shifts` redirects to `/cash`; More ▾ holds Voids only.

**The focused flows (PR 7b, brief "Cash (PR 7)", decisions 5, 6, 9; as built):** no navigation; one centred 480 px card (`CashFlowFrame`) with the title (Page title) and, for close shift, "Akinyi · since Tue 24 Nov 07:58" (Meta). Banners (butter) fade in over 150 ms; buttons are 44 px; every step fits 768 wide at text scale 1.5.
- **Count drawer, Collect cash, Starting cash** (`/cash/count?kind=check|collect|start`). "Back to Cash" sits top left, and Esc goes back, only on "Who is here" and Done; from the count on, both are gone and the only way out is to finish. If the flow is left anyway (auto-lock, a crash, a sign-out) after a miss, the next count resumes at the recount or the reason.
  1. Who is here: the person on shift (avatar and name, fixed) or "Who is at the desk" (active receptionists and supervisors, not the counter; for the starting cash, active receptionists only, and the step is skipped when there are none). "{first}'s password" with a show toggle, "They type it themselves.", "Confirm {first} is here". Errors: "That password isn’t right." · "The person present can’t be the counter." · "Choose who is at the desk." · "{first} is on shift: {first} confirms."; a later refusal comes back here with "{first} needs to confirm again." The starting cash's help ("Count all the cash in the drawer on the day, before the first shift. Every float follows from it.") is Meta in its first step.
  2. Count: "Cash counted" (large mono, KES prefix), "Submit the count". A miss: "Doesn’t match. Count all the cash again." and "Submit the recount"; a second miss: "Still doesn’t match. Say why." with the Reason ("At most 200 characters" and a live `12/200`), then Continue. The starting cash is one count with no recount; once counted, "The starting cash is already counted."
  3. Collection: "Cash taken away" ("No more than you counted"), "Save the collection".
  4. Done: a green check circle and "Counted" or "Collected"; "Back to Cash"; a collection also "Show the week’s figures".
- **Close shift** (`/close-shift`): "Count all the cash in the drawer." · Cash counted · Submit the count · "A closed shift can’t be reopened." · Back to beds (Back to Cash for someone else's). Recount: "Doesn’t match. Count all the cash again. Your first count is kept." Reason: "Still doesn’t match. Say why, then close." with the Reason helper and counter, then Close shift. Done: "Shift closed", "Your count is recorded." or "Your count and reason are recorded for review."; the receptionist sees no figures and signs out; the supervisor also sees Expected, Counted, the recount line, Variance (green Exact, red Short/Over) and M-Pesa taken, then Sign out (own) or Back to Cash.
- **Open shift** (`/shift`, the gate's top bar over the same card): today's date and time; "Open your shift" with the avatar and name and Open shift (Back when sent from check-in); no starting cash: "The starting cash isn’t counted yet. Ask the supervisor." or, for the supervisor, "Count the starting cash first." and Count the starting cash; resume: "Welcome back, {first}", "Open since Tue 24 Nov 07:58", Continue my shift; another shift open: the butter "{first}’s shift must be closed first" with "Since …", then "Close {first}’s shift" (supervisor) or "Ask {first} or the supervisor." and Sign out.

**Receipts (PR 8a, brief "Receipts and voids (PR 8)"; as built):**
- No page title. "Find by receipt number or phone" (the number anywhere, the phone from the start; never a name) above a full-width table: Receipt (with a red "Void" tag inline after the number), Guest (with the masked phone under the name, as before the redesign), Bed, Method, Amount (muted when voided), Time, Print. Below 1024 wide, Method and Time move to the line under the guest. No totals.
- Newest first by (time, kind, row id), never by the receipt number, which is only unique per device (`domain/receipt_list.dart`); 30 rows, then "Show older" (keyset, so a new receipt never pushes a shown row off); a search pages the same way and starts again at the first page.
- Print prints straight from the row: "Print" until the first print or save, then "Print copy"; the column is hidden without `printReceipts` (the owner).
- A row opens the receipt in the 440 px side panel (`ReceiptSidePanel`) with Print and Save PDF for `printReceipts`; `/receipts?receipt=<id>` opens it too.

**Void on the receipt (PR 8b; as built):**
- Under the receipt in the side panel, at its foot (below the receipt itself, away from Print, like the bed panel's "Void this stay"; `ReceiptPanel.below`), "Void…" (Danger) for `voidRecords` only; anyone else sees no control and no line. A REFUND receipt shows instead "Refund payouts can't be voided here. Write the correction in the corrections book." A receipt with nothing left to void (its payment and its stay already voided) shows nothing.
- The dialog first shows "This payment" and "The whole stay", each with its help ("Money that was never taken…", "A wrong guest, bed or method…") or the reason it can't be voided (a refund, your own record, already voided), which can't be chosen. When only one is possible it opens straight on it; when none is, only the reasons and Cancel.
- Then "Void this payment?" or "Void this stay?": what it voids, which beds become available, the advice to void the stay for a wrong method, "It can't be undone. The owner sees it with your reason.", Reason ("At most 200 characters" and a live counter), Back (or Cancel) and "Void payment" / "Void stay". It writes through the same repository methods as the bed panel's "Void this stay".
- The receipt's VOID box then says which: "Payment voided Wed 14 Oct 2026, 22:06 by Grace Supervisor: Duplicate" or "Stay voided …", the same in the PDF.
- The bed panel's receipt rows are 44 px buttons (focus ring, chevron): one opens its receipt in place of the panel, with "Back to the bed"; Back or Esc returns, with the focus on the row again.
- The owner's Today row "Guest in bed, payment voided" opens that voided receipt.
- In the Receipts table a refund payout's row wears a "Refund" tag (the neutral badge) and a voided row a "Void" tag (danger): sentence case, 12 px meta text, inline after the number, in words, not colour alone. The receipt's own stamp stays VOID (paper capitals). Refund amounts read "−KES 1,400" (U+2212 before KES, `formatKes`), here, on receipts, in the bed panel and on Money.
- "The whole stay" on a receipt that paid two beds voids both stays, even after its payment was voided, and says so: "Voids Room 8 · Beds A and B. Both become available and need cleaning."
- Every side panel (bed, receipt, refunds, cleaning, rooms, sync) is the same slide-over: the window's right edge, the full height under the top bar, the scrim over the whole page. The shell's Navigator fills everything under the top bar; each page is framed (`Sizes.contentMax`, padding) by `PageFrame` inside `deskPage`.
- The Voids page and More ▾ are gone; `/voids` redirects to `/receipts`. Each role's tabs fit at 1366 (or fold into the drawer) at text scale 1 and 1.5. The user's name also hides when, at a large text size, it and the line under it are taller than the 44 px user button (`barLayout(nameFitsHeight:)`).
- Empty: "No receipts yet. Each check-in issues one." / "No receipt matches. Search by receipt number or phone."
- Money fields have no "0" placeholder (brief, left over from PR 7b).

**Owner Today (phone):**
- Order: Needs you, Collected today (marine hero), Beds now, Drawer should hold, This month.
- Drawer should hold is new: computed on the phone with the desk's drawer rules, with a test that it matches the desk.
- Then Money, Beds, Prices and More, restyled.

As built in PR 9a (4 Dec 2026):
- The cards are shared (`today_cards.dart`), so the desk owner's Today changes too: Needs you and Collected today side by side, then Beds now and Drawer should hold, then This month across.
- Trend arrows: a ▲ (green) or ▼ (redText) triangle the height of the line's text, before the number, never a small grey caret; on the marine hero the light tints (greenTint, redTint) for contrast. No change, no arrow. The words still say it for screen readers ("Up 8% vs last Thursday").
- Collected today: marine card, "Collected today" in marineTint, the amount in white (Money hero); the split bar on marine: cash a marine fill with a marineTint outline, M-Pesa marineTint.
- Beds now: Occupied marineTint (marine text), Overstay red (white text), To clean butter (butterText), Ready white with a marine border. A count of 0 is calm: white, inkSoft, a line border.
- Drawer should hold: the amount (or "Not counted yet" before the starting cash) and "Last count Tue 14:10 · Mary" ("today 09:15" for today, the weekday under 6 days old, else the date). The rule is the desk's `expectedNow`, by shift (`drawerHold` in `shifts/domain/drawer.dart`); `parity_test.dart` checks the phone, the desk's card and the desk's own figure agree.
- Needs you: Lucide icons in the tiles; a chevron only where the row opens something (a refund, a price request). "Shift short" and "Review rejected" have none until PR 9c (Cash on the phone).
- Phone header: white with a line under it; the wordmark (no word) and the date; one meta line, "Updated 4 min ago" (offline: left out; Today's butter note "No internet. Showing what was loaded at 09:30." says it once), and the desk's state with a dot (green online, grey offline, red with redText for "Desk · sync problem").
- Bottom bar: Lucide icons (house, banknote, bed, tag, ellipsis), labels always shown, 44 px targets.
- Wider than a phone (web): the app sits in a centred 480 px column (`Sizes.phoneMax`).
- States, every phone screen (`owner_states.dart`): loading shows nothing for 300 ms, then grey blocks shaped like the cards, never a spinner; a failed load says "<Screen> couldn’t be loaded." (with "No internet." when offline) and Try again, never the error text; figures already loaded stay when offline, under "No internet. Showing what was loaded at 09:30." on butter. No automatic retry (`ownerNoRetry`).
- Sign in: the two explanatory lines are gone; a session the cloud ended comes back to Sign in with "You were signed out. Sign in again."; signing out yourself says nothing.

As built in PR 9c (4 Dec 2026):
- More: one white card of lines, Cash (wallet), Audit trail (history), Staff (users), Change password (key-round), each a Lucide icon in marine, the title and a chevron, no subtitles; then "Signed in as" (Owner · the lodging, the email, the desk's last sync) and Sign out.
- Under More, every page has "‹ More" (Lucide arrow-left) above its title, and the phone's shared states (`ownerMorePageOf`).
- Cash on the phone: the desk's Cash in one column, sharing its widgets (`cash_cards.dart`). To review first (Approve and Reject; offline both disabled with "Needs internet" under them; a blocker line instead where the owner may not decide), then the marine "Drawer should hold" with the last check and collection and **no buttons** (counting is done at the desk), On shift (who, since when, Float, Cash taken, M-Pesa, or "No shift open"), then History (chips, rows that expand, 30 then "Show older"). A refusal stays on its card ("Already decided by Grace · …"); a pull shows the real decision.
- A decision made on the phone reads "Approved by Amina · on the phone" in History, on the phone and on the desk.
- Today's "Shift short" and "Cash review rejected" have chevrons now and open Cash with that entry expanded and scrolled into view.
- Audit trail and Staff: white cards with a line border; the audit filters are filter pills.

As built in PR 10a (5 Dec 2026):
- More: Reports is the first line (Lucide chart-column).
- Reports: "‹ More", the month picker (a white card: calendar icon, "December 2026 (to date)", chevron-down; a bottom sheet of months, newest first, a check on the one shown), then the Monthly summary: the marine net card (net, the change line, Received, Refunds paid, "KES N voided, not counted"), Cash and M-Pesa (the segment bar, KES and %), Occupancy (%, bed-nights let of available, the points line), By category (nights, average a night, value) and Counts (check-ins, beds let, extensions, refunds and voids as "n · KES", overstays). The change lines and segment bar are Today's (`ChangeLine`, `SegmentBar`). The phone's shared states and offline note.

As built in PR 10b (7 Dec 2026):
- Reports is one scroll with three section titles (screen-reader headers): Monthly summary, Cash & staff, Occupancy & beds. No tabs: a segmented control would not fit 360 px at text ×1.5.
- Cash & staff: a Staff card with a line per person (name, then "6 shifts · 3 needed review · short KES 400 · over KES 200", red when there are problems; a chevron) that opens to their counts (matched first time, on recount, needed review with "approved · rejected · waiting" under the label, total short, total over, voids made, refunds requested) and their shifts (date, expected and counted, the result, red when rejected or waiting); then a Drawer card (checks and how many matched, each collection with taken and left, the starting cash, its date under the label). A figure is a short number on the right, capped at half the row; words go on a line under the label.
- Occupancy & beds: Occupancy by day (a bar a day, marine-tint, today solid marine, first day and "Today" under it, the chart said in words to a screen reader; busiest and quietest weekday), Occupancy by category (nights, %), Stays (checked in, average length), Overstays (count, total, longest with its bed) and Beds (most let, least let; 0 nights in red).

As built in PR 10c (7 Dec 2026):
- Reports: "Download PDF" (secondary button, Lucide file-down, full width) under the month picker; while the PDF is made it shows the button's spinner; a failure says "The PDF couldn’t be made. Try again." in red text under it.
- The PDF (A4, 40 pt margins): the receipt's wordmark on the left, "Monthly report", the month and the Generated line on the right, a black rule; then each report's title and its cards (a grey title over a hairline, label left in Manrope, figure right in IBM Plex Mono, words under the label in muted grey). The day chart is grey bars with today in black. A foot line: Generated … · Page n of m.

As built in story/ui-bars-tint (7 Dec 2026; brief "Bars in light blue"):
- Phone top bar: marine-tint with a 1 px `fieldBorder` line at the bottom; the wordmark and the date (`body`) in marine; the freshness and the desk (with its dot) in two white pills (`meta`, ink-soft). Offline the freshness pill goes (Today's butter note says it, as before).
- Phone bottom bar: marine-tint with a 1 px `fieldBorder` line at the top; inactive tabs ink-soft; the active one a solid marine pill 52×28 (`Sizes.phoneTabPill`, radius 14) behind a white icon, its label marine 600. The pill moves with the tab-change motion (`tabIndicator`, instant with reduced motion). Each tab is a button, the active one selected, at least 44 px.
- The page (#F4F7FB) and the white cards are unchanged, so bar, page and card are three steps.
- Desk: the floating bar, tabs, chips and drawer as above.

Not designed yet:
- refunds, guests, setup screens and the owner's desk Today beyond the shared cards (PR 9a);
- phone Money, Beds and Prices;
- the 768 menu drawer;
- the bar's offline, hover and focus states.

## Dropped (do not build)

- The "Due out by 10:00" card and its rule. Occupied tiles still show the guest and paid-until.
- The receptionist's monthly takings PDF (FD-12): it breaks the blind count.
- The Cash page title and its explanation line ("The drawer's running ledger…"), 29 Nov 2026; the chain is explained in training.
- The Shifts page and More ▾ → Shifts: Cash took over (PR 7a), 29 Nov 2026.
- The Receipts page title and the footer "Newest first. Showing up to 50." (PR 8a), 1 Dec 2026.
- The Voids page (`/voids`), its title and explanation line, and More ▾ altogether (PR 8b), 3 Dec 2026.
- The phone's More → Shifts (Cash took over), More's subtitles, the Audit trail's "The latest 200 entries…" and Staff's "Adding staff… are done at the desk." (PR 9c), 4 Dec 2026.