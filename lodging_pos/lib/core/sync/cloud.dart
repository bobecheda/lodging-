/// What this desk asks of the cloud (supabase/migrations, docs/sync.md).
/// `SupabaseCloud` talks to Supabase; tests use `FakeCloud`, which keeps
/// the same rules.
///
/// Two sign-ins: the desk's own (a device account, used for everything the
/// desk writes) and, while the owner is at the desk, the owner's (decisions
/// and prices, which are the owner's to write).
library;

import 'desk_behind.dart';

export 'desk_behind.dart' show DeskCloudState;

/// One synced row as the cloud takes it: the table and the row's columns
/// (snake_case, times as ISO-8601 UTC strings).
final class CloudRow {
  const CloudRow(this.table, this.row);

  final String table;
  final Map<String, Object?> row;

  Map<String, Object?> toJson() => {'table': table, 'row': row};
}

/// The desk's cloud sign-in, from connect-desk. The secret lives only in
/// the Windows user's protected storage.
final class DeskCredentials {
  const DeskCredentials({required this.email, required this.secret});

  final String email;
  final String secret;
}

/// What connect-desk needs.
final class ConnectRequest {
  const ConnectRequest({
    required this.reconnect,
    required this.installCode,
    required this.ownerEmail,
    required this.ownerPassword,
    required this.ownerUserId,
    required this.deviceId,
  });

  /// "Reconnect this desk": the owner's sign-in stands in for a code.
  final bool reconnect;
  final String? installCode;
  final String ownerEmail;
  final String ownerPassword;
  final String ownerUserId;
  final String deviceId;
}

/// The desk's heartbeat (`desk_status`), every ~5 minutes.
final class DeskHeartbeat {
  const DeskHeartbeat({
    required this.pending,
    required this.lastPushAt,
    required this.problem,
    required this.appVersion,
    this.clockOffsetSeconds,
    this.voidsHeld = 0,
  });

  final int pending;
  final DateTime? lastPushAt;
  final String? problem;
  final String appVersion;

  /// The PC's clock minus the server's (positive: the PC is fast), from the
  /// last pull; null before the first.
  final int? clockOffsetSeconds;

  /// Void rows the cloud refused, held on the desk (AD-7): the owner's
  /// phone says so, since its figures still count what they void.
  final int voidsHeld;
}

/// One row the pull brought: an owner's decision, a category's price (id,
/// `price_per_night`, `price_updated_at` only) or another device's audit
/// row, with its `server_seq`.
final class PulledRow {
  const PulledRow(this.table, this.seq, this.row);

  final String table;
  final int seq;
  final Map<String, Object?> row;
}

/// A page of the pull, oldest first.
final class PullPage {
  const PullPage({
    required this.serverTime,
    required this.rows,
    required this.more,
  });

  /// The server's clock when it answered.
  final DateTime serverTime;
  final List<PulledRow> rows;

  /// More rows wait after this page.
  final bool more;
}

/// One category's new price, over the price the owner started from.
final class PriceEdit {
  const PriceEdit({
    required this.categoryId,
    required this.expected,
    required this.price,
  });

  final String categoryId;
  final int expected;
  final int price;

  Map<String, Object?> toJson() => {
    'category_id': categoryId,
    'expected': expected,
    'price': price,
  };
}

/// The answer to [Cloud.changePrices].
sealed class PriceChangeAnswer {
  const PriceChangeAnswer();
}

final class PricesChanged extends PriceChangeAnswer {
  const PricesChanged();
}

/// A category's price moved on before this edit: nothing was saved.
final class PriceMovedOn extends PriceChangeAnswer {
  const PriceMovedOn({
    required this.categoryId,
    required this.currentPrice,
    required this.changedAt,
    required this.changedOn,
  });

  final String categoryId;
  final int currentPrice;
  final DateTime changedAt;

  /// `desk`, `phone`, or null when the cloud doesn't know.
  final String? changedOn;
}

/// A category isn't in the cloud yet (its push hasn't arrived).
final class PriceCategoryMissing extends PriceChangeAnswer {
  const PriceCategoryMissing();
}

/// The answer to an owner decision or a withdrawal.
sealed class CloudDecision {
  const CloudDecision();
}

/// Written (or this same decision was written already: a retry).
final class Decided extends CloudDecision {
  const Decided();
}

/// Someone decided first; the first decision stands.
final class AlreadyDecided extends CloudDecision {
  const AlreadyDecided({
    required this.decision,
    required this.decidedByName,
    required this.decidedAt,
  });

  /// `approved` or `rejected`.
  final String decision;
  final String? decidedByName;
  final DateTime decidedAt;
}

/// The price request was withdrawn first.
final class AlreadyWithdrawn extends CloudDecision {
  const AlreadyWithdrawn();
}

/// The category's price in the cloud is no longer the one asked against.
final class StaleInCloud extends CloudDecision {
  const StaleInCloud(this.currentPrice);
  final int currentPrice;
}

/// The row being decided isn't in the cloud (its push hasn't arrived).
final class MissingInCloud extends CloudDecision {
  const MissingInCloud();
}

/// The cloud can't be reached: no internet, a timeout, the server down.
/// The work waits and is tried again.
final class CloudOffline implements Exception {
  const CloudOffline([this.reason]);
  final String? reason;

  @override
  String toString() => 'Offline${reason == null ? '' : ': $reason'}';
}

/// The cloud refused the request: a rule, a check, a permission. Trying
/// again won't help until something changes. [index] is the refused row's
/// position in the batch, when the cloud names one.
final class CloudRefused implements Exception {
  const CloudRefused(this.message, {this.index});
  final String message;
  final int? index;

  @override
  String toString() => message;
}

/// A sign-in was refused: wrong email or password, or a missing account.
final class CloudSignInRefused implements Exception {
  const CloudSignInRefused(this.message);
  final String message;

  @override
  String toString() => message;
}

/// What the cloud holds from one desk (story/restore-cloud-check): its
/// newest audit entry and its highest receipt number, payments and refund
/// payouts alike. Null where it has none.
final class DeskInCloud {
  const DeskInCloud({this.lastAuditAt, this.lastReceipt});

  final DateTime? lastAuditAt;
  final String? lastReceipt;
}

/// Why the cloud refused a catch-up code (story/desk-db-guards-3).
enum CatchUpCodeProblem {
  /// Not the code: [CatchUpCodeRefused.triesLeft] more tries.
  wrong,

  /// Older than [catchUpCodeLife].
  expired,

  /// Used already, or killed by [catchUpCodeTries] wrong tries.
  used,

  /// No code was made for this desk.
  none,
}

/// How long a catch-up code lasts, and how many wrong tries kill it
/// (`new_catch_up_code`, `desk_catch_up`).
const catchUpCodeLife = Duration(minutes: 30);
const catchUpCodeTries = 5;

/// The cloud refused the technician's one-time code: nothing was opened.
final class CatchUpCodeRefused implements Exception {
  const CatchUpCodeRefused(this.problem, {this.triesLeft = 0});

  final CatchUpCodeProblem problem;
  final int triesLeft;

  @override
  String toString() => 'Catch-up code refused: ${problem.name}';
}

/// A dead disk's desk, taken back by a fresh install (connect-desk,
/// `restore`): the old device id, a new key for it, and the owner's desk
/// user id.
final class RestoredDesk {
  const RestoredDesk({
    required this.credentials,
    required this.deviceId,
    required this.ownerUserId,
  });

  final DeskCredentials credentials;
  final String deviceId;
  final String ownerUserId;
}

abstract interface class Cloud {
  /// connect-desk (connect or reconnect). Throws [CloudOffline] or
  /// [CloudRefused] (with the owner-facing reason).
  Future<DeskCredentials> connectDesk(ConnectRequest request);

  // ── The desk's sign-in ─────────────────────────────────────────────────

  Future<void> signInDesk(DeskCredentials credentials);
  bool get deskSignedIn;
  Future<bool> firstUploadDone();

  /// The first upload, desk part (a snapshot; batches may repeat).
  Future<int> importDeskRows(List<CloudRow> rows);

  /// The outbox, in order, all or nothing per call.
  Future<int> pushChanges(List<CloudRow> rows);

  Future<CloudDecision> withdrawPriceRequest({
    required String requestId,
    required String by,
    required String? reason,
    required DateTime at,
  });

  Future<void> heartbeat(DeskHeartbeat heartbeat);

  /// What the owner's side wrote after [after] (`server_seq`), oldest
  /// first, at most [limit] rows.
  Future<PullPage> pullChanges(int after, {required int limit});

  /// What the cloud holds from this desk (`desk_cloud_state`, the desk's own
  /// sign-in): the ids of its newest audit rows, its highest receipt number
  /// and its open shift (story/desk-db-guards-2).
  Future<DeskCloudState> deskCloudState();

  // ── Catching up (story/desk-db-guards-3) ───────────────────────────────

  /// Opens a catch-up with the technician's one-time [code] (the desk's
  /// sign-in): the code is used up, and for a while [ownRows] answers.
  /// Asking again with the same code while that catch-up is open answers
  /// the same (a retry). Throws [CatchUpCodeRefused].
  Future<void> openCatchUp(String code);

  /// While a catch-up is open: up to [limit] rows of [table] (one of
  /// `SyncStore.deskTables` or `ownerTables`) after key [after], in key
  /// order, as the cloud holds them: every row of the table, but of
  /// `audit_log` this desk's only, and of `users` never a password.
  /// Refused otherwise.
  Future<List<Map<String, Object?>>> ownRows(
    String table, {
    String? after,
    required int limit,
  });

  /// Closes the open catch-up (it also closes by itself after a while).
  Future<void> finishCatchUp();

  /// A fresh install takes back a dead disk's desk (connect-desk,
  /// `restore`): the owner's email and cloud password and the technician's
  /// [code], which names the desk. The code is used up and a catch-up is
  /// opened for that desk; its account gets a new key. Throws
  /// [CloudSignInRefused] (the email or password), [CatchUpCodeRefused],
  /// [CloudOffline] or [CloudRefused].
  Future<RestoredDesk> restoreDesk({
    required String code,
    required String ownerEmail,
    required String ownerPassword,
  });

  // ── The owner's sign-in ────────────────────────────────────────────────

  Future<void> signInOwner(String email, String password);
  bool get ownerSignedIn;
  Future<void> signOutOwner();

  /// What the cloud holds from desk [deviceId], read with the owner's
  /// sign-in (the owner reads every synced table). Refused with
  /// [CloudRefused] if the signed-in account isn't the owner's, so a
  /// restore is never judged on rows it couldn't see.
  Future<DeskInCloud> deskInCloud(String deviceId);

  /// Records that the owner's password is changing (owner-app-3), before
  /// it changes; answers the server's time of the change. A retry with
  /// the same [id] answers the first time.
  Future<DateTime> recordPasswordChange({
    required String id,
    required String deviceId,
  });

  /// Sets the signed-in owner's cloud password.
  Future<void> updateOwnerPassword(String password);

  /// The first upload, owner part: decisions made before connecting.
  Future<int> importOwnerRows(String deviceId, List<CloudRow> rows);
  Future<void> finishFirstUpload(String deviceId);

  /// {category id: price}: the first upload's prices, as they are.
  Future<void> setPrices(Map<String, int> prices, DateTime at);

  /// The owner's price edit: saved only if every category still has its
  /// [PriceEdit.expected] price (all or nothing).
  Future<PriceChangeAnswer> changePrices(
    List<PriceEdit> edits,
    DateTime at, {
    required String deviceId,
  });

  Future<CloudDecision> decideRefund({
    required String id,
    required String refundId,
    required String decision,
    required String? note,
    required DateTime at,
    required String deviceId,
  });

  /// Story B3: approves or rejects a shift close or drawer count that
  /// needs review, first decision wins. [asOwner]: with the owner's
  /// sign-in; otherwise with the desk's, for the supervisor [decidedBy].
  Future<CloudDecision> decideCashReview({
    required String id,
    required String targetType,
    required String targetId,
    required String decision,
    required String? reason,
    required String decidedBy,
    required bool asOwner,
    required DateTime at,
    required String deviceId,
  });

  Future<CloudDecision> decidePriceRequest({
    required String id,
    required String requestId,
    required String decision,
    required String? note,
    required DateTime at,
    required String deviceId,
  });

  /// Lets go of both sign-ins and the connections.
  Future<void> close();
}
