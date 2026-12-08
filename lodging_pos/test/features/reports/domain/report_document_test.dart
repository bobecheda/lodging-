import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/features/dashboard/domain/dashboard.dart';
import 'package:lodging_pos/features/payments/domain/payment_rules.dart';
import 'package:lodging_pos/features/reports/domain/cash_staff.dart';
import 'package:lodging_pos/features/reports/domain/monthly_summary.dart';
import 'package:lodging_pos/features/reports/domain/occupancy_beds.dart';
import 'package:lodging_pos/features/reports/domain/report_document.dart';
import 'package:lodging_pos/features/reports/domain/report_month.dart';
import 'package:lodging_pos/features/reports/domain/report_rows.dart';
import 'package:lodging_pos/features/shifts/domain/drawer.dart';
import 'package:lodging_pos/features/stays/domain/stay_rules.dart';

/// The report as a document (PR 10c): what the PDF says, in the screen's
/// words and figures, for the month shown.
void main() {
  DateTime at(int month, int day, [int hour = 0, int minute = 0]) =>
      nairobiInstant(2026, month, day, hour, minute);
  const dec = ReportMonth(2026, 12);
  // Saturday 5 Dec 2026, 09:30; the PDF is made at 09:41.
  final loaded = at(12, 5, 9, 30);
  final generated = at(12, 5, 9, 41);

  const beds = [
    ReportBed(id: 'b-1', roomNumber: '1', label: 'A', categoryName: 'Deluxe'),
    ReportBed(id: 'b-2', roomNumber: '1', label: 'B', categoryName: 'Deluxe'),
  ];
  ReportStay stay(String id, DateTime checkIn, {int nights = 1}) {
    final t = toNairobi(checkIn);
    final end = addNairobiDays(
      nairobiInstant(t.year, t.month, t.day + 1, 10),
      nights - 1,
    );
    return ReportStay(
      id: id,
      bedId: 'b-1',
      checkInAt: checkIn,
      checkedOutAt: end,
      charges: [
        ReportCharge(
          kind: ChargeKind.checkIn,
          nights: nights,
          periodStart: checkIn,
          periodEnd: end,
          createdAt: checkIn,
          categoryName: 'Deluxe',
          pricePerNight: 700,
          paymentId: 'p-$id',
        ),
      ],
    );
  }

  final rows = ReportRows(
    moves: [
      MoneyMove(
        at: at(12, 1, 19),
        amount: 1400,
        method: PaymentMethod.cash,
        isPayout: false,
        voided: false,
      ),
      MoneyMove(
        at: at(11, 3, 19),
        amount: 700,
        method: PaymentMethod.paybill,
        isPayout: false,
        voided: false,
      ),
      MoneyMove(
        at: at(12, 2, 19),
        amount: 700,
        method: PaymentMethod.cash,
        isPayout: false,
        voided: true,
      ),
    ],
    stays: [stay('s-1', at(12, 1, 19), nights: 2)],
    beds: beds,
    graceMinutes: 60,
  );
  final staff = StaffRows(
    chain: drawerChain(
      shifts: [
        ChainShift(
          id: 'sh-1',
          userId: 'u-amina',
          userName: 'Amina Otieno',
          openedAt: at(12, 1, 6),
          openingFloat: 0,
          closedAt: at(12, 1, 14),
          expectedCash: 1400,
          firstCount: 1100,
          counted: 1100,
          needsReview: true,
        ),
      ],
      starts: const [],
      counts: const [],
    ),
    decisions: const {},
  );
  final summary = monthlySummary(rows, dec, now: loaded);
  final cashStaff = cashAndStaff(staff, dec, now: loaded);
  final occupancy = occupancyAndBeds(rows, dec, now: loaded);
  ReportDocument doc({bool offline = false}) => reportDocument(
    lodgingName: 'UB40',
    summary: summary,
    cashStaff: cashStaff,
    occupancy: occupancy,
    loadedAt: loaded,
    generatedAt: generated,
    offline: offline,
  );

  ReportCard card(ReportDocument d, String title) =>
      [for (final s in d.sections) ...s.cards]
          .singleWhere((c) => c.title == title);
  ReportLine line(ReportCard c, String label) =>
      c.items.whereType<ReportLine>().firstWhere((l) => l.label == label);

  test('the head: the lodging, "Monthly report", the month as the picker '
      'says it, and "Generated" with the year and time', () {
    final d = doc();
    expect(d.lodgingName, 'UB40');
    expect(d.title, 'Monthly report');
    expect(d.month, 'December 2026 (to date)');
    expect(d.generated, 'Generated Sat 5 Dec 2026, 09:41');
    expect(
      generatedLine(at(12, 31, 21, 5)),
      'Generated Thu 31 Dec 2026, 21:05',
    );
    expect(d.loadedNote, isNull);
    expect(
      doc(offline: true).loadedNote,
      'No internet: the figures as loaded Sat 5 Dec, 09:30.',
    );
  });

  test('the three reports, in the screen’s order, card by card', () {
    expect(
      [
        for (final s in doc().sections) ...[
          '# ${s.title}',
          for (final c in s.cards) c.title,
        ],
      ],
      [
        '# Monthly summary',
        'Net revenue · December 2026',
        'Cash vs M-Pesa',
        'Occupancy',
        'By category',
        'Counts',
        '# Cash & staff',
        'Staff',
        'Drawer',
        '# Occupancy & beds',
        'Occupancy by day',
        'Occupancy by category',
        'Stays',
        'Overstays',
        'Beds',
      ],
    );
  });

  test('the Monthly summary: the screen’s figures; the change lines in '
      'words', () {
    final d = doc();
    final net = card(d, 'Net revenue · December 2026');
    expect(line(net, 'Net revenue').value, 'KES 1,400');
    expect(line(net, 'Net revenue').detail, 'Up 100% vs November');
    expect(changeWords(summary.netLine), 'Up 100% vs November');
    expect(changeWords('▼ 5 pts vs November'), 'Down 5 pts vs November');
    expect(changeWords('Same vs November'), 'Same vs November');
    expect(line(net, 'Received').value, 'KES 1,400');
    expect(line(net, 'Refunds paid').value, 'KES 0');
    expect(
      net.items.whereType<ReportNote>().single.text,
      'KES 700 voided, not counted.',
    );
    expect(line(card(d, 'Cash vs M-Pesa'), 'Cash · 100%').value, 'KES 1,400');
    final occ = line(card(d, 'Occupancy'), 'Occupancy');
    expect(occ.value, '${summary.occupancy}%');
    expect(occ.detail, startsWith('2 of 10 bed-nights let · '));
    final deluxe = line(card(d, 'By category'), 'Deluxe');
    expect(deluxe.value, 'KES 1,400');
    expect(deluxe.detail, '2 nights · avg KES 700 a night');
    final counts = card(d, 'Counts');
    expect(line(counts, 'Check-ins').value, '1');
    expect(line(counts, 'Voids').value, '1 · KES 700');
  });

  test('Cash & staff: each person opened up, their shifts, the drawer', () {
    final staffCard = card(doc(), 'Staff');
    final amina = line(staffCard, 'Amina Otieno');
    expect(amina.strong, isTrue);
    expect(amina.detail, cashStaff.people.single.summaryLine);
    expect(amina.detail, '1 shift · 1 needed review · short KES 300');
    final review = line(staffCard, 'Needed review');
    expect(
      (review.value, review.detail, review.indent),
      ('1', '0 approved · 0 rejected · 1 waiting', true),
    );
    final shift = line(staffCard, formatDayDateTime(at(12, 1, 6)));
    expect(shift.value, 'Short KES 300 · waiting for review');
    expect(shift.detail, 'Expected KES 1,400 · counted KES 1,100');
    final drawer = card(doc(), 'Drawer');
    expect(line(drawer, 'Checks').value, '0');
    expect(line(drawer, 'Collections').value, 'None');
  });

  test('someone with no shift: their voids and requests and one "No '
      'shifts" line, no shift figures', () {
    final withVoider = cashAndStaff(
      StaffRows(
        chain: staff.chain,
        decisions: staff.decisions,
        voids: [(by: 'u-owner', at: at(12, 2, 9))],
        names: const {'u-owner': 'Owner Wanjiru'},
      ),
      dec,
      now: loaded,
    );
    final d = reportDocument(
      lodgingName: 'UB40',
      summary: summary,
      cashStaff: withVoider,
      occupancy: occupancy,
      loadedAt: loaded,
      generatedAt: generated,
    );
    final lines = card(d, 'Staff').items.whereType<ReportLine>().toList();
    final from = lines.indexWhere((l) => l.label == 'Owner Wanjiru');
    expect(lines[from].detail, 'No shifts · 1 void');
    expect(
      [for (final l in lines.skip(from + 1)) (l.label, l.value)],
      [('Voids made', '1'), ('Refunds requested', '0'), ('No shifts', '')],
    );
  });

  test('Occupancy & beds: a bar a day, the chart in the screen reader’s '
      'words, and the rest', () {
    final day = card(doc(), 'Occupancy by day');
    final bars = day.items.whereType<ReportBars>().single;
    expect(bars.days, hasLength(occupancy.days.length));
    expect(bars.days.first.day, 'Tue 1 Dec');
    expect(bars.days.last.today, isTrue);
    expect((bars.first, bars.last), ('Tue 1 Dec', 'Today'));
    expect(
      [for (final n in day.items.whereType<ReportNote>()) n.text],
      [occupancyWords(occupancy), weekdaysLine(occupancy)],
    );
    expect(occupancyWords(occupancy), contains('highest 50% on Tue 1 Dec'));
    expect(line(card(doc(), 'Stays'), 'Average length').value, '2 nights');
    expect(line(card(doc(), 'Overstays'), 'Longest').value, '—');
    final bedsCard = card(doc(), 'Beds');
    expect(
      [for (final s in bedsCard.items.whereType<ReportSubheading>()) s.text],
      ['Most let', 'Least let'],
    );
    expect(line(bedsCard, 'Room 1 · Bed A').value, '2 nights');
  });

  test('nights and days in words', () {
    expect(nightsLabel(1), '1 night');
    expect(nightsLabel(3), '3 nights');
    expect(reportDay(DateTime.utc(2026, 10, 23)), 'Fri 23 Oct');
  });
}
