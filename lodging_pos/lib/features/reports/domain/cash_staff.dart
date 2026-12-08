/// The owner's Cash & staff report (PR 10b, brief "Owner reports (PR 10)",
/// docs/reports.md). Built from the Cash page's own drawer chain and
/// decisions (`drawerChain`, `cashPageOf`), so each shift's expected,
/// counted, gap and decision equal what Cash shows. Pure Dart.
library;

import '../../../core/money/kes.dart';
import '../../shifts/domain/cash_page.dart';
import '../../shifts/domain/cash_review.dart';
import '../../shifts/domain/drawer.dart';
import '../../shifts/domain/shift_close.dart' show varianceLabel;
import 'report_month.dart';

/// A void: who made it (user id) and when.
typedef StaffVoid = ({String by, DateTime at});

/// A refund request: who asked (user id), when, and its amount.
typedef StaffRefundRequest = ({String by, DateTime at, int amount});

/// What Cash & staff is built from.
final class StaffRows {
  const StaffRows({
    required this.chain,
    required this.decisions,
    this.voids = const [],
    this.refundRequests = const [],
    this.names = const {},
  });

  /// The drawer chain, as Cash builds it.
  final List<ChainEntry> chain;

  /// Review decisions by `target_type:target_id`, as Cash keys them.
  final Map<String, ReviewInfo> decisions;
  final List<StaffVoid> voids;
  final List<StaffRefundRequest> refundRequests;

  /// Full names by user id, for the people with no shift in the month.
  final Map<String, String> names;
}

/// How a shift ended.
enum ShiftResult {
  open,
  matched,
  matchedOnRecount,
  approved,
  rejected,
  waiting;

  bool get neededReview =>
      this == approved || this == rejected || this == waiting;
}

/// One shift in a person's list.
final class StaffShift {
  const StaffShift({
    required this.shiftId,
    required this.openedAt,
    required this.result,
    this.closedAt,
    this.expected,
    this.counted,
  });

  final String shiftId;

  /// UTC.
  final DateTime openedAt;
  final DateTime? closedAt;

  /// Null while open.
  final int? expected;
  final int? counted;
  final ShiftResult result;

  /// Counted − expected: negative is short; null while open.
  int? get gap => switch ((expected, counted)) {
    (final e?, final c?) => c - e,
    _ => null,
  };

  /// "Exact", "Exact · on recount", "Short KES 300 · approved",
  /// "Short KES 100 · waiting for review", "Still open".
  String get resultLine {
    final gap = this.gap;
    if (gap == null) return 'Still open';
    final label = varianceLabel(gap);
    return switch (result) {
      ShiftResult.open => 'Still open',
      ShiftResult.matched => label,
      ShiftResult.matchedOnRecount => '$label · on recount',
      ShiftResult.approved => '$label · approved',
      ShiftResult.rejected => '$label · rejected',
      ShiftResult.waiting => '$label · waiting for review',
    };
  }
}

/// One person in the month: they opened a shift, made a void or asked for
/// a refund.
final class StaffPerson {
  const StaffPerson({
    required this.id,
    required this.name,
    required this.shifts,
    this.voids = 0,
    this.refundsRequested = 0,
    this.refundsRequestedAmount = 0,
  });

  /// The user id (or the name, where the chain has no id).
  final String id;

  /// Full name.
  final String name;

  /// Opened in the month, oldest first.
  final List<StaffShift> shifts;

  /// Voids they made in the month (by the void's date).
  final int voids;

  /// Refunds they requested in the month, and their total.
  final int refundsRequested;
  final int refundsRequestedAmount;

  int _count(ShiftResult r) => shifts.where((s) => s.result == r).length;
  int get matchedFirstTime => _count(ShiftResult.matched);
  int get matchedOnRecount => _count(ShiftResult.matchedOnRecount);
  int get approved => _count(ShiftResult.approved);
  int get rejected => _count(ShiftResult.rejected);
  int get waiting => _count(ShiftResult.waiting);
  int get neededReview => approved + rejected + waiting;

  /// Total short and total over across their closed shifts, both ≥ 0.
  int get short => shifts.fold(0, (sum, s) => sum + _neg(s.gap));
  int get over => shifts.fold(0, (sum, s) => sum + _pos(s.gap));

  /// What sorts them: closes that needed review, plus matched on recount.
  int get problems => neededReview + matchedOnRecount;

  /// Their line shows in red text: a problem, or voids with no shift.
  bool get flagged => problems > 0 || (shifts.isEmpty && voids > 0);

  /// "6 shifts · 3 needed review · short KES 400 · over KES 200"; for
  /// someone with no shift, what they did: "No shifts · 1 void · 2 refunds
  /// requested".
  String get summaryLine => shifts.isEmpty
      ? [
          noShifts,
          if (voids > 0) '$voids ${voids == 1 ? 'void' : 'voids'}',
          if (refundsRequested > 0)
            '$refundsRequested ${refundsRequested == 1 ? 'refund' : 'refunds'} '
                'requested',
        ].join(' · ')
      : [
          '${shifts.length} ${shifts.length == 1 ? 'shift' : 'shifts'}',
          if (neededReview > 0) '$neededReview needed review',
          if (short > 0) 'short ${formatKes(short)}',
          if (over > 0) 'over ${formatKes(over)}',
        ].join(' · ');

  /// "1 approved · 1 rejected · 1 waiting".
  String get reviewsLine =>
      '$approved approved · $rejected rejected · $waiting waiting';

  /// What a person with no shift shows instead of their shift figures.
  static const noShifts = 'No shifts';

  static int _neg(int? gap) => gap != null && gap < 0 ? -gap : 0;
  static int _pos(int? gap) => gap != null && gap > 0 ? gap : 0;
}

/// A collection: when, how much was taken, and what was left.
typedef CollectionLine = ({DateTime at, int taken, int left});

/// The drawer in the month.
final class DrawerMonth {
  const DrawerMonth({
    this.checks = 0,
    this.checksMatched = 0,
    this.collections = const [],
    this.start,
  });

  final int checks;

  /// Checks that didn't need review.
  final int checksMatched;

  /// Oldest first.
  final List<CollectionLine> collections;

  /// The starting cash, if it was counted in the month.
  final ({DateTime at, int counted})? start;
}

/// Cash & staff for one month.
final class CashStaffReport {
  const CashStaffReport({required this.people, required this.drawer});

  /// Most problems first (docs/reports.md).
  final List<StaffPerson> people;
  final DrawerMonth drawer;
}

/// Cash & staff for [month] at [now]: the people who opened a shift in
/// it (a shift belongs to the month it was opened), or made a void or
/// asked for a refund in it (with no shift: "No shifts"), and the drawer's
/// checks, collections and starting cash counted in it.
CashStaffReport cashAndStaff(
  StaffRows rows,
  ReportMonth month, {
  required DateTime now,
}) {
  final from = month.start;
  final to = month.until(now);
  bool inMonth(DateTime t) => !t.isBefore(from) && t.isBefore(to);

  final closes = {
    for (final e in rows.chain)
      if (e is ShiftClosedEntry) e.shiftId: e,
  };
  final names = <String, String>{};
  final shifts = <String, List<StaffShift>>{};
  for (final e in rows.chain) {
    if (e is! ShiftOpenedEntry || !inMonth(e.at)) continue;
    final who = e.userId ?? e.userName;
    names[who] = e.userName;
    (shifts[who] ??= []).add(_shiftOf(e, closes[e.shiftId], rows.decisions));
  }

  int countIn<T>(
    Iterable<T> items,
    String who,
    DateTime Function(T) at,
    String Function(T) by,
  ) => items.where((i) => by(i) == who && inMonth(at(i))).length;

  final everyone = {
    ...shifts.keys,
    for (final v in rows.voids)
      if (inMonth(v.at)) v.by,
    for (final r in rows.refundRequests)
      if (inMonth(r.at)) r.by,
  };
  final people = [
    for (final who in everyone)
      StaffPerson(
        id: who,
        name: names[who] ?? rows.names[who] ?? 'Unknown user',
        shifts: (shifts[who] ?? [])
          ..sort((a, b) => a.openedAt.compareTo(b.openedAt)),
        voids: countIn(rows.voids, who, (v) => v.at, (v) => v.by),
        refundsRequested: countIn(
          rows.refundRequests,
          who,
          (r) => r.at,
          (r) => r.by,
        ),
        refundsRequestedAmount: rows.refundRequests
            .where((r) => r.by == who && inMonth(r.at))
            .fold(0, (sum, r) => sum + r.amount),
      ),
  ]..sort(_mostProblemsFirst);

  var checks = 0;
  var checksMatched = 0;
  final collections = <CollectionLine>[];
  ({DateTime at, int counted})? start;
  for (final e in rows.chain.reversed) {
    if (!inMonth(e.at)) continue;
    switch (e) {
      case DrawerChecked(:final needsReview):
        checks++;
        if (!needsReview) checksMatched++;
      case CashCollected(:final record):
        collections.add((
          at: record.at,
          taken: record.removed,
          left: record.counted - record.removed,
        ));
      case DrawerStarted(:final counted):
        start = (at: e.at, counted: counted);
      default:
        break;
    }
  }
  return CashStaffReport(
    people: people,
    drawer: DrawerMonth(
      checks: checks,
      checksMatched: checksMatched,
      collections: collections,
      start: start,
    ),
  );
}

StaffShift _shiftOf(
  ShiftOpenedEntry open,
  ShiftClosedEntry? close,
  Map<String, ReviewInfo> decisions,
) {
  if (close == null) {
    return StaffShift(
      shiftId: open.shiftId,
      openedAt: open.at,
      result: ShiftResult.open,
    );
  }
  final result = !close.needsReview
      ? (close.matchedOnRecount
            ? ShiftResult.matchedOnRecount
            : ShiftResult.matched)
      : switch (decisions[reviewKeyOf(close)]?.decision) {
          ReviewDecision.approved => ShiftResult.approved,
          ReviewDecision.rejected => ShiftResult.rejected,
          null => ShiftResult.waiting,
        };
  return StaffShift(
    shiftId: open.shiftId,
    openedAt: open.at,
    closedAt: close.at,
    expected: close.expected,
    counted: close.counted,
    result: result,
  );
}

/// Most problems first, then the most short and over, then by name.
int _mostProblemsFirst(StaffPerson a, StaffPerson b) {
  final problems = b.problems.compareTo(a.problems);
  if (problems != 0) return problems;
  final gaps = (b.short + b.over).compareTo(a.short + a.over);
  if (gaps != 0) return gaps;
  return a.name.compareTo(b.name);
}
