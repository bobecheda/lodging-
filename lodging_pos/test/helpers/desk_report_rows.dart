import 'package:lodging_pos/core/database/database.dart';
import 'package:lodging_pos/core/settings/setting_defaults.dart';
import 'package:lodging_pos/features/dashboard/domain/dashboard.dart';
import 'package:lodging_pos/features/payments/domain/payment_rules.dart';
import 'package:lodging_pos/features/reports/domain/report_rows.dart';
import 'package:lodging_pos/features/setup/domain/prices_settings.dart';
import 'package:lodging_pos/features/stays/domain/stay_rules.dart';

/// The reports' rows from a desk's own database, every row (no window):
/// for the parity tests only (the desk has no Reports yet; after go-live).
/// The phone's report, from the rows the desk pushed, must equal the one
/// worked out from these.
Future<ReportRows> deskReportRows(AppDatabase db) async {
  final voidedAt = {
    for (final v in await db.select(db.voids).get())
      (v.targetType, v.targetId): v.voidedAt,
  };
  final rejected = {
    for (final d in await (db.select(
      db.refundDecisions,
    )..where((d) => d.decision.equals('rejected'))).get())
      d.refundId,
  };
  final refunds = await db.select(db.refunds).get();
  final refunded = {
    for (final r in refunds)
      if (!rejected.contains(r.id)) r.stayId: r.nights,
  };
  final charges = <String, List<ReportCharge>>{};
  for (final c in await db.select(db.stayCharges).get()) {
    (charges[c.stayId] ??= []).add(
      ReportCharge(
        kind: ChargeKind.parse(c.kind),
        nights: c.nights,
        periodStart: c.periodStart,
        periodEnd: c.periodEnd,
        createdAt: c.createdAt,
        categoryName: c.categoryName,
        pricePerNight: c.pricePerNight,
        paymentId: c.paymentId,
      ),
    );
  }
  final rooms = {
    for (final r in await (db.select(
      db.rooms,
    )..where((r) => r.isActive.equals(true))).get())
      r.id,
  };
  final grace = await (db.select(
    db.settings,
  )..where((s) => s.key.equals(SettingKeys.graceMinutes))).getSingleOrNull();
  return ReportRows(
    moves: [
      for (final p in await db.select(db.payments).get())
        MoneyMove(
          at: p.receivedAt,
          amount: p.amount,
          method: PaymentMethod.parse(p.method),
          isPayout: false,
          voided: voidedAt.containsKey(('payment', p.id)),
        ),
      for (final r in refunds)
        if (r.paidAt case final paidAt?)
          MoneyMove(
            at: paidAt,
            amount: r.amount,
            method: PaymentMethod.parse(r.method!),
            isPayout: true,
            voided: voidedAt.containsKey(('refund', r.id)),
          ),
    ],
    stays: [
      for (final s in await db.select(db.stays).get())
        ReportStay(
          id: s.id,
          bedId: s.bedId,
          checkInAt: s.checkInAt,
          checkedOutAt: s.checkedOutAt,
          voidedAt: voidedAt[('stay', s.id)],
          refundedNights: refunded[s.id] ?? 0,
          charges: charges[s.id] ?? const [],
        ),
    ],
    activeBeds: [
      for (final b in await (db.select(
        db.beds,
      )..where((b) => b.isActive.equals(true))).get())
        if (rooms.contains(b.roomId)) b,
    ].length,
    graceMinutes: graceMinutesFrom(grace?.value),
  );
}
