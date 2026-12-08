# Cloud sync

The desk works offline and sends everything it writes to Supabase. The owner's decisions and prices are written in the cloud first, so the desk and (later) the owner's phone always agree on who decided first. **Sync-1** brought connecting, the first upload, pushing, the heartbeat and the owner's cloud-first writes; **sync-2** the desk's pull (decisions and prices made on the phone) and the clock check.

## How it works

- **Direction.** The desk pushes every row it writes (the outbox, oldest first, 200 rows per call, all or nothing per call). Only the owner's path writes `refund_decisions`, `price_decisions` and category prices. Staff logins never leave the desk: the cloud has no password hashes.
- **Order and retries.** A push is an upsert by id that only applies a newer `updated_at`, so a batch sent twice (the answer was lost) changes nothing. Rows that never change are insert-only in the cloud: `audit_log`, the decisions, `stay_charges`, `voids` and `drawer_events` (Story B); `payments` too, except `print_count` (reprints say COPY), which only ever goes up. Offline, changes wait; retries back off 5 s, 10 s, 20 s … up to 5 min. A row the cloud refuses **stops the queue** (later rows wait behind it; nothing is skipped) and the pill says "Sync problem · details". **One exception, voids (AD-7) and drawer counts (Story B2, `SyncStore.heldTables`):** the cloud checks a void as the desk did (`20261029000000_voids.sql`: a reason, the target in the cloud, an owner or supervisor who didn't create it, no refund on its stay). A void or drawer-count row it still refuses is **held aside** (`sync_state` `held.<seq>`, with the cloud's answer) and the rest of the queue goes on; its audit row and the stay and bed changes of the same void still go up. The pill says "1 record not in the cloud · details", the Sync panel explains, the heartbeat reports `voids_held` (it counts drawer counts too), and the owner's Today (desk and phone) shows "Record not in the cloud": until it goes up, the phone doesn't have it. Held voids are tried again, one by one, every time the desk starts. "Owner or supervisor" is judged from the cloud's `users` rows by role only: the desk pushes users before anything they write, in order, so the role the cloud sees is the one the desk had; `is_active` isn't checked, because it can be later than the void (disabled while the void was still queued offline, or from the phone with AD-11) and the desk only lets an active user sign in to void.
- **First upload.** When the owner connects the desk, a snapshot of every synced table goes up, parents first, with progress on the pill. Progress is saved per table (`sync_state`), so a power cut or a lost connection resumes, never restarts. The desk's tables go up under the desk's own sign-in; the decisions made before connecting, and the current prices, go up under the owner's sign-in. Then the outbox rows the snapshot covered (up to the highest `seq` when it started) are marked sent; anything written during the upload goes up through the normal push.
- **Cloud first.** Approving or rejecting a refund or price request, and changing prices, call the cloud first (the first decision anywhere wins), then write the same row here. Offline: "Approving needs an internet connection." A loser is told "Already decided by Amina Owner · Fri 16 Oct, 10:42 (rejected)." Withdrawing a price request (the supervisor's, or closing its category) goes to the cloud first too, so a withdrawal and the owner's decision can't both stand. **Price edits** (desk and phone) go through `change_prices`: each category is saved only if it still has the price the owner started from, all or nothing, so an edit made elsewhere first is never silently overwritten; the loser is told where and when ("Deluxe was changed to KES 750 on the phone · Sat 24 Oct, 09:29. Check it and save again.") and nothing is saved, here or there. Where comes from `app_private.price_changes` (the last edit's device) or the last approval's device; a desk device is "on the desk", anything else "on the phone". A change of more than 50% either way asks "Are you sure?" first, on both (`isBigPriceChange`). An edit while a request is open leaves the request waiting but stale: Approve is off and the card says "Deluxe is now KES 750, not 700. Reject this request or ask for a new one." (`staleText`, both apps).
- **Heartbeat.** Every ~5 minutes the desk reports its last push, its queue and any problem to `desk_status`, even while the queue is stopped. The owner can read it ("Desk last synced 3 h ago · sync problem").
- **Pull.** After each push and every 30 s (and on start and "Try again now"), the desk pulls what the owner's side wrote since its cursor (`server_seq`, never a clock): refund and price decisions, cash reviews (Story B3), category prices (only the price; the desk's own columns never come back) and the phone's audit rows. Page by page (500 rows), so days offline simply catch up; each page and the cursor are written in one transaction, so a crash replays a page harmlessly. Rows already here (by id) are skipped: everything this desk wrote cloud-first comes back that way. Pulled rows get no audit or outbox rows and are never pushed back. The pull runs even while the push queue is stopped; a decision that clashes with a different one here stops the pull (and only the pull) with "Sync problem · details", and nothing is overwritten.
- **Live at the desk.** A pulled approval moves the refund to Refunds → TO PAY and updates the badge; a rejection shows the owner's reason; a price applies to new check-ins at once (a check-in screen still showing the old price is refused at save: "Deluxe is now KES 750 a night. Check the total and save again."). The owner's Prices card refreshes: an untouched field takes the new price, a typed one keeps its value with the new price in its "was" hint.
- **The order rule.** A sequence number is taken when a row is written, not when it commits, so a late commit could land behind a desk's cursor. Every function that writes a pulled row (`decide_refund`, `decide_price_request`, `set_prices` (the first upload's prices only), `change_prices`, `record_password_change`, `import_owner_rows`, `decide_cash_review`, and any new one) takes `pg_advisory_xact_lock(hashtext('lodging.owner_writes'))` before its first write, so they commit in order. `supabase/tests/pull_test.sql` inspects every function and fails if one doesn't.
- **Clock check.** Each pull answers with the server's time (`clock_timestamp()`); the desk compares it with its own, halfway through the request (a request slower than 10 s is ignored). More than 5 minutes off either way: the pill says "PC clock 12 min slow · fix" (after a sync problem, before online/offline), the Sync panel gives the fix ("Windows Settings → Time & language → Sync now"), and `sync.clock_warning` is recorded once per episode (remembered across restarts). It clears only once the PC is within 4 minutes. The offset (PC minus server, seconds) goes in the heartbeat (`desk_status.clock_offset_seconds`), so the owner sees if the desk clock was moved: it changes checkout and late charges. It only warns; nothing is blocked.
- **Cash reviews (Story B3).** `decide_cash_review` is the one cloud write a desk makes with its own sign-in: a supervisor's decision, in their name (`p_decided_by`), which the cloud accepts only for an active supervisor and checks against the same rules as the desk (nobody decides an item that names them; anything naming a supervisor, and the owner's own counts, are the owner's). The owner decides with their own sign-in. Either way the desk mirrors the row with its outbox row already sent, and the pull brings decisions made elsewhere.
- **Behind the cloud (story/desk-db-guards-2).** If an older copy of the desk's file takes its place (a restore, a copied data folder), the cloud already holds rows from this desk that the file lacks, and pushing would reuse receipt numbers. So the desk asks `desk_cloud_state` (its own sign-in; only ids and figures come back) before sign-in when online, and before the first push of every session: the ids of its 50 newest audit rows, its highest receipt number and its open shift. **Behind** when the file lacks any of those audit rows (the desk never deletes one, so this holds whatever the clocks say), has issued a lower receipt number, or doesn't have that open shift. A push refused on `payments_receipt_number_key`, `refunds_receipt_number_key` or `shifts_one_open_per_device`, and a pulled decision about a shift, drawer count, refund or price request the file doesn't have (the page isn't applied), prove it too (`core/sync/desk_behind.dart`). Then sync stops for good: no retries, push and pull off (the heartbeat still says so), the evidence kept in `sync_state` `behind` and audited once as `desk.behind_cloud`, the pill red "This desk's data is behind the cloud". Whoever is signed in sees a red banner ("Finish with this guest, then call the technician"); the next sign-in, lock or start shows the refusal screen, where the owner can see the details and copy them for the technician (`desk.behind_details`). The only way out is catching up (next point). Rows the desk hasn't sent yet never count: a desk ahead of the cloud isn't behind.
- **Catching up (story/desk-db-guards-3).** The technician checks the details, then makes a one-time code in the SQL editor: `select app_private.new_catch_up_code();` (6 digits for the one connected desk; name it with `new_catch_up_code('<device id>')` when there are more; only a hash is kept; it works once, for that desk only, for 30 minutes; 5 wrong tries kill it; a newer code kills the older one; neither the desk nor the phone can make one). On the refusal screen, after the details, the owner types the code and their password as on the phone (the cloud checks it; `Permission.catchUpWithCloud`, owner only). `SyncEngine.catchUp` opens the catch-up (`desk_catch_up`, the desk's own sign-in; a wrong try answers the tries left and is counted), fetches **every row first** (`desk_own_rows`, page by page, while the catch-up is open, 60 minutes or until `desk_finish_catch_up`: every row of each synced table, of `audit_log` the desk's own only, never a password), then `RestoredRows` (`core/sync/restored_rows.dart`, the third write path) writes them in **one transaction**: a row missing here is added as the cloud has it, a row the cloud has newer is brought up to date, anything else is left alone, so running it twice changes nothing; a paid refund is written unpaid, then paid once its approval is here; a price request is written open, then decided or withdrawn, so the next one of its category finds it closed. The receipt counter moves above the cloud's highest number from this desk. It is audited `desk.restore_caught_up` (counts per table, the counter before and after), which raises both marks; `behind` is cleared and sync carries on (the next push asks `desk_cloud_state` again, and the pull skips what is already here). Refused with nothing written: no internet, the password, the code (wrong, expired, used, none), someone other than the owner, a desk that isn't behind, or **work done here and not sent that clashes with the cloud** (`CatchUpClash`: a receipt number given here and there to different payments, two open shifts, a bed let here and there, a record changed on both sides); those are story/desk-db-guards-4. Users come back with their password from this file; anyone the file doesn't know comes back disabled with "must change password" (`restoredPasswordHash`): the cloud never keeps a password.
- **A dead disk (story/desk-db-guards-3).** A fresh install (nobody set up, the seed only) offers "Bring this desk back from the cloud" on its first-run screen: the owner's email, their password as on the phone, the technician's code. connect-desk's `restore` mode checks the owner's email and password, lets the code name the desk (`claim_catch_up_code`, the service key only), re-keys that desk's account and opens its catch-up; the install takes the old device id (`AppDatabase.adoptDeviceId`), then catches up as above, the cloud's version winning over the seed (`fresh`). The owner comes back able to sign in with the password just checked; everyone else disabled, to be given a new password in Staff. Audited `desk.restore_caught_up` with `dead_disk: true`.
- **Who can do what.** RLS is on for every table with no write policies: every write goes through a function that checks the caller's role. The owner reads everything (guests' phones and IDs included); the desk reads only what `pull_changes` returns; anonymous callers can't read or call anything. The service key is used only inside the `connect-desk` Edge Function.

## Environments

- **The project used so far ("UB40 Lodging", region eu-west-1, Ireland) is dev/staging.** It holds test data and the test owner account, and is where new migrations and the Edge Function are tried first.
- **Production is a fresh project** on Supabase Pro, set up with `docs/go-live.md` (the same steps as below, plus the plan, region, advisors and on-site checks), then the desk connected to it with a new install code.
- **Use the owner's real email there.** The owner's cloud account is created by the first connect, and **can't be changed later**: there is one owner per project (`app_private.owner`), and every later connect must use the same email. A forgotten password is reset by email, so it must be an inbox the owner reads.

## The desk's identity

- **One cloud account per desk** (`<device id>@desk.lodging.invalid`), created by `connect-desk`. Its secret is stored with `flutter_secure_storage`: encrypted, with the key in the **Windows user's Credential Manager**.
- **Run the desk under one Windows user.** Under another Windows user the secret is missing; the pill shows "Sync problem · details" and the owner uses **Reconnect this desk** in the Sync panel (their email and desk password; the desk gets a new secret).
- **The owner's cloud account** is created when the owner first connects a desk, with the owner's email and the **same password** as on the desk. Signing in on the desk while online also signs the owner in to the cloud, quietly. If that sign-in is missing (signed in offline, or the password was changed on the phone), the first decision asks "Sign in to the cloud" once.

## The owner's phone

The owner's app (`lib/main_owner.dart`, Android and web; `features/owner_app`) has no database: it reads the cloud and decides through the same functions as the desk. It is built with the same `secrets.json` (`flutter run -t lib/main_owner.dart --dart-define-from-file=secrets.json`); release builds are in `docs/release.md`.

- **Sign-in.** The owner's cloud email and password (the desk's owner password). Only an account whose `app_metadata.role` is `owner` gets in. The session is kept in the phone's secure storage, so the owner stays signed in until **Sign out** (More); if the cloud stops renewing it (e.g. the password was changed elsewhere), the app goes back to sign-in.
- **Today.** The desk's cards (`dashboard/presentation/today_cards.dart`), worked out by the same `dashboard/domain` functions, plus under Needs you: shifts closed short in the last 7 days and payments voided in the last 7 days. Drawer should hold (v2 PR 9a) is the desk's `expectedNow` by the same rule (`drawerHold`), from `shifts` (the open one's float; the latest close), `drawer_events` (the latest count and the open shift's own) and the open shift's cash `payments` and `refunds`, voided ones left out. The header shows when the figures were loaded ("Updated 4 min ago") and the desk's last heartbeat ("Desk online · 3 changes waiting", "Desk offline · last seen today 09:18" after 11 minutes without one, or "Desk · sync problem"). Today reloads when the app opens, when it comes back to the front, on pull-down and every 60 s.
- **The server's clock.** Every load first asks `server_time()` and keeps the gap to the phone's clock (measured halfway through the request; an answer slower than 10 s is ignored, `ServerClock`). Every "now" on the phone (day, week and month boundaries, overstays, "Updated 4 min ago") is the phone's clock corrected by it, so a phone set to the wrong time never moves a payment to another day.
- **Money** (Figma "04 Money"). Today, This week (from Monday, Nairobi) or This month so far: net (payments − refunds paid − anything voided), Received, Refunds paid, and the same point before (the same time last week; for the month, `sameMomentLastMonth`: the same day and time, moved to the last day of a shorter month, so 31 Oct 18:00 compares with 30 Sep 18:00), plus "KES 700 voided, not counted."; the last 14 days' daily net (today in gold; each bar has its day and amount for screen readers, and "Show each day" lists them as text); cash against M-Pesa; and **By category · nights let**: the nights stayed in the period (Nairobi dates) × each stay's locked price, charged nights only (an overstay the desk hasn't charged isn't counted), voided stays and refunded nights out. Under it: "Value of nights stayed in this period. Net above counts money on the day it was paid, so the two won't match." The figures are as fresh as the desk's last push: "Up to the desk's last sync, 14:05 · 3 changes not sent yet." All from `dashboard/domain`, the desk's own functions; `test/features/owner_app/parity_test.dart` has the desk record real stays, a refund paid and voids, push them with the real engine, and checks the phone's figures equal the desk's exactly.
- **Beds** (Figma "05 Beds"), read-only. Statuses from the desk's `statusOf`: active stays' paid-until, the grace setting and the server's time; never stored. Ready / Occupied / Overstay / Needs cleaning, the desk's names; a status count filters the rooms. Status only: the stays are read without even a guest id, and the overstay alert says where and how long, never who ("Room 5 B · paid to 10:00, now 40 min past the grace period.").
- **Prices** (Figma "06 Prices", "06b Edit price"). Waiting requests (the desk's card, `price_request_card.dart`) with Approve and Reject (`decide_price_request`, with its `price.approve` + `price.update` or `price.reject` audit rows under one operation), then every category's price per night with its beds; a category opens Edit price (`change_prices`, `price.update`). Adding, closing and reopening categories stay on the desk.
- **Offline.** The last figures stay on screen, in memory only, marked once, by "No internet. Showing what was loaded at 09:30." over the figures; the header drops its "Updated …" line meanwhile (v2 PR 9a). Deciding and changing prices need the internet ("Approving needs an internet connection.", "Changing prices needs an internet connection.").
- **Refunds.** The desk's "Refund request" layout (`refunds/presentation/refund_detail_body.dart`) and rules (`refunds/domain/refund.dart`), then `decide_refund` with the server's time (`server_time()`, never the phone's clock), this install's id as `device_id` (made once, kept in secure storage) and its `refund.approve` / `refund.reject` audit row. The first decision anywhere wins; the desk pulls it.
- **Privacy.** The phone downloads only the columns a screen shows. It never reads `guests` (only the `owner_guests` view: id, name and masked phone, with the caller's row-level security), never an ID number, a full phone, the M-Pesa payout phone or a password hash, and never `*`. `test/policy/owner_app_test.dart` fails if its code names any of them, and checks the app imports nothing of the desk's database, sync or files; `FakeOwnerCloud` refuses them in every test. Nothing guest-related is written to the phone's storage: only the sign-in session and the install id.
- **More** (v2 PR 9c). **Cash**: the desk's Cash page from the cloud's rows (`OwnerCashRepository`: `shifts`, `drawer_events`, `cash_reviews`, `desk_status`, `voids`, `payments`, `refunds` and the starting cash's `drawer.start` audit entry for who co-signed it), built by the desk's own rules (`drawerChain`, `cashPageOf`, `drawerHold`, `takingsFrom`; `parity_test.dart` checks To review, Drawer should hold, On shift and History equal the desk's, row for row). The owner approves or rejects a close or count there through `decide_cash_review`, the same record a desk makes (the server's time, this install's `device_id`, its `shift.review_*` / `drawer.review_*` audit row); the first decision anywhere wins, and the desk pulls it and shows "· on the phone" (a decision whose `device_id` isn't this desk's). Offline the buttons wait ("Needs internet"). Then the Audit trail (the latest 200 entries, newest first: who, what in words, "on the desk" or "on the phone", when; filters by kind, period and person), Staff (read-only), and **Reports** (v2 PR 10a, `OwnerReportsRepository`): for one month and the span it is compared with, the payments and refunds paid in it, every void, the stays with a night, a check-in or an overstay in it (with all their charges, the nights their refunds took back, and the rejected refund decisions), today's active beds and rooms, and `grace_minutes`; the first payment's `received_at` for the month picker. Since 10b the beds carry their room number, label and category (`rooms.room_number`, `beds.label`, `beds.category_id`, `bed_categories.name`), and Cash & staff reads Cash's own rows (through `OwnerCashRepository`) plus the month's `voids` (`voided_by`, `voided_at`) and `refunds` (`requested_by`, `requested_at`, `amount`). Named columns only, no guest data; the figures and their definitions are in `docs/reports.md`. The audit trail reads `before_json` / `after_json` **only** for `bed_categories`, `refund_decisions`, `price_decisions`, `voids`, `shifts` and `drawer_events` (the starting cash's co-signer; `auditDetailEntities`), whose rows hold no guest data; a refund entry shows its amount, status and method from the refund's own columns, never its row (which carries `payout_phone`). `test/policy/owner_app_test.dart` and `FakeOwnerCloud` hold the phone to this.

## The owner's password

The owner's password is also their cloud sign-in, and the desk keeps its own copy (bcrypt) to sign in offline. Every change is recorded in the cloud (`owner_password_changes`: who, when, where; never a password) **before** the password itself changes, and the desk pulls the record.

- **On the phone** (More → Change password): the current password checked (by signing in again) → `record_password_change` (the server's time, its `user.change_password` audit row) → `updateUser(password)` → the owner's **other** sessions signed out (the desk's owner cloud sign-in ends at once; the desk's own sign-in and its sync go on).
- **At the desk** ("Change my password" in the sidebar, owner only; `Permission.ownerCloudPassword`): `record_password_change` → Supabase auth → the local bcrypt copy (`user.change_password`) and `password.desk_at`. Offline it is refused ("Changing your password needs an internet connection.") and nothing changes. A desk not connected to the cloud changes it locally only.
- **The desk follows.** The pull keeps the latest recorded change (`sync_state` `password.cloud_at`). While it is later than the change the desk's copy is up to date with (`password.desk_at`), the desk refuses its own copy at sign-in and asks the cloud: offline, or the wrong password, "Your password was changed on your phone. Sign in with the new one (needs internet)."; the right one (online) is kept as the new copy (`user.password_from_cloud`) and `desk_at` catches up.
- **If setting the password fails after the record**, the phone or desk shows the error and the owner tries again; the desk only asks for one online sign-in, which the unchanged password passes.
- **What the desk can't know:** until it has pulled the change (it was offline), it still accepts the old password.

- **Forgot password.** There is no reset screen or recovery email (the apps have no page to land on). You reset it by hand in the Supabase dashboard, **SQL Editor**, choosing a temporary password and giving it to the owner in person or by phone:

  ```sql
  update auth.users
  set encrypted_password = extensions.crypt('<temporary password>', extensions.gen_salt('bf'))
  where email = '<the owner''s email>';
  ```

  Then delete that query from the SQL Editor's history. The owner signs in with it and changes it (More → Change password). Then insert an `owner_password_changes` row for the reset too (same SQL Editor: `insert into public.owner_password_changes (id, created_at, updated_at, device_id, user_id, changed_at) select gen_random_uuid()::text, now(), now(), 'dashboard', id, now() from public.users where role = 'owner';`) so the desk asks for the new password instead of accepting its old copy.

## Setting up the cloud (once)

You need a Supabase project (the dev one for development; production per `docs/go-live.md`) and Node.js (for `npx`). Docker is not needed. Check which project the CLI is linked to before every `db push`.

1. **Turn off public sign-ups.** Dashboard → Authentication → Sign In / Providers → turn off "Allow new users to sign up". Only `connect-desk` creates accounts.
2. **Link the project and apply the migrations.** In the repo root (the folder with `supabase/`):

   ```bash
   npx supabase@2.121.0 login
   ```

   ```bash
   npx supabase@2.121.0 link --project-ref <your-project-ref>
   ```

   ```bash
   npx supabase@2.121.0 db push
   ```

3. **Deploy `connect-desk`.**

   ```bash
   npx supabase@2.121.0 functions deploy connect-desk --no-verify-jwt --use-api
   ```

   **Function secrets:** nothing to set. Hosted Edge Functions get `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` automatically; check with:

   ```bash
   npx supabase@2.121.0 secrets list
   ```

   Keep the project's legacy API keys (anon and service_role) enabled: the function reads those two variables.

4. **Make an install code** for each desk you connect. Dashboard → SQL Editor:

   ```sql
   select app_private.new_install_code();
   ```

   It returns the code and when it expires, e.g. `7KQ2-M9XD-4HPA · expires Fri 30 Oct 2026, 14:05 (Nairobi)`. Copy the code (the part before the dot) and keep it until you connect the desk:

   - It's shown only once (only its hash is kept) and works once.
   - It expires **7 days** after it was made. An expired or lost code can't be recovered: run the query again for a new one. Unused codes are simply never used.
   - Connecting with it: the owner types it in the desk's Sync panel (step 6). A wrong code, a used one and an expired one all get "That install code isn't valid, has expired or has been used."
   - After **10 failed tries in an hour** for the same owner email (wrong code, wrong password), `connect-desk` refuses with "Too many tries. Wait an hour and try again." Every try is recorded (`app_private.connect_attempts`).

5. **Give the desk its settings.** Create `lodging_pos/secrets.json` (untracked; `.gitignore` blocks `secrets*.json`) with the project URL and the **anon** key (Dashboard → Project Settings → API):

   ```json
   {
     "SUPABASE_URL": "https://<your-project-ref>.supabase.co",
     "SUPABASE_ANON_KEY": "<anon key>"
   }
   ```

   Run and build with it:

   ```bash
   flutter run -d windows --dart-define-from-file=secrets.json
   ```

   ```bash
   flutter build windows --release --dart-define-from-file=secrets.json
   ```

   Without it the app works as before and the pill says "Sync not set up".

6. **Connect the desk.** The owner signs in on the desk, clicks the sync pill, and enters the install code, their email and their desk password. The first upload starts at once; keep the desk on until the pill says "Online".

## Tests

- `test/core/sync/` runs the engine and the cloud-first writes against `FakeCloud` (`test/helpers/fake_cloud.dart`), which keeps the cloud's rules.
- `supabase/tests/` (pgTAP) runs the real migrations on a local Supabase in CI (job `cloud`): who can read and write, the sync functions, first-decision-wins, the mirrored rules. Locally it needs Docker (`npx supabase@2.121.0 db start`, then `npx supabase@2.121.0 test db`).
