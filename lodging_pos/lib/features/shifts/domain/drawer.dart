/// The cash drawer as one running ledger across shifts (FD-11, Story B).
/// Pure Dart.
///
/// UB40 has one drawer and one receptionist; cash stays in the drawer
/// between shifts and the float is whatever is left. The desk has one open
/// shift at a time, so every shift, a supervisor's too, is a link in one
/// chain:
///
/// - **Anchors** are counts: the starting cash (counted by the supervisor or
///   owner before the first shift), every closing count, and (Story B2)
///   every drawer check and collection.
/// - A shift's **opening float** is the latest anchor's balance: never typed,
///   never shown to the receptionist.
/// - A float that isn't the count before it is a **break** in the chain (only
///   an edited database, or shifts from before the chain, have one).
library;

import '../../../core/clock/nairobi.dart';
import '../../../core/money/kes.dart';
import 'shift_close.dart' as close;
import 'shift_close.dart'
    show closeReasonError, countError, countMatches, countAgainMessage;
import 'shift_rules.dart' show VoidedAfterClose;

enum AnchorKind { start, close, check, collect }

/// A count the drawer's balance starts again from.
final class DrawerAnchor {
  const DrawerAnchor({
    required this.id,
    required this.kind,
    required this.at,
    required this.counted,
    this.removed = 0,
    this.countedBy = '',
    this.shiftId,
  });

  /// The shift's id for a close, else the drawer event's.
  final String id;
  final AnchorKind kind;

  /// UTC.
  final DateTime at;
  final int counted;

  /// Cash taken away at a collection (Story B2).
  final int removed;

  /// Who counted, by full name (the closer at a close), where it's shown:
  /// Today's "Last count … · Mary". Empty where nobody reads it.
  final String countedBy;

  /// The shift a check or collection was counted during, if any.
  final String? shiftId;

  /// What the drawer holds after it.
  int get balance => counted - removed;
}

/// The latest of [anchors] (a later one wins a tie), or null before the
/// starting cash is counted.
DrawerAnchor? openingFloatFrom(Iterable<DrawerAnchor> anchors) {
  DrawerAnchor? latest;
  for (final a in anchors) {
    if (latest == null || !a.at.isBefore(latest.at)) latest = a;
  }
  return latest;
}

/// What the drawer should hold now: the last count between shifts, or
/// during a shift its float plus its net cash. Null before any count.
int? drawerExpectedNow({
  required int? latest,
  int? openFloat,
  int openCashNet = 0,
}) => openFloat != null ? openFloat + openCashNet : latest;

/// Cash in or out of the drawer: + a cash payment, − a cash refund paid
/// out. Voided ones are left out by the caller.
final class CashMove {
  const CashMove({required this.at, required this.amount});

  /// UTC.
  final DateTime at;
  final int amount;
}

/// What the drawer should hold at [at]: [anchor]'s balance plus the cash
/// that moved after it, up to [at] (B2: a check or collection mid-shift is
/// an anchor too, so later cash adds to its count).
int expectedAt({
  required DrawerAnchor anchor,
  required Iterable<CashMove> moves,
  required DateTime at,
}) =>
    anchor.balance +
    moves
        .where((m) => m.at.isAfter(anchor.at) && !m.at.isAfter(at))
        .fold(0, (sum, m) => sum + m.amount);

/// Today's "Drawer should hold" (v2 PR 9a), the same on the desk and the
/// phone: [amount] at now and the count it starts from.
final class DrawerHold {
  const DrawerHold({required this.amount, required this.lastCount});

  final int amount;
  final DrawerAnchor lastCount;
}

/// The open shift as Today's drawer figure needs it: its float and its
/// own cash in and out, voided ones left out.
final class OpenShiftCash {
  const OpenShiftCash({
    required this.shiftId,
    required this.float,
    required this.moves,
  });

  final String shiftId;
  final int float;
  final List<CashMove> moves;
}

/// What the drawer should hold at [now], exactly as the desk works it out
/// (`ShiftRepository.expectedNow`): with no shift open, the latest of
/// [anchors]; with [open], its float plus its cash, or, after a check or
/// collection during it, that count plus the shift's cash after it. Null
/// before the starting cash.
DrawerHold? drawerHold({
  required Iterable<DrawerAnchor> anchors,
  OpenShiftCash? open,
  required DateTime now,
}) {
  final last = openingFloatFrom(anchors);
  if (last == null) return null;
  if (open == null) return DrawerHold(amount: last.balance, lastCount: last);
  final mid = openingFloatFrom([
    for (final a in anchors)
      if (a.shiftId == open.shiftId) a,
  ]);
  return DrawerHold(
    amount: mid == null
        ? open.float + open.moves.fold(0, (sum, m) => sum + m.amount)
        : expectedAt(anchor: mid, moves: open.moves, at: now),
    lastCount: last,
  );
}

/// `Last count today 09:15 · Mary`, `Last count Tue 14:10 · Mary`, or with
/// the date (`Tue 24 Nov 14:10`) once the count is a week old.
String lastCountLine(DrawerHold hold, {required DateTime now}) {
  final at = hold.lastCount.at;
  final when = formatWhen(at, now: now).startsWith('today ')
      ? formatWhen(at, now: now)
      : now.difference(at) < const Duration(days: 6)
      ? formatWeekdayTime(at)
      : '${formatDayDate(at)} ${formatTime(at)}';
  final name = hold.lastCount.countedBy.trim().split(RegExp(r'\s+')).first;
  return name.isEmpty ? 'Last count $when' : 'Last count $when · $name';
}

// ── Drawer checks and collections (B2) ───────────────────────────────────

enum DrawerCountKind {
  check('check'),
  collect('collect');

  const DrawerCountKind(this.code);
  final String code;
}

/// A drawer count's rule refused it; [message] is shown to the counter.
class DrawerCountProblem implements Exception {
  const DrawerCountProblem(this.message);
  final String message;

  @override
  String toString() => message;
}

/// What a drawer check or collection records: the counts and whether it
/// needs review.
final class DrawerCount {
  const DrawerCount({
    required this.firstCount,
    required this.counted,
    required this.needsReview,
    this.note,
  });

  final int firstCount;
  final int counted;
  final bool needsReview;
  final String? note;
}

/// A drawer check's or collection's count, blind, as at close: a first
/// count that matches [expected] is recorded; one that doesn't needs one
/// [recount]; a recount that doesn't match needs [note] and is recorded for
/// review. There is never a third count, nor a recount after a match.
DrawerCount drawerCountOf({
  required int expected,
  required int firstCount,
  int? recount,
  String? note,
  int tolerance = 0,
}) {
  if (countError(firstCount) case final p?) throw DrawerCountProblem(p);
  if (recount != null) {
    if (countError(recount) case final p?) throw DrawerCountProblem(p);
  }
  bool matches(int c) =>
      countMatches(c, expected: expected, tolerance: tolerance);
  if (matches(firstCount)) {
    if (recount != null) {
      throw const DrawerCountProblem(
        'The first count matched: there is nothing to recount.',
      );
    }
    return DrawerCount(
      firstCount: firstCount,
      counted: firstCount,
      needsReview: false,
    );
  }
  if (recount == null) throw const DrawerCountProblem(countAgainMessage);
  if (matches(recount)) {
    return DrawerCount(
      firstCount: firstCount,
      counted: recount,
      needsReview: false,
    );
  }
  if (closeReasonError(note ?? '') case final p?) throw DrawerCountProblem(p);
  return DrawerCount(
    firstCount: firstCount,
    counted: recount,
    needsReview: true,
    note: note!.trim(),
  );
}

/// Where a drawer count that was left (auto-lock, a crash, a sign-out)
/// starts again.
enum DrawerStage { recount, reason }

/// A drawer count that missed and was never finished (decision 6): the
/// next count of the drawer resumes from it, so a miss is never followed
/// by a fresh first count.
final class PendingDrawerCount {
  const PendingDrawerCount({required this.firstCount, this.recount});

  final int firstCount;
  final int? recount;

  DrawerStage get stage =>
      recount == null ? DrawerStage.recount : DrawerStage.reason;
}

/// The misses (`drawer.count_mismatch`) after [lastAnchor], the drawer's
/// latest count (null before the starting cash), in the order they were
/// recorded ([order]: the audit log's insertion order, never the clock, so
/// two writes in the same millisecond still keep their order): the first
/// is the first count, the second the recount; anything after them never
/// counts. Null when nothing missed since.
PendingDrawerCount? pendingDrawerCount({
  required int? lastAnchor,
  required Iterable<({int order, int count})> misses,
}) {
  final since = [
    for (final m in misses)
      if (lastAnchor == null || m.order > lastAnchor) m,
  ]..sort((a, b) => a.order.compareTo(b.order));
  if (since.isEmpty) return null;
  return PendingDrawerCount(
    firstCount: since.first.count,
    recount: since.length > 1 ? since[1].count : null,
  );
}

/// Null if [removed] can be taken away at a collection that counted
/// [counted].
String? removedError(int? removed, {required int counted}) {
  if (removed == null) return 'Enter the cash taken away.';
  if (removed < 0) return 'The amount can’t be negative.';
  if (removed > counted) return 'You can’t take away more than you counted.';
  return null;
}

// ── The chain ────────────────────────────────────────────────────────────

/// A shift as the chain reads it.
final class ChainShift {
  const ChainShift({
    required this.id,
    required this.userName,
    required this.openedAt,
    required this.openingFloat,
    this.userId,
    this.closedAt,
    this.expectedCash,
    this.firstCount,
    this.counted,
    this.needsReview = false,
    this.note,
    this.closedByName,
    this.expectedPaybill,
    this.cashTaken,
    this.voided = const VoidedAfterClose(cash: 0, paybill: 0),
    this.afterRestore = false,
  });

  final String id;
  final String userName;

  /// Open when a restore was caught up, beside the shift taking money
  /// (story/desk-db-guards-4): its close is never a count the drawer starts
  /// again from.
  final bool afterRestore;

  /// The shift's user (reports group by it, PR 10b); null where unknown.
  final String? userId;
  final DateTime openedAt;
  final int openingFloat;

  // Set once closed.
  final DateTime? closedAt;
  final int? expectedCash;
  final int? firstCount;
  final int? counted;
  final bool needsReview;
  final String? note;

  /// Who closed it (full name).
  final String? closedByName;

  /// Net M-Pesa, as stored at the close.
  final int? expectedPaybill;

  /// Net cash taken in the shift (payments less cash refunds paid out).
  final int? cashTaken;

  /// Its payments voided after it closed (BR-11).
  final VoidedAfterClose voided;
}

/// The starting cash, as counted by the supervisor or owner.
final class DrawerStartRecord {
  const DrawerStartRecord({
    required this.id,
    required this.at,
    required this.counted,
    required this.by,
    this.present,
  });

  final String id;
  final DateTime at;
  final int counted;

  /// The counter's full name.
  final String by;

  /// The receptionist who co-signed it (from its `drawer.start` audit
  /// entry, PR 7b), if any.
  final String? present;
}

/// A drawer check or collection as the chain reads it.
final class DrawerCountRecord {
  const DrawerCountRecord({
    required this.id,
    required this.kind,
    required this.at,
    required this.expected,
    required this.firstCount,
    required this.counted,
    required this.by,
    required this.present,
    this.removed = 0,
    this.needsReview = false,
    this.note,
  });

  final String id;
  final DrawerCountKind kind;
  final DateTime at;
  final int expected;
  final int firstCount;
  final int counted;

  /// The counter's and the present receptionist's full names.
  final String by;
  final String present;
  final int removed;
  final bool needsReview;
  final String? note;
}

/// One step of the chain, for the Cash screen.
sealed class ChainEntry {
  const ChainEntry(this.at);

  /// UTC.
  final DateTime at;
  String get title;
  String get detail;

  /// Unique in the chain: `start.<id>`, `open.<shift>`, `close.<shift>`,
  /// `check.<id>`, `collect.<id>`.
  String get key;

  /// At the same moment, a close comes after its opening and the starting
  /// cash before the first opening.
  int get rank => switch (this) {
    DrawerStarted() => 0,
    ShiftOpenedEntry() => 1,
    DrawerCountEntry() => 2,
    ShiftClosedEntry() => 3,
  };
}

/// The chain's order, newest first: by time, then [ChainEntry.rank], then
/// [ChainEntry.key], so every entry has one place (History's keyset paging
/// relies on it).
int compareChain(ChainEntry a, ChainEntry b) =>
    compareChainKeys((a.at, a.rank, a.key), (b.at, b.rank, b.key));

/// [compareChain] on an entry's (time, rank, key).
int compareChainKeys((DateTime, int, String) a, (DateTime, int, String) b) {
  final byTime = b.$1.compareTo(a.$1);
  if (byTime != 0) return byTime;
  final byRank = b.$2 - a.$2;
  if (byRank != 0) return byRank;
  return b.$3.compareTo(a.$3);
}

final class DrawerStarted extends ChainEntry {
  const DrawerStarted(
    super.at, {
    required this.counted,
    required this.by,
    this.id = '',
    this.present,
  });

  final String id;
  final int counted;
  final String by;

  /// The co-signing receptionist's full name, if any.
  final String? present;

  @override
  String get key => 'start.$id';

  @override
  String get title => 'Starting cash counted';

  @override
  String get detail => '${formatKes(counted)} · by $by';
}

final class ShiftOpenedEntry extends ChainEntry {
  const ShiftOpenedEntry(
    super.at, {
    required this.shiftId,
    required this.userName,
    required this.float,
    required this.anchorBalance,
    this.userId,
  });

  final String shiftId;
  final String userName;

  /// The shift's user, when known (PR 10b).
  final String? userId;
  final int float;

  /// The balance of the count before it; null when there was none.
  final int? anchorBalance;

  bool get isBreak => anchorBalance != float;

  @override
  String get key => 'open.$shiftId';

  @override
  String get title => '$userName opened a shift';

  @override
  String get detail => switch (anchorBalance) {
    null => 'Float ${formatKes(float)}, with no count before it',
    final b when b != float =>
      'Float ${formatKes(float)}, but the drawer should hold ${formatKes(b)}',
    _ => 'Float ${formatKes(float)}',
  };
}

final class ShiftClosedEntry extends ChainEntry {
  const ShiftClosedEntry(
    super.at, {
    required this.shiftId,
    required this.userName,
    required this.expected,
    required this.firstCount,
    required this.counted,
    required this.needsReview,
    this.userId,
    this.note,
    this.closedByName,
    this.paybill,
    this.cashTaken,
    this.voided = const VoidedAfterClose(cash: 0, paybill: 0),
    this.afterRestore = false,
  });

  final String shiftId;
  final String userName;

  /// Closed after a restore (guards-4): shown so, and not a count the
  /// drawer starts again from.
  final bool afterRestore;

  /// The shift's user, when known (PR 10b).
  final String? userId;
  final int expected;
  final int firstCount;
  final int counted;
  final bool needsReview;
  final String? note;

  /// Who closed it (full name); the shift's own user, or someone else.
  final String? closedByName;

  /// Net M-Pesa and net cash taken in the shift.
  final int? paybill;
  final int? cashTaken;

  /// Its payments voided after it closed; the figures above never change.
  final VoidedAfterClose voided;

  /// Counted − expected: negative is short.
  int get gap => counted - expected;

  @override
  String get key => 'close.$shiftId';

  bool get matchedOnRecount => close.matchedOnRecount(
    firstCount: firstCount,
    counted: counted,
    needsReview: needsReview,
  );

  @override
  String get title => '$userName closed the shift';

  @override
  String get detail =>
      'Expected ${formatKes(expected)} · counted ${formatKes(counted)} · '
      '${close.varianceLabel(gap)}';
}

/// A drawer check or a collection, in the chain.
sealed class DrawerCountEntry extends ChainEntry {
  DrawerCountEntry(this.record) : super(record.at);

  final DrawerCountRecord record;

  /// Counted − expected: negative is short.
  int get gap => record.counted - record.expected;
  bool get needsReview => record.needsReview;
  String? get note => record.note;

  @override
  String get key => '${record.kind.code}.${record.id}';
  bool get matchedOnRecount => close.matchedOnRecount(
    firstCount: record.firstCount,
    counted: record.counted,
    needsReview: record.needsReview,
  );

  String get _counts =>
      'Expected ${formatKes(record.expected)} · counted '
      '${formatKes(record.counted)} · ${close.varianceLabel(gap)}';
}

final class DrawerChecked extends DrawerCountEntry {
  DrawerChecked(super.record);

  @override
  String get title =>
      '${record.by} checked the drawer, ${record.present} present';

  @override
  String get detail => _counts;
}

final class CashCollected extends DrawerCountEntry {
  CashCollected(super.record);

  @override
  String get title => '${record.by} collected cash, ${record.present} present';

  @override
  String get detail =>
      '$_counts · ${formatKes(record.removed)} taken, '
      '${formatKes(record.counted - record.removed)} left';
}

/// What happened between the last collection and the one before it, for
/// the collector's "Show the week's figures".
final class WeekSummary {
  const WeekSummary({
    required this.closes,
    required this.checks,
    required this.reviews,
    required this.recountMatches,
    required this.entries,
  });

  final int closes;
  final int checks;

  /// Closes and checks that need review.
  final int reviews;
  final int recountMatches;

  /// Those entries, newest first.
  final List<ChainEntry> entries;
}

/// The entries between the newest collection in [chain] (newest first) and
/// the one before it (or the start of the chain).
WeekSummary sinceLastCollection(List<ChainEntry> chain) {
  final newest = chain.indexWhere((e) => e is CashCollected);
  final rest = chain.skip(newest + 1).toList();
  final previous = rest.indexWhere((e) => e is CashCollected);
  final week = previous < 0 ? rest : rest.take(previous).toList();
  bool review(ChainEntry e) => switch (e) {
    ShiftClosedEntry(:final needsReview) => needsReview,
    DrawerCountEntry(:final needsReview) => needsReview,
    _ => false,
  };
  bool onRecount(ChainEntry e) => switch (e) {
    ShiftClosedEntry(:final matchedOnRecount) => matchedOnRecount,
    DrawerCountEntry(:final matchedOnRecount) => matchedOnRecount,
    _ => false,
  };
  return WeekSummary(
    closes: week.whereType<ShiftClosedEntry>().length,
    checks: week.whereType<DrawerChecked>().length,
    reviews: week.where(review).length,
    recountMatches: week.where(onRecount).length,
    entries: week,
  );
}

/// The drawer's history, newest first: the starting cash, then each
/// shift's opening (checked against the count before it) and close, and
/// (B2) every drawer check and collection.
List<ChainEntry> drawerChain({
  required List<ChainShift> shifts,
  required List<DrawerStartRecord> starts,
  List<DrawerCountRecord> counts = const [],
}) {
  final anchors = [
    for (final s in starts)
      DrawerAnchor(
        id: s.id,
        kind: AnchorKind.start,
        at: s.at,
        counted: s.counted,
      ),
    for (final c in counts)
      DrawerAnchor(
        id: c.id,
        kind: c.kind == DrawerCountKind.check
            ? AnchorKind.check
            : AnchorKind.collect,
        at: c.at,
        counted: c.counted,
        removed: c.removed,
      ),
    for (final s in shifts)
      if (s.closedAt != null && !s.afterRestore)
        DrawerAnchor(
          id: s.id,
          kind: AnchorKind.close,
          at: s.closedAt!,
          counted: s.counted!,
        ),
  ];
  final entries = <ChainEntry>[
    for (final s in starts)
      DrawerStarted(
        s.at,
        id: s.id,
        counted: s.counted,
        by: s.by,
        present: s.present,
      ),
    for (final c in counts)
      c.kind == DrawerCountKind.check ? DrawerChecked(c) : CashCollected(c),
    for (final s in shifts) ...[
      ShiftOpenedEntry(
        s.openedAt,
        shiftId: s.id,
        userName: s.userName,
        userId: s.userId,
        float: s.openingFloat,
        anchorBalance: openingFloatFrom([
          for (final a in anchors)
            if (a.id != s.id && !a.at.isAfter(s.openedAt)) a,
        ])?.balance,
      ),
      if (s.closedAt case final closedAt?)
        ShiftClosedEntry(
          closedAt,
          shiftId: s.id,
          userName: s.userName,
          userId: s.userId,
          expected: s.expectedCash!,
          firstCount: s.firstCount!,
          counted: s.counted!,
          needsReview: s.needsReview,
          note: s.note,
          closedByName: s.closedByName,
          paybill: s.expectedPaybill,
          cashTaken: s.cashTaken,
          voided: s.voided,
          afterRestore: s.afterRestore,
        ),
    ],
  ];
  return entries..sort(compareChain);
}
