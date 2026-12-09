/// The Cash page (v2 PR 7a, brief "Cash (PR 7)"): History's filter chips
/// and keyset paging, the hero's last check and collection, each History
/// row's words, and the To review items. Pure Dart; built on the drawer's
/// chain (`drawer.dart`), whose order every page relies on.
library;

import '../../../core/auth/user_account.dart';
import '../../../core/clock/nairobi.dart';
import '../../../core/money/kes.dart';
import 'cash_review.dart';
import 'drawer.dart';
import 'shift_close.dart' show varianceLabel;

/// `Akinyi` from `Akinyi Wanjiru`.
String firstNameOf(String fullName) {
  final t = fullName.trim();
  return t.isEmpty ? '' : t.split(RegExp(r'\s+')).first;
}

/// `Tue 24 Nov 14:10`.
String _when(DateTime at) => '${formatDayDate(at)} ${formatTime(at)}';

// ── History: chips and paging ───────────────────────────────────────────

/// History's chips, single select, All by default (decision 8: the
/// starting cash and openings show under All only; a break also shows under
/// Needs review).
enum HistoryFilter {
  all('All'),
  closes('Shift closes'),
  checks('Checks'),
  collections('Collections'),
  needsReview('Needs review');

  const HistoryFilter(this.label);
  final String label;
}

/// Whether [entry] shows under [filter].
bool shownUnder(ChainEntry entry, HistoryFilter filter) => switch (filter) {
  HistoryFilter.all => true,
  HistoryFilter.closes => entry is ShiftClosedEntry,
  HistoryFilter.checks => entry is DrawerChecked,
  HistoryFilter.collections => entry is CashCollected,
  HistoryFilter.needsReview => switch (entry) {
    ShiftClosedEntry(:final needsReview) => needsReview,
    DrawerCountEntry(:final needsReview) => needsReview,
    ShiftOpenedEntry(:final isBreak) => isBreak,
    DrawerStarted() => false,
  },
};

const historyPageSize = 30;

/// Where History stops: the oldest row shown, by its place in the chain
/// (time, rank, key), never by position, so a new entry at the top never
/// pushes a shown row off.
final class HistoryCursor {
  HistoryCursor.of(ChainEntry e) : _place = (e.at, e.rank, e.key);

  final (DateTime, int, String) _place;

  /// [entry] is this row or newer.
  bool reaches(ChainEntry entry) =>
      compareChainKeys((entry.at, entry.rank, entry.key), _place) <= 0;

  @override
  bool operator ==(Object other) =>
      other is HistoryCursor && other._place == _place;

  @override
  int get hashCode => _place.hashCode;

  @override
  String toString() => 'HistoryCursor._($_place)';
}

/// The rows History shows and where "Show older" goes.
final class HistoryView {
  const HistoryView({required this.rows, required this.older});

  final List<ChainEntry> rows;

  /// Pass as `until` to show [historyPageSize] more; null when nothing is
  /// older.
  final HistoryCursor? older;
}

/// [chain] (newest first) under [filter]: the newest [pageSize] rows, or
/// with [until] every row down to it; then where the next page ends.
HistoryView historyView(
  List<ChainEntry> chain, {
  HistoryFilter filter = HistoryFilter.all,
  HistoryCursor? until,
  int pageSize = historyPageSize,
}) {
  final shown = [
    for (final e in chain)
      if (shownUnder(e, filter)) e,
  ];
  final rows = until == null
      ? shown.take(pageSize).toList()
      : shown.where(until.reaches).toList();
  final rest = shown.skip(rows.length).take(pageSize).toList();
  return HistoryView(
    rows: rows,
    older: rest.isEmpty ? null : HistoryCursor.of(rest.last),
  );
}

// ── The hero ────────────────────────────────────────────────────────────

/// `Last check · Tue 24 Nov 14:10 · Mary`, or null before any check.
String? lastCheckLine(List<ChainEntry> chain) {
  for (final e in chain) {
    if (e is DrawerChecked) {
      return 'Last check · ${_when(e.at)} · ${firstNameOf(e.record.by)}';
    }
  }
  return null;
}

/// `Last collection · Sun 22 Nov · KES 18,000 taken`, or null.
String? lastCollectionLine(List<ChainEntry> chain) {
  for (final e in chain) {
    if (e is CashCollected) {
      return 'Last collection · ${formatDayDate(e.at)} · '
          '${formatKes(e.record.removed)} taken';
    }
  }
  return null;
}

// ── History rows ────────────────────────────────────────────────────────

/// Which icon and circle a row wears.
enum HistoryRowKind {
  start,
  opened,
  openedBreak,
  closed,
  closedMissed,
  check,
  collect,
}

/// The right side's colour: green for an exact count, red text for a gap.
enum ResultTone { neutral, good, bad }

/// One label and value of a row's expanded detail.
typedef DetailLine = (String label, String value);

/// A History row: 56 px, its title, meta, result and flags, and the detail
/// it expands to.
final class HistoryRow {
  const HistoryRow({
    required this.key,
    required this.kind,
    required this.title,
    required this.meta,
    required this.detail,
    this.result,
    this.tone = ResultTone.neutral,
    this.isBreak = false,
    this.needsReview = false,
    this.matchedOnRecount = false,
    this.decision,
    this.decisionRejected = false,
  });

  final String key;
  final HistoryRowKind kind;
  final String title;

  /// `Tue 24 Nov 14:10 · Mary`.
  final String meta;

  /// The right side; null for a break (its red pill instead).
  final String? result;
  final ResultTone tone;
  final bool isBreak;
  final bool needsReview;
  final bool matchedOnRecount;

  /// `Approved by Mary` or `Rejected by Mary: …`, once decided.
  final String? decision;
  final bool decisionRejected;
  final List<DetailLine> detail;
}

String _gapLabel(int gap) => varianceLabel(gap);
ResultTone _gapTone(int gap) => gap == 0 ? ResultTone.good : ResultTone.bad;

/// `KES 4,700 → recount KES 4,800`, or null without a recount that
/// changed the figure.
String? _recount(int firstCount, int counted) => firstCount == counted
    ? null
    : '${formatKes(firstCount)} → recount ${formatKes(counted)}';

/// [entry] as History shows it; [decision] if its review is decided.
HistoryRow historyRowOf(ChainEntry entry, {ReviewInfo? decision}) {
  final decided = decision?.line;
  final rejected = decision?.decision == ReviewDecision.rejected;
  String meta(String who) => '${_when(entry.at)} · ${firstNameOf(who)}';
  return switch (entry) {
    DrawerStarted(:final counted, :final by, :final present) => HistoryRow(
      key: entry.key,
      kind: HistoryRowKind.start,
      title: 'Starting cash',
      meta: meta(by),
      result: formatKes(counted),
      detail: [('Counted by', by), if (present != null) ('Present', present)],
    ),
    ShiftOpenedEntry(:final userName, :final float, :final anchorBalance) =>
      entry.isBreak
          ? HistoryRow(
              key: entry.key,
              kind: HistoryRowKind.openedBreak,
              title: '${firstNameOf(userName)} opened a shift',
              meta: meta(userName),
              isBreak: true,
              detail: [
                (
                  'Float',
                  anchorBalance == null
                      ? '${formatKes(float)} · no count before it'
                      : '${formatKes(float)} · drawer should hold '
                            '${formatKes(anchorBalance)}',
                ),
              ],
            )
          : HistoryRow(
              key: entry.key,
              kind: HistoryRowKind.opened,
              title: '${firstNameOf(userName)} opened a shift',
              meta: meta(userName),
              result: 'Float ${formatKes(float)}',
              detail: const [],
            ),
    ShiftClosedEntry e => HistoryRow(
      key: e.key,
      kind: e.gap == 0 ? HistoryRowKind.closed : HistoryRowKind.closedMissed,
      title: e.afterRestore
          ? '${firstNameOf(e.userName)}’s shift closed after the restore'
          : '${firstNameOf(e.userName)} closed the shift',
      meta: meta(e.userName),
      result: _gapLabel(e.gap),
      tone: _gapTone(e.gap),
      needsReview: e.needsReview,
      matchedOnRecount: e.matchedOnRecount,
      decision: decided,
      decisionRejected: rejected,
      detail: [
        ('Expected', formatKes(e.expected)),
        ('Counted', formatKes(e.counted)),
        if (_recount(e.firstCount, e.counted) case final r?) ('First count', r),
        if (e.paybill case final p?) ('M-Pesa', formatKes(p)),
        if (e.cashTaken case final t?) ('Cash taken', formatKes(t)),
        if (e.note case final n?) ('Reason', '“$n”'),
        if (e.closedByName case final by? when by != e.userName)
          ('Closed by', by),
        if (!e.voided.isEmpty)
          (
            'Voided after close',
            '${e.voided.receipts.length} · now '
                '${_gapLabel(e.voided.varianceAfter(e.gap))}',
          ),
      ],
    ),
    DrawerCountEntry e => HistoryRow(
      key: e.key,
      kind: e is CashCollected ? HistoryRowKind.collect : HistoryRowKind.check,
      title: e is CashCollected
          ? '${firstNameOf(e.record.by)} collected cash'
          : '${firstNameOf(e.record.by)} checked the drawer',
      meta: meta(e.record.by),
      result: e is CashCollected
          ? '${formatKes(e.record.removed)} taken'
          : _gapLabel(e.gap),
      tone: e is CashCollected ? ResultTone.neutral : _gapTone(e.gap),
      needsReview: e.needsReview,
      matchedOnRecount: e.matchedOnRecount,
      decision: decided,
      decisionRejected: rejected,
      detail: [
        ('Present', e.record.present),
        ('Counted', formatKes(e.record.counted)),
        ('Expected', formatKes(e.record.expected)),
        if (e is CashCollected) ...[
          ('Gap', _gapLabel(e.gap)),
          if (_recount(e.record.firstCount, e.record.counted) case final r?)
            ('First count', r),
          if (e.note case final n?) ('Reason', '“$n”'),
          (
            'Left in the drawer',
            formatKes(e.record.counted - e.record.removed),
          ),
        ] else ...[
          if (_recount(e.record.firstCount, e.record.counted) case final r?)
            ('First count', r),
          if (e.note case final n?) ('Reason', '“$n”'),
        ],
      ],
    ),
  };
}

// ── To review ───────────────────────────────────────────────────────────

/// A close or count that needs review and isn't decided, as its card
/// shows it.
final class ReviewItem {
  const ReviewItem({
    required this.kind,
    required this.id,
    required this.at,
    required this.head,
    required this.figures,
    required this.gapLine,
    this.voidedLine,
    this.note,
    this.closedBy,
  });

  final ReviewTargetKind kind;
  final String id;

  /// UTC.
  final DateTime at;

  /// `Shift close · Akinyi`, `Drawer check · Mary, Akinyi present`.
  final String head;
  final List<DetailLine> figures;

  /// `Short KES 200`, `Over KES 50`.
  final String gapLine;

  /// `2 voided after close · now Short KES 700`.
  final String? voidedLine;
  final String? note;

  /// `closed by Mary`, when someone else closed it.
  final String? closedBy;

  /// `Tue 24 Nov 14:10`.
  String get when => _when(at);

  /// `shift:<id>`, `drawer_event:<id>`, as decisions are keyed.
  String get key => '${kind.code}:$id';
}

/// What needs review in [chain] and isn't in [decided] (keys
/// `target_type:target_id`), oldest first.
List<ReviewItem> reviewItems(
  List<ChainEntry> chain, {
  required Set<String> decided,
}) {
  final items = <ReviewItem>[
    for (final e in chain.reversed)
      if (e is ShiftClosedEntry && e.needsReview)
        ReviewItem(
          kind: ReviewTargetKind.shift,
          id: e.shiftId,
          at: e.at,
          head: 'Shift close · ${firstNameOf(e.userName)}',
          figures: [
            ('Expected', formatKes(e.expected)),
            ('Counted', formatKes(e.counted)),
            ('First count', formatKes(e.firstCount)),
          ],
          gapLine: _gapLabel(e.gap),
          voidedLine: e.voided.isEmpty
              ? null
              : '${e.voided.receipts.length} voided after close · now '
                    '${_gapLabel(e.voided.varianceAfter(e.gap))}',
          note: e.note,
          closedBy: switch (e.closedByName) {
            final by? when by != e.userName => 'closed by ${firstNameOf(by)}',
            _ => null,
          },
        )
      else if (e is DrawerCountEntry && e.needsReview)
        ReviewItem(
          kind: ReviewTargetKind.drawerEvent,
          id: e.record.id,
          at: e.at,
          head:
              '${e is CashCollected ? 'Collection' : 'Drawer check'} · '
              '${firstNameOf(e.record.by)}, '
              '${firstNameOf(e.record.present)} present',
          figures: [
            ('Expected', formatKes(e.record.expected)),
            ('Counted', formatKes(e.record.counted)),
            ('First count', formatKes(e.record.firstCount)),
          ],
          gapLine: _gapLabel(e.gap),
          note: e.note,
        ),
  ];
  return [
    for (final i in items)
      if (!decided.contains(i.key)) i,
  ];
}

// ── The page (the desk's Cash and the phone's, v2 PR 9c) ───────────────

/// A To review card: the item and, if this user can't decide it, why
/// (`reviewBlocker`).
typedef ReviewCardData = ({ReviewItem item, String? blocker});

/// What a Cash page shows: the chain, every decision and the cards to
/// review.
final class CashPageData {
  const CashPageData({
    required this.chain,
    required this.decisions,
    required this.reviews,
  });

  static const empty = CashPageData(chain: [], decisions: {}, reviews: []);

  /// Newest first.
  final List<ChainEntry> chain;

  /// By `target_type:target_id`.
  final Map<String, ReviewInfo> decisions;

  /// Undecided, oldest first.
  final List<ReviewCardData> reviews;

  /// [entry]'s decision, if it has one.
  ReviewInfo? decisionOf(ChainEntry entry) => switch (reviewKeyOf(entry)) {
    final key? => decisions[key],
    null => null,
  };
}

/// [chain] with its [decisions] and what [by] may decide: [targets] are
/// every close and count that needs review, by `target_type:target_id`.
/// The desk's and the phone's Cash both build their page here.
CashPageData cashPageOf({
  required List<ChainEntry> chain,
  required Map<String, ReviewInfo> decisions,
  required Map<String, ReviewTarget> targets,
  required UserAccount by,
}) => CashPageData(
  chain: chain,
  decisions: decisions,
  reviews: [
    for (final item in reviewItems(chain, decided: decisions.keys.toSet()))
      (
        item: item,
        blocker: switch (targets[item.key]) {
          final t? => reviewBlocker(t, by),
          null => 'Nothing to review here.',
        },
      ),
  ],
);

/// `shift:<id>` or `drawer_event:<id>`, as decisions are keyed; null for
/// what is never reviewed (the starting cash, an opening).
String? reviewKeyOf(ChainEntry entry) => switch (entry) {
  ShiftClosedEntry(:final shiftId) => '${ReviewTargetKind.shift.code}:$shiftId',
  DrawerCountEntry(:final record) =>
    '${ReviewTargetKind.drawerEvent.code}:${record.id}',
  _ => null,
};

/// The entry a review key names (Today's "Cash review rejected" and
/// "Shift short" open it on the phone's Cash), or null.
ChainEntry? entryForReview(List<ChainEntry> chain, String reviewKey) {
  for (final e in chain) {
    if (reviewKeyOf(e) == reviewKey) return e;
  }
  return null;
}
