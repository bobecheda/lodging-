# Go-live rehearsal (on the dev project)

One full run of `docs/go-live.md` against the **dev** project before the real one: the dev cloud and a desk start empty, exactly as UB40 will, and the new cloud parts (desk database guards 3 and 4) are deployed on the way. It also drills a dead disk, which checks `connect-desk`'s restore mode. Decided 3 Dec 2026 (option A); the deploys of guards-3 and guards-4 to dev are folded in here.

**Who runs what:** Bobe runs every command and SQL below, from a terminal and the dashboard. Nothing here is run by Claude Code. The database password is never typed into a file or a chat: set it in your own terminal when the CLI asks for it.

**What it destroys:** every row in the dev cloud (all of it is test data), and this desk's data folders, which are **moved aside, not deleted**. Nothing touches production.

Tick each box as you go.

## 0. Before

- [ ] PR #63 (guards-4), 9b and this PR are merged; `main` is green in CI.
- [ ] Which PC is the rehearsal desk: preferably the **second PC** (closest to UB40: no Flutter, no dev folders). If it is this PC, close every `flutter run` first; the desk you rehearse with is a release build (step 3), never `flutter run`.
- [ ] The owner's phone (or yours) with USB debugging, for the APK.
- [ ] An hour, and a receipt printer if you want rows 2, 5 and 7 of the smoke test to print.

## 1. The dev cloud: migrations and connect-desk (CLI, repo root, on `main`)

```bash
git checkout main
```

```bash
git pull --ff-only
```

Check the CLI is linked to **dev**: the ● row has the reference ID `ptbsemrznqrggxpfbbhn` (in the dashboard it is named "bobecheda's Project", organisation "UB40 LODGING"):

```bash
npx supabase@2.121.0 projects list
```

```bash
npx supabase@2.121.0 db push
```

- [ ] It lists only what dev hasn't had yet: `20261208000000_catch_up` and `20261209000000_restore_clashes` (and `20261128000000_desk_cloud_state` if that never went to dev). Applied with no error.
- [ ] SQL Editor (dev): all 17 are recorded, the last two being the ones above:

  ```sql
  select version from supabase_migrations.schema_migrations order by version;
  ```

```bash
npx supabase@2.121.0 functions deploy connect-desk --no-verify-jwt --use-api
```

- [ ] Dashboard → Edge Functions → `connect-desk`: deployed just now, "Verify JWT" **off**. This version has the `restore` mode a dead disk uses (step 6).
- [ ] Advisors → Security Advisor → refresh: nothing beyond the expected list in `docs/go-live.md`, step 2.

## 2. Empty the dev cloud (SQL Editor, dev)

**Check the address bar shows `…/project/ptbsemrznqrggxpfbbhn/…`** (the dev project, "bobecheda's Project"), then run this. It can't be undone. The orange "main · PRODUCTION" label next to the project name is Supabase's name for every project's main database branch, not our production: that project doesn't exist until go-live.

```sql
begin;
-- The desks' and the owner's sign-ins, remembered before their rows go.
create temp table reset_accounts on commit drop as
  select auth_user_id as id from app_private.devices
  union
  select auth_user_id from app_private.owner;

truncate table
  public.audit_log, public.voids, public.refund_decisions,
  public.price_decisions, public.owner_password_changes, public.refunds,
  public.stay_charges, public.payments, public.stays, public.shifts,
  public.drawer_events, public.cash_reviews,
  public.housekeeping_tasks, public.inventory_movements,
  public.inventory_items, public.expenses, public.price_requests,
  public.guests, public.beds, public.rooms, public.bed_categories,
  public.housekeepers, public.settings, public.users, public.desk_status,
  app_private.devices, app_private.install_codes, app_private.owner,
  app_private.price_changes, app_private.connect_attempts,
  app_private.catch_up_codes
  cascade;

delete from auth.users where id in (select id from reset_accounts);
alter sequence public.sync_seq restart;
commit;
```

What each part clears:

| Part | What goes |
|---|---|
| `audit_log` | Every audit entry sent by any desk or the phone. |
| `stays`, `stay_charges`, `payments`, `refunds`, `refund_decisions`, `voids` | The money and the stays, the owner's refund decisions, the voids. |
| `shifts`, `drawer_events`, `cash_reviews` | Shifts, starting cash, drawer checks and collections, and the review decisions on them. |
| `price_requests`, `price_decisions`, `app_private.price_changes` | Supervisors' price requests, the owner's decisions, the record of direct price edits. |
| `guests`, `users`, `housekeepers`, `housekeeping_tasks` | Guests, staff (no passwords: the cloud never has any), housekeepers and cleaning tasks. |
| `rooms`, `beds`, `bed_categories`, `settings` | The lodging's setup: the next first run starts from the desk's seed. |
| `inventory_items`, `inventory_movements`, `expenses` | Empty today (not built yet); cleared so nothing is left behind. |
| `owner_password_changes` | The phone's record of the owner's password changes. |
| `desk_status` | The desk's heartbeat ("Desk online" on the phone). |
| `app_private.devices`, `app_private.owner` + `auth.users` | The connected desks and the owner, and their cloud sign-ins: the owner's email can be used again. |
| `app_private.install_codes`, `app_private.catch_up_codes` | Unused install codes and technician codes. |
| `app_private.connect_attempts` | The "too many tries" counter. |
| `sync_seq` | The pull counter, back to 1: a fresh desk pulls from the start. |

- [ ] Both counts are 0:

  ```sql
  select (select count(*) from public.users) as users,
         (select count(*) from app_private.devices) as desks;
  ```

## 3. The builds (this PC, `lodging_pos`, on `main`)

Built with `secrets.json` (dev), never `secrets.prod.json`:

```powershell
flutter build windows --release --dart-define-from-file=secrets.json --dart-define=APP_COMMIT=$(git rev-parse --short HEAD)
```

```powershell
flutter build apk --release -t lib/main_owner.dart --dart-define-from-file=secrets.json
```

- [ ] Copy `build\windows\x64\runner\Release` whole to the rehearsal desk as `C:\UB40\Desk` (on the second PC), or `C:\UB40-rehearsal\Desk` if it is this PC. Started only from there.

## 4. Empty the desk (PowerShell on the rehearsal desk, app closed)

Moved aside, not deleted. The first folder holds the database, its upgrade copies, the backups and the desk's cloud secret; the second the high-water mark's second copy (without moving it the fresh desk refuses with "Database missing").

```powershell
Move-Item "$env:APPDATA\com.lodging\lodging_pos" "$env:USERPROFILE\Desktop\lodging_pos-rehearsal-archive"
```

```powershell
Move-Item "$env:LOCALAPPDATA\com.lodging\lodging_pos" "$env:USERPROFILE\Desktop\lodging_pos-rehearsal-archive\local"
```

- [ ] Both moved, with no error (a "cannot find path" on the second only means that PC never had one).
- [ ] The phone (USB debugging on): `adb` isn't on PATH on this PC, so it is called by its full path. Check the phone is listed as `device` (unlock it and tap Allow if it says `unauthorized`), uninstall the old app ("Unknown package" is fine), then install the new one from `lodging_pos`:

  ```powershell
  & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" devices
  ```

  ```powershell
  & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" uninstall com.lodging.lodging_pos
  ```

  ```powershell
  & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" install -r build\app\outputs\flutter-apk\app-release.apk
  ```

  Without adb: uninstall the app in the phone's settings, copy `app-release.apk` to the phone and open it.

## 5. The runbook, against dev

Make the install code (SQL Editor, dev):

```sql
select app_private.new_install_code();
```

Then `docs/go-live.md` as written, with dev in place of production:

- [ ] Step 4, "On site": every box, from "Windows date, time and time zone" to "Back up now". The sign-in footer shows "database v13" and this commit.
- [ ] Step 5, the smoke test: all 9 rows.
- [ ] Step 6, the phone: every box (mobile data only; swipe away and still signed in; airplane mode).
- [ ] Note anything that read wrong or took too long: that list is the staff test's first agenda.

## 6. A dead disk (checks connect-desk's restore mode)

`docs/backup-restore.md`, "A dead disk", on purpose. Start only when the sync pill says **"Online · synced just now"** with nothing waiting: anything not sent is lost in a real dead disk too.

- [ ] Note the last receipt number and today's open shift (if any) at the desk.
- [ ] Close the desk app. Move its folders aside again, to a second archive:

  ```powershell
  Move-Item "$env:APPDATA\com.lodging\lodging_pos" "$env:USERPROFILE\Desktop\lodging_pos-rehearsal-archive-2"
  ```

  ```powershell
  Move-Item "$env:LOCALAPPDATA\com.lodging\lodging_pos" "$env:USERPROFILE\Desktop\lodging_pos-rehearsal-archive-2\local"
  ```

- [ ] Start the desk: the first-run screen. Choose **Bring this desk back** ("Bring this desk back from the cloud").
- [ ] A wrong code first (any 6 digits): refused, and the screen says so.
- [ ] Technician's code (SQL Editor, dev), then type it with the owner's email and password:

  ```sql
  select app_private.new_catch_up_code();
  ```

- [ ] The desk comes back: the smoke test's stays, receipts, shifts, the drawer chain on Cash, the rooms and prices. The next receipt takes a number **after** the one you noted.
- [ ] Staff come back disabled: the owner signs in, gives the supervisor a new password in Staff; the supervisor does the same for a receptionist, who signs in and changes it.
- [ ] The sync pill: "Online · synced just now". The phone: "Desk online · up to date".
- [ ] Dashboard → Edge Functions → `connect-desk` → Logs: the wrong code and then one successful `restore`.

## 7. After

- [ ] Dev stays as it is now for the staff test (it is a lodging set up exactly as UB40 will be). Before go-live day nothing more is reset on dev.
- [ ] Keep both archives on the Desktop until a week after go-live, then delete them.
- [ ] Tell Claude Code what went wrong or read badly (step 5's list): fixes go in before the tag, with a new rehearsal of whatever they touch.
- [ ] Then `docs/go-live.md` from step 0, on production.
