import 'package:drift/drift.dart';

import '../../../core/audit/audit_writer.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/auth/user_account.dart';
import '../../../core/database/database.dart';
import '../../../core/settings/setting_defaults.dart';
import '../../guests/domain/guest.dart';
import '../../payments/domain/payment_rules.dart';
import '../../setup/domain/prices_settings.dart';
import '../domain/receipt.dart';
import '../domain/receipt_list.dart';

/// A receipt in the Receipts list.
final class ReceiptSummary {
  const ReceiptSummary({
    required this.paymentId,
    required this.receiptNumber,
    required this.receivedAt,
    required this.guestName,
    required this.guestPhone,
    required this.roomAndBed,
    required this.total,
    required this.method,
    this.isRefund = false,
    this.isVoid = false,
    this.printCount = 0,
    this._rowId,
  });

  /// The receipt's key: the payment's id, or [refundReceiptKey] for a
  /// REFUND receipt.
  final String paymentId;
  final String receiptNumber;

  /// UTC.
  final DateTime receivedAt;
  final String guestName;

  /// Stored form; lists show it masked.
  final String guestPhone;
  final String roomAndBed;

  /// Whole KES; negative for a REFUND receipt.
  final int total;
  final PaymentMethod method;

  /// A refund payout's REFUND receipt (AD-7).
  final bool isRefund;

  /// A voided payment (AD-7, BR-11): listed with a VOID badge.
  final bool isVoid;

  /// Prints and saves so far: the row's button says "Print" or "Print
  /// copy" (`printLabel`).
  final int printCount;

  final String? _rowId;

  /// Its place in the table (v2 PR 8a): time, kind, the payment's or the
  /// refund's row id.
  ReceiptKey get key => ReceiptKey(
    at: receivedAt,
    kind: isRefund ? ReceiptKind.refund : ReceiptKind.payment,
    id: _rowId ?? paymentId,
  );
}

/// What the Receipts table shows (v2 PR 8a): its rows, in table order, and
/// whether "Show older" has more.
final class ReceiptPage {
  const ReceiptPage({required this.rows, required this.hasOlder});

  final List<ReceiptSummary> rows;
  final bool hasOlder;
}

/// What a search box's text looks for: a receipt number (anywhere in it)
/// or a phone (from the start); never a name (FD-3's rule).
final class _Search {
  _Search(String text)
    : number = text.trim().toUpperCase().replaceAll(RegExp(r'\s'), ''),
      phone = GuestQuery.parse(text).phonePrefix,
      searching = text.trim().isNotEmpty;

  final String number;
  final String? phone;
  final bool searching;

  bool get byNumber => RegExp(r'^[A-Z]*-?\d+$').hasMatch(number);
}

/// Receipts (FD-6): a payment and its charges, as printed. Reading is open
/// to anyone with [Permission.printReceipts]; printing or saving one counts
/// it (`payment.print`), so later prints say COPY.
class ReceiptsRepository {
  ReceiptsRepository(this._db, this._audit);

  final AppDatabase _db;
  final AuditWriter _audit;

  /// The receipt with [key] (a payment's id, or a [refundReceiptKey]),
  /// watched: a print or save turns it into a COPY at once, a void into a
  /// VOID.
  Stream<Receipt> watchReceipt(String key) => _db
      .customSelect(
        // Its own SQL text: drift shares one stream between watches with
        // the same SQL (whatever their readsFrom).
        'SELECT 1 AS watch_receipt',
        readsFrom: {_db.payments, _db.refunds, _db.voids},
      )
      .watch()
      .asyncMap((_) => receipt(key));

  Future<Receipt> receipt(String key) async {
    if (refundIdOfKey(key) case final refundId?) {
      return _assembleRefund(
        await (_db.select(
          _db.refunds,
        )..where((r) => r.id.equals(refundId))).getSingle(),
      );
    }
    return _assemble(
      await (_db.select(
        _db.payments,
      )..where((p) => p.id.equals(key))).getSingle(),
    );
  }

  /// Records that [paymentId]'s receipt was printed or saved once more
  /// (`payment.print`). Called only after the print dialog or the save
  /// succeeded.
  Future<void> markPrinted(UserAccount user, String paymentId) async {
    requirePermission(user, Permission.printReceipts);
    if (refundIdOfKey(paymentId) case final refundId?) {
      // A REFUND receipt: `refund.print`.
      await _audit.writeWithAudit(
        action: 'refund.print',
        userId: user.id,
        body: (w) async {
          final refund = await (_db.select(
            _db.refunds,
          )..where((r) => r.id.equals(refundId))).getSingle();
          await w.update(
            _db.refunds,
            refundId,
            RefundsCompanion(printCount: Value(refund.printCount + 1)),
          );
        },
      );
      return;
    }
    await _audit.writeWithAudit(
      action: 'payment.print',
      userId: user.id,
      body: (w) async {
        final payment = await (_db.select(
          _db.payments,
        )..where((p) => p.id.equals(paymentId))).getSingle();
        await w.update(
          _db.payments,
          paymentId,
          PaymentsCompanion(printCount: Value(payment.printCount + 1)),
        );
      },
    );
  }

  /// The Receipts table for [text] (v2 PR 8a): the newest
  /// [receiptPageSize] receipts, or with [until] every one down to it, and
  /// whether there are older ones. Payments and REFUND receipts together,
  /// in table order (`compareReceiptKeys`: time, kind, row id). Watched, so
  /// a new receipt, a print or a void shows at once.
  Stream<ReceiptPage> watchReceiptPage(String text, {ReceiptKey? until}) {
    final search = _Search(text);
    Future<ReceiptPage> load() async {
      final List<ReceiptKey> keys;
      final bool hasOlder;
      if (until == null) {
        final first = mergeReceiptKeys(
          await _paymentKeys(search, limit: receiptPageSize + 1),
          await _refundKeys(search, limit: receiptPageSize + 1),
        );
        final window = receiptWindow(first);
        keys = window.shown;
        hasOlder = window.hasOlder;
      } else {
        keys = mergeReceiptKeys(
          await _paymentKeys(search, notOlderThan: until),
          await _refundKeys(search, notOlderThan: until),
        );
        hasOlder =
            (await _paymentKeys(
              search,
              olderThan: until,
              limit: 1,
            )).isNotEmpty ||
            (await _refundKeys(search, olderThan: until, limit: 1)).isNotEmpty;
      }
      return ReceiptPage(rows: await _summaries(keys), hasOlder: hasOlder);
    }

    // Read again whenever a payment or a refund (payout, reprint) changes,
    // or something is voided.
    final changes = _db.tableUpdates(
      TableUpdateQuery.onAllTables([_db.payments, _db.refunds, _db.voids]),
    );
    return () async* {
      yield await load();
      await for (final _ in changes) {
        yield await load();
      }
    }();
  }

  /// Where "Show older" moves the table to after [after] (its last row):
  /// [receiptPageSize] receipts further, or the last one; null when none.
  Future<ReceiptKey?> olderPageEnd(
    String text, {
    required ReceiptKey after,
  }) async {
    final search = _Search(text);
    return receiptListOlderPageEnd(
      mergeReceiptKeys(
        await _paymentKeys(search, olderThan: after, limit: receiptPageSize),
        await _refundKeys(search, olderThan: after, limit: receiptPageSize),
      ),
    );
  }

  /// A keyset bound on a table whose rows are all of [kind], with their
  /// time [at] and row [id]: the rows not older than [cursor] (or, with
  /// [older], the rows older than it), in `compareReceiptKeys` order.
  static Expression<bool> _bound(
    Expression<DateTime> at,
    Expression<String> id,
    ReceiptKind kind,
    ReceiptKey cursor, {
    required bool older,
  }) {
    // In the same instant: a higher kind comes first; the same kind goes by
    // row id, the higher first.
    final Expression<bool> sameInstant = kind.rank != cursor.kind.rank
        ? Constant(older == kind.rank < cursor.kind.rank)
        : older
        ? id.isSmallerThanValue(cursor.id)
        : id.isBiggerOrEqualValue(cursor.id);
    return older
        ? at.isSmallerThanValue(cursor.at) |
              (at.equals(cursor.at) & sameInstant)
        : at.isBiggerThanValue(cursor.at) |
              (at.equals(cursor.at) & sameInstant);
  }

  /// Payments matching [search], newest first, as keys.
  Future<List<ReceiptKey>> _paymentKeys(
    _Search search, {
    ReceiptKey? notOlderThan,
    ReceiptKey? olderThan,
    int? limit,
  }) async {
    final p = _db.payments;
    final query = _db.selectOnly(p).join([
      innerJoin(_db.stayCharges, _db.stayCharges.paymentId.equalsExp(p.id)),
      innerJoin(_db.stays, _db.stays.id.equalsExp(_db.stayCharges.stayId)),
      innerJoin(_db.guests, _db.guests.id.equalsExp(_db.stays.guestId)),
    ])..addColumns([p.id, p.receivedAt]);
    final filters = <Expression<bool>>[
      if (search.searching)
        Expression.or([
          if (search.byNumber) p.receiptNumber.like('%${search.number}%'),
          if (search.phone case final phone?) _db.guests.phone.like('$phone%'),
          if (!search.byNumber && search.phone == null) const Constant(false),
        ]),
      if (notOlderThan case final c?)
        _bound(p.receivedAt, p.id, ReceiptKind.payment, c, older: false),
      if (olderThan case final c?)
        _bound(p.receivedAt, p.id, ReceiptKind.payment, c, older: true),
    ];
    if (filters.isNotEmpty) query.where(Expression.and(filters));
    query
      ..groupBy([p.id])
      ..orderBy([OrderingTerm.desc(p.receivedAt), OrderingTerm.desc(p.id)]);
    if (limit != null) query.limit(limit);
    return [
      for (final row in await query.get())
        ReceiptKey(
          at: row.read(p.receivedAt)!,
          kind: ReceiptKind.payment,
          id: row.read(p.id)!,
        ),
    ];
  }

  /// Paid refunds (REFUND receipts) matching [search], newest first.
  Future<List<ReceiptKey>> _refundKeys(
    _Search search, {
    ReceiptKey? notOlderThan,
    ReceiptKey? olderThan,
    int? limit,
  }) async {
    final r = _db.refunds;
    final query = _db.selectOnly(r).join([
      innerJoin(_db.stays, _db.stays.id.equalsExp(r.stayId)),
      innerJoin(_db.guests, _db.guests.id.equalsExp(_db.stays.guestId)),
    ])..addColumns([r.id, r.paidAt]);
    final filters = <Expression<bool>>[
      r.paidAt.isNotNull(),
      if (search.searching)
        Expression.or([
          if (search.byNumber) r.receiptNumber.like('%${search.number}%'),
          if (search.phone case final phone?) _db.guests.phone.like('$phone%'),
          if (!search.byNumber && search.phone == null) const Constant(false),
        ]),
      if (notOlderThan case final c?)
        _bound(r.paidAt, r.id, ReceiptKind.refund, c, older: false),
      if (olderThan case final c?)
        _bound(r.paidAt, r.id, ReceiptKind.refund, c, older: true),
    ];
    query
      ..where(Expression.and(filters))
      ..orderBy([OrderingTerm.desc(r.paidAt), OrderingTerm.desc(r.id)]);
    if (limit != null) query.limit(limit);
    return [
      for (final row in await query.get())
        ReceiptKey(
          at: row.read(r.paidAt)!,
          kind: ReceiptKind.refund,
          id: row.read(r.id)!,
        ),
    ];
  }

  /// The rows for [keys], in their order.
  Future<List<ReceiptSummary>> _summaries(List<ReceiptKey> keys) async {
    final paymentIds = [
      for (final k in keys)
        if (k.kind == ReceiptKind.payment) k.id,
    ];
    final refundIds = [
      for (final k in keys)
        if (k.kind == ReceiptKind.refund) k.id,
    ];
    final byPayment = <String, List<TypedResult>>{};
    if (paymentIds.isNotEmpty) {
      final rows =
          await (_db.select(_db.payments).join([
                  innerJoin(
                    _db.stayCharges,
                    _db.stayCharges.paymentId.equalsExp(_db.payments.id),
                  ),
                  innerJoin(
                    _db.stays,
                    _db.stays.id.equalsExp(_db.stayCharges.stayId),
                  ),
                  innerJoin(
                    _db.guests,
                    _db.guests.id.equalsExp(_db.stays.guestId),
                  ),
                ])
                ..where(_db.payments.id.isIn(paymentIds))
                ..orderBy([OrderingTerm.asc(_db.stays.bedLabel)]))
              .get();
      for (final row in rows) {
        byPayment
            .putIfAbsent(row.readTable(_db.payments).id, () => [])
            .add(row);
      }
    }
    final voided = paymentIds.isEmpty
        ? const <String>{}
        : {
            for (final v
                in await (_db.select(_db.voids)..where(
                      (v) =>
                          v.targetType.equals('payment') &
                          v.targetId.isIn(paymentIds),
                    ))
                    .get())
              v.targetId,
          };
    final refunds = <String, TypedResult>{};
    if (refundIds.isNotEmpty) {
      for (final row in await (_db.select(_db.refunds).join([
        innerJoin(_db.stays, _db.stays.id.equalsExp(_db.refunds.stayId)),
        innerJoin(_db.guests, _db.guests.id.equalsExp(_db.stays.guestId)),
      ])..where(_db.refunds.id.isIn(refundIds))).get()) {
        refunds[row.readTable(_db.refunds).id] = row;
      }
    }
    return [
      for (final k in keys)
        switch (k.kind) {
          ReceiptKind.payment => _summary(
            byPayment[k.id]!,
            isVoid: voided.contains(k.id),
          ),
          ReceiptKind.refund => _refundSummary(refunds[k.id]!),
        },
    ];
  }

  ReceiptSummary _refundSummary(TypedResult row) {
    final refund = row.readTable(_db.refunds);
    final stay = row.readTable(_db.stays);
    final guest = row.readTable(_db.guests);
    return ReceiptSummary(
      paymentId: refundReceiptKey(refund.id),
      receiptNumber: refund.receiptNumber!,
      receivedAt: refund.paidAt!,
      guestName: guest.fullName,
      guestPhone: guest.phone,
      roomAndBed: 'Room ${stay.roomNumber} · Bed ${stay.bedLabel}',
      total: -refund.amount,
      method: PaymentMethod.parse(refund.method!),
      isRefund: true,
      printCount: refund.printCount,
      rowId: refund.id,
    );
  }

  /// A refund payout's REFUND receipt (AD-7): the nights refunded at the
  /// stay's price, as a negative total.
  Future<Receipt> _assembleRefund(RefundRow refund) async {
    final stay = await (_db.select(
      _db.stays,
    )..where((s) => s.id.equals(refund.stayId))).getSingle();
    final guest = await (_db.select(
      _db.guests,
    )..where((g) => g.id.equals(stay.guestId))).getSingle();
    final charges =
        await (_db.select(_db.stayCharges).join([
                innerJoin(
                  _db.payments,
                  _db.payments.id.equalsExp(_db.stayCharges.paymentId),
                ),
              ])
              ..where(_db.stayCharges.stayId.equals(stay.id))
              ..orderBy([OrderingTerm.asc(_db.stayCharges.periodStart)]))
            .get();
    final decision = await (_db.select(
      _db.refundDecisions,
    )..where((d) => d.refundId.equals(refund.id))).getSingle();
    Future<String> nameOf(String userId) async => (await (_db.select(
      _db.users,
    )..where((u) => u.id.equals(userId))).getSingle()).fullName;
    final settings = {
      for (final s in await _db.select(_db.settings).get()) s.key: s.value,
    };
    final receipts = <String>[];
    for (final c in charges) {
      final number = c.readTable(_db.payments).receiptNumber;
      if (!receipts.contains(number)) receipts.add(number);
    }
    return Receipt(
      lodgingName:
          settings[SettingKeys.lodgingName] ??
          settingDefaults[SettingKeys.lodgingName] ??
          '',
      receiptNumber: refund.receiptNumber!,
      firstReceiptNumber: refund.firstReceiptNumber,
      receivedAt: refund.paidAt!,
      guestName: guest.fullName,
      roomNumber: stay.roomNumber,
      lines: [
        ReceiptLine(
          bedLabel: stay.bedLabel,
          categoryName: charges.first.readTable(_db.stayCharges).categoryName,
          nights: refund.nights,
          pricePerNight: refund.pricePerNight,
        ),
      ],
      from: stay.checkInAt,
      checkOutBy: stay.paidUntil,
      method: PaymentMethod.parse(refund.method!),
      mpesaCode: refund.mpesaCode,
      servedBy: await nameOf(refund.paidBy!),
      printCount: refund.printCount,
      graceMinutes: graceMinutesFrom(settings[SettingKeys.graceMinutes]),
      checkedOutAt: stay.checkedOutAt,
      refund: RefundFacts(
        originalReceipts: receipts,
        approvedBy: await nameOf(decision.decidedBy),
        sentTo: refund.payoutPhone,
      ),
    );
  }

  ReceiptSummary _summary(List<TypedResult> rows, {required bool isVoid}) {
    final payment = rows.first.readTable(_db.payments);
    final guest = rows.first.readTable(_db.guests);
    final stays = [for (final r in rows) r.readTable(_db.stays)];
    final labels = [for (final s in stays) s.bedLabel]..sort();
    return ReceiptSummary(
      paymentId: payment.id,
      receiptNumber: payment.receiptNumber,
      receivedAt: payment.receivedAt,
      guestName: guest.fullName,
      guestPhone: guest.phone,
      roomAndBed: labels.length == 1
          ? 'Room ${stays.first.roomNumber} · Bed ${labels.single}'
          : 'Room ${stays.first.roomNumber} · Beds ${labels.join(' and ')}',
      total: payment.amount,
      method: PaymentMethod.parse(payment.method),
      isVoid: isVoid,
      printCount: payment.printCount,
    );
  }

  Future<Receipt> _assemble(PaymentRow payment) async {
    final rows =
        await (_db.select(_db.stayCharges).join([
                innerJoin(
                  _db.stays,
                  _db.stays.id.equalsExp(_db.stayCharges.stayId),
                ),
              ])
              ..where(_db.stayCharges.paymentId.equals(payment.id))
              ..orderBy([OrderingTerm.asc(_db.stays.bedLabel)]))
            .get();
    final stays = [for (final r in rows) r.readTable(_db.stays)];
    final charges = [for (final r in rows) r.readTable(_db.stayCharges)];
    final guest = await (_db.select(
      _db.guests,
    )..where((g) => g.id.equals(stays.first.guestId))).getSingle();
    final servedBy = await (_db.select(
      _db.users,
    )..where((u) => u.id.equals(payment.receivedBy))).getSingle();
    final settings = {
      for (final s in await _db.select(_db.settings).get()) s.key: s.value,
    };
    final voided =
        await (_db.select(_db.voids)..where(
              (v) =>
                  v.targetType.equals('payment') &
                  v.targetId.equals(payment.id),
            ))
            .getSingleOrNull();
    final voider = voided == null
        ? null
        : await (_db.select(
            _db.users,
          )..where((u) => u.id.equals(voided.voidedBy))).getSingle();
    // Voided with its whole stay: the stay's void is the same operation,
    // written in the same instant (v2 PR 8b).
    final byStay =
        voided != null &&
        (await (_db.select(_db.voids)..where(
                  (v) =>
                      v.targetType.equals('stay') &
                      v.targetId.isIn([for (final s in stays) s.id]) &
                      v.voidedAt.equals(voided.voidedAt),
                ))
                .get())
            .isNotEmpty;

    return Receipt(
      lodgingName:
          settings[SettingKeys.lodgingName] ??
          settingDefaults[SettingKeys.lodgingName] ??
          '',
      receiptNumber: payment.receiptNumber,
      firstReceiptNumber: payment.firstReceiptNumber,
      receivedAt: payment.receivedAt,
      guestName: guest.fullName,
      roomNumber: stays.first.roomNumber,
      lines: [
        for (final (i, c) in charges.indexed)
          ReceiptLine(
            bedLabel: stays[i].bedLabel,
            categoryName: c.categoryName,
            nights: c.nights,
            pricePerNight: c.pricePerNight,
          ),
      ],
      from: charges.first.periodStart,
      checkOutBy: charges
          .map((c) => c.periodEnd)
          .reduce((a, b) => a.isAfter(b) ? a : b),
      method: PaymentMethod.parse(payment.method),
      mpesaCode: payment.mpesaCode,
      servedBy: servedBy.fullName,
      printCount: payment.printCount,
      graceMinutes: graceMinutesFrom(settings[SettingKeys.graceMinutes]),
      // A late-checkout payment: the guest has left; say when.
      checkedOutAt: charges.first.kind == 'late_checkout'
          ? stays.first.checkedOutAt
          : null,
      isExtension: charges.first.kind == 'extension',
      voided: voided == null
          ? null
          : ReceiptVoid(
              voidedAt: voided.voidedAt,
              voidedBy: voider!.fullName,
              reason: voided.reason,
              stay: byStay,
            ),
    );
  }
}

/// The domain's `olderPageEnd` (the repository's method of the same name
/// hides it inside the class).
ReceiptKey? receiptListOlderPageEnd(List<ReceiptKey> older) =>
    olderPageEnd(older);
