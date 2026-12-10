# Database schema — lodging_pos

Local database: SQLite via drift (front desk). Cloud mirror: PostgreSQL on Supabase (sprint 2).

## Versions

**Schema v1 is frozen as of 16 Oct 2026** (snapshot: `drift_schemas/app_database/drift_schema_v1.json`). Every schema change is a numbered drift migration with a migration test; an applied migration is never edited. New NOT NULL columns get a default or a backfill in their migration step, and setting keys added later are inserted at their default after the upgrade. Column names must not clash with drift Table members (e.g. no `table_name`), or drift's generated migration code won't compile.

| Version | Date | Change |
|---|---|---|
| v1 | 16 Oct 2026 | First frozen schema |
| v2 | 17 Oct 2026 (FD-4) | `stay_charges.category_id` and `category_name`: the bed's category at check-in, kept with the price. Existing charges are filled from their stay's bed by rebuilding the table (an UPDATE would trip the charge triggers); the rebuild is local, not audited or queued |
| v5 | 19 Oct 2026 (FD-11) | `shifts.first_count`, `close_note` (≤ 200) and `closed_by`; shifts already closed get `first_count = counted_cash` and `closed_by = user_id`; trigger `shifts_closed_final` refuses any change to a closed shift |
| v9 | 23 Oct 2026 (sync-1) | New local-only `sync_state` (key, value): connected, the first upload's progress per table, the last push and its problem. Nothing else changes; the cloud mirror is `supabase/migrations` (see `docs/sync.md`) |
| v8 | 22 Oct 2026 (price requests) | New `price_requests` (desk) and `price_decisions` (owner) with their triggers: one open request per category, fixed terms, withdrawn once and never once decided, decisions final; both start empty |
| v7 | 22 Oct 2026 (AD-7) | `refunds.payout_phone`: the phone an M-Pesa payout went to, `CHECK ((method IS 'paybill') = (payout_phone IS NOT NULL))`; a payout made before v7 gets its guest's phone; trigger `refunds_paid_once` also guards it |
| v6 | 21 Oct 2026 (roles) | `users.role` CHECK becomes `owner` \| `supervisor` \| `receptionist`; the rebuild copies `admin` users as `supervisor` (no UPDATE, timestamps unchanged). Old audit rows keep `"role":"admin"`; sync (sprint 2) must read an unsent outbox payload's `admin` as `supervisor` |
| v4 | 19 Oct 2026 (FD-9) | `housekeeping_tasks.cancelled_at` and `cancelled_by` (empty for existing tasks); the one-open-task index leaves out cancelled tasks; a task can't be both completed and cancelled |
| v3 | 18 Oct 2026 (FD-6) | `stays.room_number` and `bed_label`, as let; existing stays filled from their bed and room by rebuilding the table |
| v13 | 9 Dec 2026 (story/desk-db-guards-4) | A catch-up sorts out what clashes with work not sent from the desk. `payments.first_receipt_number`, `refunds.first_receipt_number` (nullable: the number a receipt was first printed with when the cloud had given it to another payment); `shifts.after_restore` (default 0: a shift left open beside the one taking money; `shifts_one_open_per_device` now covers only `after_restore = 0`); `beds.restore_warning` (nullable: a bed let here and in the cloud, until someone checks it). `refunds_paid_once` lets a paid refund's number change once, only with `first_receipt_number` set to the old one. Nothing filled in; `updated_at` unchanged. Cloud: `20261209000000_restore_clashes.sql` (same columns and index; `desk_cloud_state` names the shift taking money first) |
| v12 | 24 Nov 2026 (v2 PR 4) | `bed_categories.colour`: a palette key (`gold` \| `violet` \| `teal` \| `slate` \| `plum` \| `bronze`, CHECK), default `slate`. The seeded categories are filled by id (VIP gold, Deluxe violet, Comfort teal, Normal slate) by rebuilding the table, `updated_at` unchanged; any other category is slate. Cloud: `20261124000000_category_colours.sql` (same check and backfill, plus a BEFORE trigger that keeps the colour, or slate, for rows from a desk not yet on v12) |

**How an upgrade runs** (`AppDatabase._upgrade`):

1. The file is copied to `lodging_pos.sqlite.v<old>.bak` with `VACUUM INTO` (release builds too). The newest two copies are kept; older ones are deleted.
2. Foreign keys are switched off (a step may rebuild a table others point to), then in **one transaction**: the generated steps, `PRAGMA foreign_key_check` over the whole file, and the new `user_version`. If the check reports anything, the migration fails and is undone; the file stays at its old version.
3. On every open: WAL journal with `synchronous = FULL` (each commit is on disk before it returns, so a power cut can't lose a committed payment), and foreign keys on.
4. The startup check then compares the file with what this build creates. It compares each table, index and trigger's SQL with whitespace collapsed, `"` quotes stripped and no space next to `(`, `)` or `,` (a rebuilt table is spelt slightly differently from a fresh one). If that ever causes trouble again, compare `PRAGMA table_info` / `index_list` / `foreign_key_list` instead.

## Common rules

- Every synced table has: `id` TEXT (UUID v4, primary key), `created_at`, `updated_at`, `device_id` TEXT. The one exception is `settings`, whose primary key is `key` (see below).
- `id` defaults to a new UUID. `created_at`, `updated_at` and `device_id` are stamped by `writeWithAudit` (on update: `updated_at` and `device_id`, never `created_at`). Their drift client defaults throw, so a row inserted any other way fails (the seed passes them explicitly).
- Database triggers (`triggers.drift`) back this up: an UPDATE of a synced table that leaves `updated_at` unchanged is aborted, `stays`, `payments`, `stay_charges`, `refunds`, `refund_decisions`, `price_requests`, `price_decisions` and `voids` rows cannot be deleted, and `audit_log`, `refund_decisions` and `price_decisions` cannot be updated. Triggers also enforce the refund lifecycle, M-Pesa codes across tables (see `refunds`) and the price request rules (see `price_requests`).
- All timestamps are UTC. All money columns are INTEGER whole KES.
- `outbox`, `receipt_counter` and `device` are local only and never synced. `audit_log` is append-only.
- Ownership for sync: the **desk** owns operational tables (including `refunds`, `price_requests` and, since AD-7, `voids`: written only on the desk, by the owner or a supervisor, through `writeWithAudit`, and pushed), the **admin side** owns setup tables, `refund_decisions`, `price_decisions`, `expenses` and `inventory_items` (the supervisor's and the owner's records). Each row has a single writer. In sprint 1 the admin signs in on the desk PC, so admin-owned rows (e.g. a refund decision) are written there too; sync (sprint 2) must push them from the desk as well as from the phone.
- Payment and refund methods are `cash` | `paybill` everywhere; screens and reports label `paybill` as "M-Pesa".

## Relationships

```
bed_categories 1──* beds *──1 rooms
                    beds 1──* stays *──1 guests
                   stays 1──* stay_charges *──1 payments *──1 shifts *──1 users
                   stays 1──0..1 refunds 1──0..1 refund_decisions
          bed_categories 1──* price_requests 1──0..1 price_decisions
                 refunds *──0..1 shifts   (the shift that paid it out)
                   voids ──► payments | stays | refunds
                    beds 1──* housekeeping_tasks *──1 housekeepers
         inventory_items 1──* inventory_movements
```

## Setup tables (supervisor owns)

### users
| Column | Type | Notes |
|---|---|---|
| full_name | TEXT | required |
| username | TEXT | UNIQUE; stored trimmed and lowercase (CHECK `username = lower(trim(username))`), so uniqueness is case-insensitive |
| password_hash | TEXT | bcrypt |
| role | TEXT | `owner` \| `supervisor` \| `receptionist` (v6; `admin` before). What each may do is only in the permission map |
| is_active | BOOL | disabled users cannot log in |
| must_change_password | BOOL | set on create and reset |

### settings
| Column | Type | Notes |
|---|---|---|
| key | TEXT | primary key |
| value | TEXT | |
| updated_by | TEXT → users | null for seeded values |
| created_at | DATETIME | |
| updated_at | DATETIME | |
| device_id | TEXT | |

The one exception to the `id` rule: `key` is the primary key and sync upserts by `key`.

Seed keys: `lodging_name` = `""` (filled by the first-run setup screen), `checkout_time` = `10:00` (`HH:MM`, Nairobi; range 06:00–14:00), `grace_minutes` = `60` (0–180; a change applies at once to every guest, since overstay is derived), `receipt_prefix` = `R` (1–4 letters, stored uppercase), `idle_lock_minutes` = `10` (1–60; a stored value outside that falls back to 10), `backup_second_folder` = `""` (the optional second folder each daily backup is also copied to, e.g. a USB drive; a path on the desk PC, set on the Backups card; sprint 2 sync must keep it on the device). `lodging_name` is required, at most 60 characters. AD-3 edits them; each changed key is one `settings.update` audit row with its old and new value. There is no early-arrival cut-off: every arrival checks out at `checkout_time` on the next calendar day. Defaults come from one map in code (`settingDefaults`); the settings reader falls back to it for any key missing from the database.

### bed_categories
| Column | Type | Notes |
|---|---|---|
| name | TEXT | UNIQUE ignoring case (`COLLATE NOCASE`); stored trimmed, 1–30 characters (CHECK) |
| price_per_night | INT | whole KES 1–100,000 (CHECK) |
| sort_order | INT | new categories go last |
| is_active | BOOL | a closed category can't be chosen for a bed |
| colour | TEXT | v12: palette key for room cards and charts, default `slate` (CHECK). A new category takes the first key no category has yet, then `slate`; the owner changes it from the swatch menu in Prices (`category.update`, through the outbox) |

A category can't be closed while active beds use it, counting beds in rooms closed for repairs (reopening the room would let them). Categories are never renamed or deleted. Price changes (`price.update`) apply to new check-ins only.

Seed: VIP 1000 gold, Deluxe 700 violet, Comfort 600 teal, Normal 500 slate, with fixed UUIDs so the cloud can seed the same rows.

Seed rows are written in `onCreate` with no `audit_log` or `outbox` rows. No user is seeded: when `users` is empty the desk shows a first-run setup screen that creates the **owner** and names the lodging (OS-1); the owner adds supervisors, who add receptionists. A database with users but no owner (from before the owner role) shows a one-time "Create the owner's account" screen before sign-in. Either way the owner is `user.create` with role `owner`.

### rooms
| Column | Type | Notes |
|---|---|---|
| room_number | TEXT | UNIQUE; stored trimmed and uppercase (CHECK `room_number = upper(trim(room_number))`) |
| floor | TEXT | optional |
| notes | TEXT | optional |
| is_active | BOOL | inactive rooms leave the bed board, history kept |

### beds
| Column | Type | Notes |
|---|---|---|
| room_id | TEXT → rooms | |
| label | TEXT | `A` \| `B` |
| category_id | TEXT → bed_categories | |
| cleanliness | TEXT | `clean` \| `not_cleaned` |
| is_active | BOOL | |

UNIQUE(room_id, label), so a room has at most 2 beds, active or not. A bed under repair is deactivated and later reactivated, never replaced by a new row. New beds start `clean`; a bed or room reactivated after repairs comes back `not_cleaned`. A bed or room with an active stay can't be deactivated, and an active room keeps 1 or 2 active beds (its last active bed can't be deactivated; close the room instead).

### housekeepers
| Column | Type | Notes |
|---|---|---|
| full_name | TEXT | trimmed, 1–60 characters |
| phone | TEXT | optional; Kenyan 07… or 01…, stored as 10 digits (`core/contacts/phone.dart`) |
| is_active | BOOL | inactive housekeepers can't be picked for cleaning |

## Front desk tables (desk owns)

### guests
| Column | Type | Notes |
|---|---|---|
| full_name | TEXT | required, trimmed, 1–80 characters |
| phone | TEXT | required, INDEX, COLLATE NOCASE (prefix search uses the index). Kenyan `07…`/`01…` as 10 digits, or international `+` and 8–15 digits |
| id_type | TEXT | optional: `national_id` \| `passport` \| `alien_id` |
| id_number | TEXT | optional, INDEX, COLLATE NOCASE. Stored without spaces, in capitals: National ID 6–9 digits; Passport and Alien ID 6–12 letters and digits |

Partial UNIQUE(id_type, id_number) WHERE id_number IS NOT NULL, ignoring case: the same ID (type + number) can't belong to two guests, but the same digits under another type can. If `id_number` is set, `id_type` is required. Phones may be shared (families). Guests are found by phone or ID prefix, never by name; the Guests screen lists the 30 most recently registered or corrected (`updated_at`).

### shifts
| Column | Type | Notes |
|---|---|---|
| user_id | TEXT → users | |
| opened_at | DATETIME | |
| opening_float | INT | |
| closed_at | DATETIME | null while open |
| expected_cash | INT | set on close |
| expected_paybill | INT | set on close |
| counted_cash | INT | set on close |
| variance | INT | counted − expected |
| first_count | INT | v5: the first, blind count; `counted_cash` is the final one after any recount |
| close_note | TEXT | v5: ≤ 200 characters; since v10 the reason a count that didn't match on the recount was given (required then) |
| closed_by | TEXT → users | v5: who closed it (a supervisor may close someone else's, `closeOtherShifts`) |
| status | TEXT | `open` \| `closed` |
| needs_review | BOOL | v10: closed with a count that didn't match even on the recount; fixed at close |
| opened_from | TEXT | v10: the count the opening float came from (a closed shift's id or a `drawer_events` id); null before v10 |

At most one open shift per device. A closed shift must have `closed_at`, `expected_cash`, `expected_paybill`, `counted_cash`, `variance` (= `counted_cash − expected_cash`), `first_count` and `closed_by`, and trigger `shifts_closed_final` refuses any change to it: a closed shift can't be reopened (FD-11). **v10 (Story B1), the blind close:** a first count that doesn't match is saved on the open shift at once (`first_count`, `shift.count_mismatch`), and a recount that doesn't match either too (`counted_cash` while open), so leaving the close never gives another try; the close is one `shift.close` write. The opening float is never typed: it is the drawer's last count (`ShiftRepository.openShift`, `shifts/domain/drawer.dart`).

### drawer_events (v10, desk-owned)
| Column | Type | Notes |
|---|---|---|
| kind | TEXT | `start` (the starting cash, B1) \| `check` (a drawer check, B2) \| `collect` (a weekly collection, B2) |
| counted_by | TEXT → users | the owner or a supervisor (`checkDrawer`) |
| present_user | TEXT → users | the receptionist present; null only for `start`; never the counter |
| shift_id | TEXT → shifts | the shift open at the time, if any |
| first_count | INT | a first count that didn't match (one recount) |
| counted | INT | ≥ 0 |
| expected | INT | what the drawer should have held; null for `start` |
| removed | INT | cash taken away; only for `collect`, ≤ `counted` |
| note | TEXT | ≤ 200 characters |
| needs_review | BOOL | |
| counted_at | DATETIME | |

The drawer's own counts. Each is an anchor of its running ledger: a shift's float is the latest anchor's balance (`counted − removed`), and during a shift what the drawer should hold is the latest count in it plus the shift's cash since (`ShiftRepository.expectedNow`). Never edited or deleted (triggers). The starting cash is counted once, before the first shift. Checks and collections (B2, `DrawerRepository`) keep the first count always, the expected, both people, and a reason when they need review. Pushed insert-only; the cloud checks the same rules (`20261110000000_cash_drawer.sql`, `20261110000200_drawer_counts.sql`: the counter is the owner or a supervisor; someone from the desk, never the counter, present, and with a shift open its user; a first count; a reason for a gap), and a row it still refuses is held aside on the desk like a void.

### stays
| Column | Type | Notes |
|---|---|---|
| guest_id | TEXT → guests | |
| bed_id | TEXT → beds | |
| check_in_at | DATETIME | |
| paid_until | DATETIME | = latest `stay_charges.period_end` |
| checked_out_at | DATETIME | null while active |
| status | TEXT | `active` \| `closed` |
| checked_in_by | TEXT → users | |
| checked_out_by | TEXT → users | |
| room_number | TEXT | v3: the room's number at check-in, so a receipt survives a renumbering |
| bed_label | TEXT | v3: `A` \| `B`, as let |

Partial UNIQUE(bed_id) WHERE status = 'active' — one guest per bed, enforced by the database. `checked_out_at` and `checked_out_by` are set exactly when `status = 'closed'`.

### payments (also the receipt)
| Column | Type | Notes |
|---|---|---|
| receipt_number | TEXT | UNIQUE, e.g. `R-000041` (gap-free per device) |
| shift_id | TEXT → shifts | must be open |
| received_by | TEXT → users | |
| received_at | DATETIME | |
| amount | INT | = sum of its `stay_charges.amount` |
| method | TEXT | `cash` \| `paybill` |
| mpesa_code | TEXT | UNIQUE (ignoring case), also across refund payouts (trigger); required for `paybill`, null for `cash` |
| print_count | INT | times printed or saved (`payment.print`); the first is the original, every later one says COPY. Viewing on screen or a cancelled print dialog doesn't count |

### stay_charges
| Column | Type | Notes |
|---|---|---|
| stay_id | TEXT → stays | |
| payment_id | TEXT → payments | one payment can cover both beds of a room |
| kind | TEXT | `check_in` \| `extension` \| `late_checkout` |
| nights | INT | ≥ 1 |
| price_per_night | INT | copied from the category at check-in; every later charge of the stay reuses it |
| amount | INT | nights × price_per_night |
| period_start | DATETIME | check-in time, or the stay's `paid_until` for extensions and late-checkout charges |
| period_end | DATETIME | check-in: 10:00 on the day after arrival + (nights − 1) days; otherwise `period_start` + nights (Nairobi calendar days) |
| category_id | TEXT → bed_categories | v2: the bed's category at check-in; every later charge of the stay reuses it. Reports group by it |
| category_name | TEXT | v2: that category's name at check-in, so a receipt never changes |

A late-checkout charge moves `stays.paid_until` like an extension, so `paid_until` is always the latest `period_end`.

A check-in (FD-4) writes, in one transaction: the new guest if any (`guest.create`), one stay and one check-in charge per bed (`stay.check_in`), one payment for all of them (`payment.create`) into the user's own open shift, and the next `receipt_counter` number.

A checkout (FD-8) writes, in one transaction and in the user's own open shift: for a late checkout, a `late_checkout` charge with its own payment and receipt (`stay.late_charge`, `payment.create`) that moves `paid_until`; for an early one, a `refunds` row as a **request** (`refund.request`); then the stay closed and the bed `not_cleaned` (`stay.check_out`). The terms are worked out again at the moment of saving and must match what the panel showed.

An extension (FD-7) writes, in one transaction and in the user's own open shift: one payment with the next receipt number (`payment.create`), one `extension` charge for one bed from the old `paid_until`, n nights at the stay's check-in price (`stay.extend`), and the stay's new `paid_until` (`stay.extend`). It is refused if `paid_until` changed since the panel showed it, or if more nights have started meanwhile than were chosen (the minimum during an overstay is the late-checkout night count at that moment).

### refunds
A refund of prepaid nights not yet started (BR-8), created as a **request** in the early-checkout transaction that also closes the stay. Its status is derived, never stored: no decision → `requested`; decision `rejected` → `rejected`; decision `approved` and no payout → `approved`; payout set → `paid`.

| Column | Type | Notes |
|---|---|---|
| stay_id | TEXT → stays | UNIQUE: one refund per stay |
| nights | INT | ≥ 1, nights not yet started |
| price_per_night | INT | the stay's locked price |
| amount | INT | nights × price_per_night; calculated, never typed |
| requested_by | TEXT → users | |
| requested_at | DATETIME | |
| method | TEXT | payout: `cash` \| `paybill`, null until paid |
| mpesa_code | TEXT | payout: UNIQUE (ignoring case), also across payments (trigger); required for `paybill`, null for `cash` |
| shift_id | TEXT → shifts | payout: the open shift that paid it; that shift's totals count the refund |
| paid_by | TEXT → users | payout |
| paid_at | DATETIME | payout |
| receipt_number | TEXT | payout: UNIQUE, from `receipt_counter` (the REFUND receipt) |
| payout_phone | TEXT | v7, payout: the phone an M-Pesa payout was sent to (stored like a guest phone; audit masked); required for `paybill`, null for `cash` |
| print_count | INT | REFUND receipt reprints after the first are marked "Copy" (`refund.print`) |

The payout columns are null together until paid, then set together. Triggers: a refund is inserted unpaid; `stay_id`, `nights`, `price_per_night`, `amount`, `requested_by` and `requested_at` never change; the payout can be set only once an `approved` decision exists, and only once (reprints still update `print_count`).

### housekeeping_tasks
| Column | Type | Notes |
|---|---|---|
| bed_id | TEXT → beds | |
| housekeeper_id | TEXT → housekeepers | |
| assigned_by | TEXT → users | |
| assigned_at | DATETIME | |
| completed_at | DATETIME | null until done |
| completed_by | TEXT → users | receptionist who marked it done |
| cancelled_at | DATETIME | v4: null unless the bed or room was closed with the task open |
| cancelled_by | TEXT → users | v4: who closed it |

Partial UNIQUE(bed_id) WHERE completed_at IS NULL AND cancelled_at IS NULL: at most one open task per bed. `completed_at` and `completed_by` are set together, and so are `cancelled_at` and `cancelled_by` (v4); a task is never both. Completing a task (`bed.mark_clean`) is the only way a bed becomes clean (BR-9). Closing a bed or room cancels its open task (`housekeeping.cancel`) and leaves the bed not cleaned. Reassigning changes `housekeeper_id` on the open task (`housekeeping.reassign`). "Already cleaned" creates and completes a task in one operation (`housekeeping.assign` + `bed.mark_clean`).

### price_requests (v8)
| Column | Type | Notes |
|---|---|---|
| category_id | TEXT → bed_categories | |
| old_price | INT | the category's price when asked, 1–100,000 |
| new_price | INT | 1–100,000, `CHECK (new_price <> old_price)` |
| reason | TEXT | optional; trimmed, 1–200 characters |
| requested_by | TEXT → users | needs `requestPriceChange` (supervisor) |
| requested_at | DATETIME | |
| withdrawn_at | DATETIME | set once; with `withdrawn_by` |
| withdrawn_by | TEXT → users | the requester, or the owner who closed the category |
| withdraw_reason | TEXT | null, or "Category closed" |

The supervisor's request to the owner (BR-2); the answer is a `price_decisions` row, so this row keeps one writer. Status is derived: withdrawn, else the decision, else waiting. Triggers: a request starts open; one open request (not withdrawn, not decided) per category; the terms never change; withdrawn at most once and never once decided; never deleted. Approving refuses a request whose `old_price` is no longer the category's price.

## Supervisor and owner records

### voids
| Column | Type | Notes |
|---|---|---|
| target_type | TEXT | `payment` \| `stay` \| `refund` (a refund's payout; nothing writes it yet: payouts aren't voided before go-live) |
| target_id | TEXT | |
| reason | TEXT | required; the app allows at most 200 characters |
| voided_by | TEXT → users | needs `voidRecords` (owner or supervisor); never the record's creator |
| voided_at | DATETIME | |

Voided payments and refund payouts are excluded from shift totals and revenue; a voided stay's nights from occupancy. Written on the desk only (`VoidsRepository`, rules in `features/voids/domain/void_rules.dart`); a stay's void writes a row for the stay, one for each payment still behind it (and the other bed's stay when one payment paid both), closes it if active and marks its bed `not_cleaned`, all as one `void.create` operation. Unique `(target_type, target_id)`: nothing is voided twice. Never deleted or edited. The cloud checks the same rules on arrival (`20261029000000_voids.sql`); a void it still refuses is held on the desk (`sync_state` `held.<seq>`) without stopping the queue (`docs/sync.md`).

### cash_reviews (v11, owner's side: decided in the cloud first, pulled)
| Column | Type | Notes |
|---|---|---|
| target_type | TEXT | `shift` \| `drawer_event` |
| target_id | TEXT | a shift or `drawer_events` row with `needs_review` |
| decision | TEXT | `approved` \| `rejected` |
| reason | TEXT | required to reject; ≤ 200 characters |
| decided_by | TEXT → users | the supervisor or the owner (`reviewCash`; the owner for anything naming a supervisor and for the owner's own counts) |
| decided_at | DATETIME | |

Story B3: one per target (unique `(target_type, target_id)`), never edited or deleted. Written by `decide_cash_review` in the cloud first (`CashReviewsRepository.decide`, rules in `shifts/domain/cash_review.dart`), mirrored here with its outbox row already sent, and pulled from the cloud by `PulledRows` like the other decisions. Status is derived: no review needed, awaiting, approved, rejected.

### refund_decisions
| Column | Type | Notes |
|---|---|---|
| refund_id | TEXT → refunds | UNIQUE: one decision per refund |
| decision | TEXT | `approved` \| `rejected` |
| note | TEXT | required (non-blank) when rejected |
| decided_by | TEXT → users | needs `approveRefund` (owner); never the refund's `requested_by` for an approval |
| decided_at | DATETIME | |

Written once, never updated or deleted. It holds no amount, so the approver cannot change it.

### price_decisions (v8)
| Column | Type | Notes |
|---|---|---|
| request_id | TEXT → price_requests | UNIQUE: one decision per request |
| decision | TEXT | `approved` \| `rejected` |
| note | TEXT | required (non-blank) when rejected |
| decided_by | TEXT → users | needs `decidePriceChange` (owner) |
| decided_at | DATETIME | |

Written once, never updated or deleted; not for a withdrawn request. An approval sets `bed_categories.price_per_night` to `new_price` in the same transaction (`price.approve` + `price.update`).

### expenses (sprint 3)
`category` (laundry \| utilities \| wages \| supplies \| repairs \| other), `amount` INT, `spent_on` TEXT `YYYY-MM-DD` (Nairobi date, CHECKed by GLOB), `note`, `recorded_by` → users.

### inventory_items (sprint 3)
`name` UNIQUE, `unit`, `low_stock_level` INT, `is_active`.

### inventory_movements (sprint 3, desk owns)
`item_id` → inventory_items, `direction` (in \| out), `quantity` INT > 0, `reason`, `recorded_by` → users. Stock out may not take an item below zero.

## System tables

### audit_log (append-only, synced)
| Column | Type | Notes |
|---|---|---|
| at | DATETIME | |
| operation_id | TEXT | UUID, INDEX. Same value on every row written by one `writeWithAudit` call; AD-8 groups by it |
| user_id | TEXT → users | null for failed logins |
| device_id | TEXT | |
| action | TEXT | `entity.verb`, e.g. `stay.check_in` |
| entity | TEXT | table name |
| entity_id | TEXT | |
| before_json | TEXT | null on create; on update, only the columns that changed |
| after_json | TEXT | full row on create; on update, only the columns that changed |

Audit JSON redacts `users.password_hash` and guests' `full_name` as `"[redacted]"`, and stores guests' and housekeepers' `phone` masked (`0722•••310`) and guests' `id_number` masked (`••••3921`), before and after, so a change is still visible while personal data stays purgeable. The business row's outbox payload keeps the real values.

### outbox (local only)
| Column | Type | Notes |
|---|---|---|
| seq | INT | autoincrement primary key — send in this order |
| target_table | TEXT | the business table's name |
| target_row_id | TEXT | its primary key |
| payload_json | TEXT | full row after the change |
| created_at | DATETIME | |
| attempts | INT | refused pushes of this row |
| last_error | TEXT | the cloud's reason, while it stops the queue |
| sent_at | DATETIME | null until synced; set at once for a row the cloud wrote first (an owner decision, a price, a withdrawal); sent rows are dropped after 30 days |

### sync_state (v9, local only)
`key` primary key, `value` TEXT. `desk_email` (connected), `owner_email`, `upload.max_seq` / `upload.total` / `upload.sent` / `upload.after.<table>` (the first upload, resumable), `upload.done`, `last_push_at`, `problem`; since sync-2 `pull.after` (the pull's cursor), `clock.offset_s` (PC minus server, seconds) and `clock.warning` ("on" during a clock-warning episode). No drift migration: they are keys. Written only by `SyncStore`, never audited or synced.

### receipt_counter (local only)
`device_id` primary key, `next_number` INT. Incremented inside the same transaction as the payment or refund payout; both draw from this one counter.

> **TODO (sprint 2, sync):** if the database is deleted or the PC replaced, the new `device_id` starts `receipt_counter` at 1 and `R-000001` would collide with receipts already in the cloud. On a fresh install, sync must seed `next_number` from the cloud's highest receipt number before the first payment.

### device (local only, never synced)
| Column | Type | Notes |
|---|---|---|
| device_id | TEXT | primary key, UUID v4 generated in `onCreate` |
| created_at | DATETIME | |

Exactly one row. Its `device_id` is stamped on every synced row written by this install.

## Backup files

Daily local backups (`docs/backup-restore.md`) are whole copies of the database file, made with `VACUUM INTO` and checked (`integrity_check`, `user_version`) before they count: `lodging_pos-YYYY-MM-DD-HHMM.sqlite` (Nairobi time) in `<app support>\backups`, and in the optional `backup_second_folder`. They need no table: the newest is read from the folder. Each is audited with `recordEvent` (`backup.create`, `backup.failed`, entity `backups`, the file name as id).

## Worked examples

Times are Nairobi. Checkout 10:00, grace 60 minutes, bed 3A (Deluxe, 700).

**One night, extended, then a late checkout.** Check-in Thu 15 Oct 19:00 for 1 night, extend at Fri 11:40, leave Sat 11:30.

| Step | Rows written |
|---|---|
| Check-in, Paybill | `stays` paid_until **Fri 16 Oct 10:00** · `payments` R-000041, 700, paybill, code · `stay_charges` check_in, 1 × 700, Thu 19:00 → Fri 10:00 |
| Extend 1 night at Fri 11:40 (overstay since 11:00) | `payments` R-000042, 700 · `stay_charges` extension, 1 × 700, Fri 10:00 → Sat 10:00 · `stays` paid_until Sat 10:00 |
| Check out Sat 11:30, after grace | `payments` R-000043, 700 · `stay_charges` late_checkout, 1 × 700, Sat 10:00 → Sun 10:00 · `stays` paid_until Sun 10:00, closed, checked_out_at Sat 11:30 · `beds` not_cleaned |

Leaving between Sat 10:00 and 11:00 would have been free.

**Ten nights, early checkout with a refund.** Check-in Thu 15 Oct 19:00 for 10 nights, leave Wed 21 Oct 15:00.

| Step | Rows written |
|---|---|
| Check-in, cash | `stays` paid_until **Sun 25 Oct 10:00** · `payments` R-000044, 7,000, cash · `stay_charges` check_in, 10 × 700 |
| Check out Wed 15:00 | 7 nights used (night 7 began Wed 10:00 and its grace has passed), 3 not started · `stays` closed · `beds` not_cleaned · `refunds` request 3 × 700 = 2,100 |
| Owner approves | `refund_decisions` approved |
| Pay out in cash | `refunds` method cash, shift_id (the open shift), paid_by, paid_at, receipt R-000045 · that shift's cash refunded +2,100, so its expected cash falls by 2,100 |

A rejection instead writes `refund_decisions` rejected with a reason, and the refund is never paid.

Each step also writes, in the same transaction, one `audit_log` row per changed row (all sharing the step's `operation_id`) and `outbox` rows for the business and audit rows.
