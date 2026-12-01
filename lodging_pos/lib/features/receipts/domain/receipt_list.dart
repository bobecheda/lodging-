/// The Receipts table's order and keyset paging (v2 PR 8a, brief "Receipts
/// and voids (PR 8)"). Pure Dart.
///
/// Newest first by (time, kind, row id). Never by the receipt number: it is
/// only unique per device (each desk has its own counter), so two receipts
/// may share one. A page ends at a [ReceiptKey], never at a position, so a
/// new receipt at the top never pushes a shown row off.
library;

/// A payment's receipt or a refund payout's REFUND receipt.
enum ReceiptKind {
  payment(0),
  refund(1);

  const ReceiptKind(this.rank);

  /// In the same second, the higher rank comes first.
  final int rank;
}

/// Where a receipt sits in the table: when, which kind, and its row's id.
final class ReceiptKey {
  const ReceiptKey({required this.at, required this.kind, required this.id});

  /// UTC: when the money was received or paid out.
  final DateTime at;
  final ReceiptKind kind;

  /// The payment's or the refund's row id (unique across devices).
  final String id;

  /// Comes after [cursor] in the table.
  bool isOlderThan(ReceiptKey cursor) => compareReceiptKeys(this, cursor) > 0;

  @override
  bool operator ==(Object other) =>
      other is ReceiptKey &&
      other.at == at &&
      other.kind == kind &&
      other.id == id;

  @override
  int get hashCode => Object.hash(at, kind, id);

  @override
  String toString() => 'ReceiptKey($at, ${kind.name}, $id)';
}

/// Newest first: time, then kind (a REFUND receipt before a payment in the
/// same instant), then row id.
int compareReceiptKeys(ReceiptKey a, ReceiptKey b) {
  final byTime = b.at.compareTo(a.at);
  if (byTime != 0) return byTime;
  final byKind = b.kind.rank - a.kind.rank;
  if (byKind != 0) return byKind;
  return b.id.compareTo(a.id);
}

/// The payments' and the refunds' keys as one list, in table order.
List<ReceiptKey> mergeReceiptKeys(
  Iterable<ReceiptKey> payments,
  Iterable<ReceiptKey> refunds,
) => [...payments, ...refunds]..sort(compareReceiptKeys);

const receiptPageSize = 30;

/// What the table shows.
final class ReceiptWindow {
  const ReceiptWindow({required this.shown, required this.hasOlder});

  /// In table order.
  final List<ReceiptKey> shown;

  /// Something comes after the last shown row: "Show older".
  final bool hasOlder;
}

/// [keys] (in table order) as the table shows them: the newest
/// [pageSize], or with [until] every key down to it.
ReceiptWindow receiptWindow(
  List<ReceiptKey> keys, {
  ReceiptKey? until,
  int pageSize = receiptPageSize,
}) {
  final shown = until == null
      ? keys.take(pageSize).toList()
      : [
          for (final k in keys)
            if (!k.isOlderThan(until)) k,
        ];
  return ReceiptWindow(shown: shown, hasOlder: keys.length > shown.length);
}

/// Where "Show older" moves the window to: the [pageSize]-th of [older]
/// (the keys after the last shown row, in table order), or its last one;
/// null when there is none.
ReceiptKey? olderPageEnd(
  List<ReceiptKey> older, {
  int pageSize = receiptPageSize,
}) => older.isEmpty
    ? null
    : older[(older.length < pageSize ? older.length : pageSize) - 1];

/// The row's print button: "Print" until the first print or save, then
/// "Print copy" (the receipt then says COPY).
String printLabel({required int printCount}) =>
    printCount == 0 ? 'Print' : 'Print copy';
