import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/auth/permissions.dart';
import '../../core/auth/session.dart';
import '../../core/support_contact.dart';
import '../../core/sync/cloud.dart';
import '../../core/sync/restored_rows.dart';

part 'catch_up.g.dart';

/// The refusal screen's last step (story/desk-db-guards-3): the owner
/// brings the records back with the technician's code. What it says, in
/// plain words.

/// The last catch-up, shown once on the sign-in screen that follows it;
/// cleared by the next sign-in.
@Riverpod(keepAlive: true)
class CaughtUp extends _$CaughtUp {
  @override
  CatchUpReport? build() {
    ref.listen(sessionProvider, (_, next) {
      if (next != null) state = null;
    });
    return null;
  }

  void show(CatchUpReport report) => state = report;
}

/// The sign-in screen's note after a catch-up: what came back, then what
/// was sorted out (story/desk-db-guards-4), one line each.
String caughtUpText(CatchUpReport report) {
  final added = report.added.values.fold(0, (a, b) => a + b);
  final updated = report.updated.values.fold(0, (a, b) => a + b);
  final staff = report.withoutPassword;
  final summary = [
    'The records are back from the cloud: $added added, $updated brought '
        'up to date.',
    if (staff > 0)
      '$staff ${staff == 1 ? 'person' : 'people'} came back without a '
          'password: the supervisor or owner gives them a new one in Staff.',
    'Type in the paper receipt book’s entries now.',
  ].join(' ');
  if (report.fixes.isEmpty) return summary;
  return [
    summary,
    '',
    'Work on this PC that hadn’t reached the cloud was sorted out (it is '
        'in the audit trail):',
    for (final line in report.fixes) '• $line',
  ].join('\n');
}

/// Why the catch-up didn't happen, for the owner; never a raw error.
String catchUpRefusedText(Object error) => switch (error) {
  CatchUpCodeRefused(problem: CatchUpCodeProblem.wrong, :final triesLeft) =>
    'That code isn’t right. $triesLeft '
        '${triesLeft == 1 ? 'try' : 'tries'} left.',
  CatchUpCodeRefused(problem: CatchUpCodeProblem.expired) =>
    'That code has expired (codes last 30 minutes). Ask $supportName for '
        'a new one.',
  CatchUpCodeRefused(problem: CatchUpCodeProblem.used) =>
    'That code can’t be used any more. Ask $supportName for a new one.',
  CatchUpCodeRefused(problem: CatchUpCodeProblem.none) =>
    'There is no code for this desk. Ask $supportName for one.',
  CloudSignInRefused() =>
    'The cloud didn’t accept the owner’s password. Use the password you '
        'sign in with on the phone.',
  CloudOffline() =>
    'No internet. Nothing was changed. Connect this PC and try again.',
  CatchUpClash(:final clashes) => [
    'Work on this PC that hasn’t reached the cloud clashes with it, so '
        'nothing was changed. Call $supportName:',
    ...clashes,
  ].join('\n'),
  CatchUpNotNeeded() => 'This desk isn’t behind the cloud.',
  NotPermitted() => 'Only the owner can bring the records back.',
  _ =>
    'The records couldn’t be brought back. Nothing was changed. Call '
        '$supportName.',
};

/// After a refusal, empties only the field that was wrong: the code after
/// a code refusal, the password after a password refusal; nothing after a
/// lost connection, so the owner just tries again.
void clearRefusedField(
  Object error, {
  required TextEditingController code,
  required TextEditingController password,
}) {
  switch (error) {
    case CatchUpCodeRefused():
      code.clear();
    case CloudSignInRefused():
      password.clear();
  }
}
