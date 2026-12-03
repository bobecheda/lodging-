import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/features/receipts/domain/receipt_list.dart';

/// The Receipts table's order and keyset paging (v2 PR 8a, brief "Receipts
/// and voids (PR 8)"): newest first by (time, kind, row id), never by the
/// receipt number, which is only unique per device.
void main() {
  final t0 = DateTime.utc(2026, 11, 24, 11, 10, 5);
  ReceiptKey pay(String id, {Duration ago = Duration.zero}) =>
      ReceiptKey(at: t0.subtract(ago), kind: ReceiptKind.payment, id: id);
  ReceiptKey refund(String id, {Duration ago = Duration.zero}) =>
      ReceiptKey(at: t0.subtract(ago), kind: ReceiptKind.refund, id: id);

  group('the order: time, then kind, then row id', () {
    test('newest first', () {
      final keys = [
        pay('a', ago: const Duration(minutes: 2)),
        pay('b'),
        pay('c', ago: const Duration(minutes: 1)),
      ]..sort(compareReceiptKeys);
      expect([for (final k in keys) k.id], ['b', 'c', 'a']);
    });

    test('two receipts from two devices with the same number in the same '
        'second: both kept, each with one place, whatever order they came '
        'in', () {
      // R-000041 from the desk and R-000041 from a second PC, 11:10:05.
      final desk = pay('5d1c-desk');
      final otherPc = pay('9a7e-other');
      final one = [desk, otherPc]..sort(compareReceiptKeys);
      final two = [otherPc, desk]..sort(compareReceiptKeys);
      expect([for (final k in one) k.id], ['9a7e-other', '5d1c-desk']);
      expect([for (final k in two) k.id], [for (final k in one) k.id]);
      expect(compareReceiptKeys(desk, otherPc), isNot(0));
      expect(desk == otherPc, isFalse);
    });

    test('a REFUND receipt and a payment in the same second: the refund '
        'first, always', () {
      final keys = [pay('z'), refund('a')]..sort(compareReceiptKeys);
      expect(
        [for (final k in keys) k.kind],
        [ReceiptKind.refund, ReceiptKind.payment],
      );
    });

    test('older: strictly after the cursor in this order', () {
      final cursor = pay('m');
      expect(pay('a').isOlderThan(cursor), isTrue);
      expect(pay('z').isOlderThan(cursor), isFalse);
      expect(pay('m').isOlderThan(cursor), isFalse);
      expect(refund('a').isOlderThan(cursor), isFalse);
      expect(
        pay('z', ago: const Duration(seconds: 1)).isOlderThan(cursor),
        isTrue,
      );
    });
  });

  group('paging: 30 rows, then Show older', () {
    // 70 receipts, all in the same second (a fixed clock): only the kind
    // and the row id tell them apart.
    final all = [
      for (var i = 0; i < 64; i++) pay('p${i.toString().padLeft(2, '0')}'),
      for (var i = 0; i < 6; i++) refund('r$i'),
    ]..sort(compareReceiptKeys);

    test('the first page is the newest 30', () {
      final page = receiptWindow(all);
      expect(page.shown, hasLength(receiptPageSize));
      expect(page.shown.first.id, 'r5');
      expect(page.hasOlder, isTrue);
    });

    test('Show older moves the window to the 30th row after it, and so on, '
        'with no row missed or shown twice', () {
      var page = receiptWindow(all);
      final seen = <ReceiptKey>[...page.shown];
      while (page.hasOlder) {
        final until = olderPageEnd([
          for (final k in all)
            if (k.isOlderThan(page.shown.last)) k,
        ])!;
        page = receiptWindow(all, until: until);
        seen
          ..clear()
          ..addAll(page.shown);
      }
      expect(seen, all);
    });

    test('a new receipt at the top never pushes a shown row off', () {
      final first = receiptWindow(all);
      final until = olderPageEnd([
        for (final k in all)
          if (k.isOlderThan(first.shown.last)) k,
      ])!;
      final before = receiptWindow(all, until: until);
      final grown = [pay('new', ago: const Duration(seconds: -1)), ...all]
        ..sort(compareReceiptKeys);
      final after = receiptWindow(grown, until: until);
      expect(after.shown, hasLength(before.shown.length + 1));
      expect(after.shown.last, before.shown.last);
    });

    test('fewer than a page: no Show older', () {
      final page = receiptWindow(all.take(12).toList());
      expect((page.shown.length, page.hasOlder), (12, false));
      expect(olderPageEnd(const []), isNull);
    });
  });

  test('merging the payments’ and the refunds’ pages keeps the order', () {
    final payments = [pay('b'), pay('a', ago: const Duration(minutes: 1))];
    final refunds = [refund('x', ago: const Duration(seconds: 30))];
    expect(
      [for (final k in mergeReceiptKeys(payments, refunds)) k.id],
      ['b', 'x', 'a'],
    );
  });

  test('the Print column: "Print" until the first print, then "Print '
      'copy"', () {
    expect(printLabel(printCount: 0), 'Print');
    expect(printLabel(printCount: 1), 'Print copy');
    expect(printLabel(printCount: 4), 'Print copy');
  });
}
