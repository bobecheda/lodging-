import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/gate.dart';
import 'package:lodging_pos/core/auth/permissions.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/core/database/database.dart';
import 'package:lodging_pos/features/shifts/data/shift_repository.dart';

import '../../../helpers/fixtures.dart';

/// A shift left open beside the one taking money when a restore was caught
/// up (story/desk-db-guards-4): on Cash, for a supervisor to close with the
/// usual blind count.
void main() {
  late TestEnv env;
  late UserAccount mary;
  late String maryShift;

  setUp(() async {
    env = TestEnv();
    env.clock.set(nairobiInstant(2026, 11, 16, 8));
    await env.createFirstSupervisor(testSetup);
    mary = await env.addReceptionist('mary');
    await env.startDrawer(counted: 1500);
    maryShift = (await env.openShift(mary)).id;
    // As a catch-up leaves it.
    await (env.db.update(
      env.db.shifts,
    )..where((s) => s.id.equals(maryShift))).write(
      ShiftsCompanion(
        afterRestore: const Value(true),
        updatedAt: Value(nairobiInstant(2026, 11, 16, 8, 1)),
      ),
    );
    env.clock.set(nairobiInstant(2026, 11, 16, 9));
  });
  tearDown(() => env.close());

  testWidgets('Cash shows it as open after the restore; the supervisor '
      'closes it with a count, back to Cash, and it goes to review', (
    tester,
  ) async {
    final app = await pumpDeskApp(tester, env);
    await signInAs(tester, 'supervisor', 'super-pass');
    await tapNav(tester, Routes.cash);
    final card = find.byKey(ValueKey('cash.afterRestore.$maryShift'));
    expect(card, findsOneWidget);
    expect(
      find.descendant(
        of: card,
        matching: find.textContaining('Desk MARY, since Mon 16 Nov 08:00'),
      ),
      findsOneWidget,
    );
    // It isn't the shift taking money.
    expect(find.byKey(const ValueKey('cash.noShift')), findsOneWidget);

    await tapKey(tester, 'cash.afterRestore.close.$maryShift');
    expect(locationOf(app), Routes.closeShift);
    await enterKey(tester, 'closeShift.count', '1500');
    await tapKey(tester, 'closeShift.submit');
    expect(find.byKey(const ValueKey('closeShift.done')), findsOneWidget);
    await tapKey(tester, 'closeShift.backToCash');
    expect(locationOf(app), Routes.cash);
    expect(card, findsNothing);

    final row = await (env.db.select(
      env.db.shifts,
    )..where((s) => s.id.equals(maryShift))).getSingle();
    expect(
      (row.status, row.afterRestore, row.needsReview),
      ('closed', true, true),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('its own receptionist can’t close it, and it doesn’t count as '
      'her shift: she opens a new one', (tester) async {
    final app = await pumpDeskApp(tester, env);
    await signInAs(tester, 'mary', 'desk-pass');
    expect(locationOf(app), Routes.shift);
    final shifts = ShiftRepository(env.db, env.audit);
    expect(await shifts.openShiftOnThisDevice(), isNull);
    expect(
      () => shifts.submitCount(mary, maryShift, 1500),
      throwsA(isA<NotPermitted>()),
    );
  });
}
