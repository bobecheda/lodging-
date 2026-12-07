/// What the owner's reports are worked out from (PR 10): the rows the
/// phone reads from the cloud, or a desk reads from its own database (the
/// parity tests). Pure Dart.
library;

import '../../dashboard/domain/dashboard.dart';
import '../../stays/domain/stay_rules.dart';

/// One `stay_charges` row.
final class ReportCharge {
  const ReportCharge({
    required this.kind,
    required this.nights,
    required this.periodStart,
    required this.periodEnd,
    required this.createdAt,
    required this.categoryName,
    required this.pricePerNight,
    required this.paymentId,
  });

  final ChargeKind kind;
  final int nights;

  /// UTC: the paid-until it moved on from (an extension's or a late
  /// checkout's), and the one it moved to.
  final DateTime periodStart;
  final DateTime periodEnd;

  /// UTC: when the desk recorded it.
  final DateTime createdAt;
  final String categoryName;
  final int pricePerNight;
  final String paymentId;
}

/// One stay, with its charges (those the report needs; never its guest).
final class ReportStay {
  const ReportStay({
    required this.id,
    required this.bedId,
    required this.checkInAt,
    required this.charges,
    this.checkedOutAt,
    this.voidedAt,
    this.refundedNights = 0,
  });

  final String id;
  final String bedId;

  /// UTC.
  final DateTime checkInAt;
  final DateTime? checkedOutAt;

  /// When the stay was voided; null if it wasn't.
  final DateTime? voidedAt;

  /// Nights a refund took back (its request not rejected).
  final int refundedNights;
  final List<ReportCharge> charges;

  bool get voided => voidedAt != null;

  /// For the shared nights rules ([soldNights], [nightsLetByCategory]).
  StayNights get nights => StayNights(
    charges: [
      for (final c in charges)
        ChargeNights(
          nights: c.nights,
          periodEnd: c.periodEnd,
          categoryName: c.categoryName,
          pricePerNight: c.pricePerNight,
        ),
    ],
    voided: voided,
    refundedNights: refundedNights,
  );

  /// The check-in's payment: one for every bed let together.
  String? get checkInPaymentId => charges
      .where((c) => c.kind == ChargeKind.checkIn)
      .map((c) => c.paymentId)
      .firstOrNull;
}

/// An active bed in an open room, as it is now (beds keep no history).
final class ReportBed {
  const ReportBed({
    required this.id,
    required this.roomNumber,
    required this.label,
    required this.categoryName,
  });

  final String id;
  final String roomNumber;

  /// `A` or `B`.
  final String label;
  final String categoryName;

  /// "Room 4 · Bed A", as the desk names a bed.
  String get name => 'Room $roomNumber · Bed $label';
}

/// Everything the reports need for one month and the span it is compared
/// with.
final class ReportRows {
  const ReportRows({
    required this.moves,
    required this.stays,
    required this.beds,
    required this.graceMinutes,
  });

  /// Payments received and refunds paid, voided ones marked.
  final List<MoneyMove> moves;
  final List<ReportStay> stays;

  /// Active beds in open rooms now.
  final List<ReportBed> beds;
  final int graceMinutes;

  /// How many [beds] ([bedNightsAvailable]).
  int get activeBeds => beds.length;
}
