import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/app/gate.dart';
import 'package:lodging_pos/app/router.dart';

import '../../../helpers/fixtures.dart';

/// Open shift, the gate (v2 PR 7b, brief "Cash (PR 7)"): the same centred
/// card as the flows, with today's date and time (decision 9).
void main() {
  late TestEnv env;

  setUp(() async {
    env = TestEnv();
    await env.createFirstSupervisor(testSetup);
  });
  tearDown(() => env.close());

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  testWidgets('a receptionist opens her shift: who, Open shift, no float', (
    tester,
  ) async {
    await env.addReceptionist('mary');
    await env.startDrawer(counted: 1500);
    final app = await pumpDeskApp(tester, env);
    await signInAs(tester, 'mary', 'desk-pass');
    expect(locationOf(app), Routes.shift);
    expect(text(tester, 'flow.title'), 'Open your shift');
    expect(text(tester, 'flow.subtitle'), 'Wed 14 Oct · 22:00');
    expect(find.text('Desk MARY'), findsOneWidget);
    expect(find.textContaining('1,500'), findsNothing);
    expect(find.byKey(const ValueKey('shift.back')), findsNothing);
    await tapKey(tester, 'shift.submit');
    expect(locationOf(app), Routes.home);
  });

  testWidgets('no starting cash, receptionist: ask the supervisor', (
    tester,
  ) async {
    await env.addReceptionist('mary');
    await pumpDeskApp(tester, env);
    await signInAs(tester, 'mary', 'desk-pass');
    expect(
      find.text('The starting cash isn’t counted yet. Ask the supervisor.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('shift.countStart')), findsNothing);
    await tapKey(tester, 'shift.submit'); // disabled
    expect(await env.db.select(env.db.shifts).get(), isEmpty);
  });

  testWidgets('no starting cash, supervisor sent from check-in: count it '
      'first; Back returns', (tester) async {
    final app = await pumpDeskApp(tester, env);
    await signInAs(tester, 'supervisor', 'super-pass');
    app.read(routerProvider).go(Routes.shiftThen(Routes.checkIn));
    await tester.pumpAndSettle();
    expect(find.text('Count the starting cash first.'), findsOneWidget);
    await tapKey(tester, 'shift.countStart');
    expect(locationOf(app), Routes.drawerCount);
    expect(text(tester, 'flow.title'), 'Starting cash');

    app.read(routerProvider).go(Routes.shiftThen(Routes.checkIn));
    await tester.pumpAndSettle();
    await tapKey(tester, 'shift.back');
    expect(locationOf(app), isNot(Routes.shift));
  });

  testWidgets('resume: "Welcome back", since when, Continue my shift', (
    tester,
  ) async {
    final mary = await env.addReceptionist('mary');
    await env.openShift(mary, startingCash: 800);
    final app = await pumpDeskApp(tester, env);
    await signInAs(tester, 'mary', 'desk-pass');
    expect(text(tester, 'flow.title'), 'Welcome back, Desk');
    expect(text(tester, 'shift.since'), 'Open since Wed 14 Oct 22:00');
    expect(find.text('Continue my shift'), findsOneWidget);
    expect(find.textContaining('KES'), findsNothing);
    await tapKey(tester, 'shift.continue');
    expect(locationOf(app), Routes.home);
  });

  testWidgets('another shift open: the receptionist is told to ask; the '
      'supervisor may close it', (tester) async {
    final mary = await env.addReceptionist('mary');
    await env.addReceptionist('tom');
    await env.openShift(mary, startingCash: 800);
    final app = await pumpDeskApp(tester, env);
    await signInAs(tester, 'tom', 'desk-pass');
    expect(find.text('Desk’s shift must be closed first'), findsOneWidget);
    expect(find.text('Since Wed 14 Oct 22:00'), findsOneWidget);
    expect(text(tester, 'shift.askToClose'), 'Ask Desk or the supervisor.');
    expect(find.byKey(const ValueKey('shift.closeOther')), findsNothing);
    await tapKey(tester, 'shift.signOut');
    expect(locationOf(app), Routes.login);

    await signInAs(tester, 'supervisor', 'super-pass');
    app.read(routerProvider).go(Routes.shiftThen(Routes.home));
    await tester.pumpAndSettle();
    expect(find.text('Close Desk’s shift'), findsOneWidget);
    await tapKey(tester, 'shift.closeOther');
    expect(locationOf(app), Routes.closeShift);
  });
}
