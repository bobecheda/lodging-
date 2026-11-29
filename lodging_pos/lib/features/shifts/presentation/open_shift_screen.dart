import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/gate.dart';
import '../../../app/shell/desk_shell.dart' show Avatar;
import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../../app/widgets/gate_top_bar.dart';
import '../../../app/widgets/notes.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/auth/session.dart';
import '../../../core/auth/user_account.dart';
import '../../../core/clock/clock.dart';
import '../../../core/clock/nairobi.dart';
import '../data/shift_repository.dart';
import '../domain/cash_page.dart' show firstNameOf;
import '../domain/shift.dart';
import '../domain/shift_close.dart';
import '../domain/shift_rules.dart';
import 'cash_flow_frame.dart';
import 'drawer_count_screen.dart' show CashFlow;
import 'shift_providers.dart';

/// `Tue 24 Nov 07:58`.
String _since(DateTime at) => '${formatDayDate(at)} ${formatTime(at)}';

/// The shift gate (v2 PR 7b, brief "Cash (PR 7)"; the same centred card as
/// the flows): open your shift (its float comes from the drawer and is
/// never shown), continue your own, or see whose shift is blocking the
/// desk.
class OpenShiftScreen extends ConsumerWidget {
  const OpenShiftScreen({super.key, this.returnTo});

  /// Where a user who works without a shift (a supervisor) came from, e.g.
  /// check-in. They come back there once the shift is open, or on "Back".
  final String? returnTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider);
    final open = ref.watch(currentShiftProvider).value;
    final start = user == null
        ? null
        : shiftStartFor(
            openShift: open,
            user: user,
            resumeConfirmed: ref.watch(shiftContinuedProvider),
          );

    void back() => context.go(returnTo ?? Routes.home);

    final (String title, Widget body) = switch (start) {
      ShiftBlocked(:final openShift) => _blocked(openShift),
      ResumeShift(:final shift) => (
        'Welcome back, ${firstNameOf(user!.fullName)}',
        _Resume(shift),
      ),
      // A supervisor came here by choice: they can go back, and someone
      // else's open shift blocks them too.
      ShiftReady() when open != null && open.userId != user!.id => _blocked(
        open,
        onBack: back,
      ),
      ShiftReady() => ('Open your shift', _OpenNew(user!, onBack: back)),
      _ when user != null => ('Open your shift', _OpenNew(user)),
      _ => ('Open your shift', const SizedBox.shrink()),
    };

    return CashFlowFrame(
      appBar: const GateTopBar(),
      title: title,
      subtitle: formatDayDateTime(ref.watch(clockProvider).now()),
      child: body,
    );
  }

  (String, Widget) _blocked(OpenShift shift, {VoidCallback? onBack}) =>
      ('Open your shift', _Blocked(shift, onBack: onBack));
}

class _OpenNew extends ConsumerStatefulWidget {
  const _OpenNew(this.user, {this.onBack});

  final UserAccount user;

  /// "Back", for a user who may work without a shift (sent from check-in).
  final VoidCallback? onBack;

  @override
  ConsumerState<_OpenNew> createState() => _OpenNewState();
}

/// Opening a shift (Story B): no float to type. The float is what the
/// drawer held at its last count, and the receptionist never sees it.
/// Before the starting cash is counted, the shift can't open.
class _OpenNewState extends ConsumerState<_OpenNew> {
  String? _error;
  var _busy = false;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(currentShiftProvider.notifier).open(widget.user);
    } on ShiftAlreadyOpen {
      // Someone opened one meanwhile; reload so the router re-decides.
      ref.invalidate(currentShiftProvider);
    } on NoStartingCash catch (e) {
      ref.invalidate(drawerStartedProvider);
      if (mounted) setState(() => _error = '$e');
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not open the shift: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LodgingType.of(context);
    final started = ref.watch(drawerStartedProvider).value;
    final mayCount = can(widget.user, Permission.checkDrawer);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          key: const ValueKey('shift.who'),
          children: [
            Avatar(widget.user),
            const SizedBox(width: Space.x12),
            Expanded(child: Text(widget.user.fullName, style: t.bodyMedium)),
          ],
        ),
        const SizedBox(height: Space.x20),
        if (started == false) ...[
          Note.warning(
            mayCount
                ? 'Count the starting cash first.'
                : 'The starting cash isn’t counted yet. Ask the supervisor.',
            key: const ValueKey('shift.noStartingCash'),
          ),
          const SizedBox(height: Space.x16),
          if (mayCount) ...[
            AppButton.secondary(
              key: const ValueKey('shift.countStart'),
              label: 'Count the starting cash',
              onPressed: () =>
                  context.go(Routes.drawerCountFor(CashFlow.start.code)),
            ),
            const SizedBox(height: Space.x12),
          ],
        ],
        if (_error != null) ...[
          Note.error(_error!, key: const ValueKey('shift.error')),
          const SizedBox(height: Space.x16),
        ],
        AppButton.primary(
          key: const ValueKey('shift.submit'),
          label: 'Open shift',
          busy: _busy,
          onPressed: started == true ? _submit : null,
        ),
        if (widget.onBack != null) ...[
          const SizedBox(height: Space.x12),
          AppButton.secondary(
            key: const ValueKey('shift.back'),
            label: 'Back',
            onPressed: widget.onBack,
          ),
        ],
      ],
    );
  }
}

/// A receptionist back at their open shift: since when, and Continue. No
/// figures: the close is blind (Story B).
class _Resume extends ConsumerWidget {
  const _Resume(this.shift);

  final OpenShift shift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Open since ${_since(shift.openedAt)}',
          key: const ValueKey('shift.since'),
          style: t.body.copyWith(color: c.inkSoft),
        ),
        const SizedBox(height: Space.x20),
        AppButton.primary(
          key: const ValueKey('shift.continue'),
          label: 'Continue my shift',
          onPressed: () => ref.read(shiftContinuedProvider.notifier).confirm(),
        ),
      ],
    );
  }
}

/// Someone else's shift is open on this desk: whose and since when; the
/// supervisor closes it here, anyone else is told who can.
class _Blocked extends ConsumerWidget {
  const _Blocked(this.openShift, {this.onBack});

  final OpenShift openShift;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = LodgingType.of(context);
    final first = firstNameOf(openShift.userName);
    final user = ref.watch(sessionProvider);
    final canClose =
        user != null && mayCloseShift(user, shiftUserId: openShift.userId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Note.warning(
          'Since ${_since(openShift.openedAt)}',
          key: const ValueKey('shift.blocked'),
          title: '$first’s shift must be closed first',
        ),
        const SizedBox(height: Space.x16),
        if (canClose)
          AppButton.primary(
            key: const ValueKey('shift.closeOther'),
            label: 'Close $first’s shift',
            onPressed: () => context.go(Routes.closeShiftFor(openShift.id)),
          )
        else
          Text(
            'Ask $first or the supervisor.',
            key: const ValueKey('shift.askToClose'),
            style: t.body,
          ),
        const SizedBox(height: Space.x12),
        if (onBack != null) ...[
          AppButton.secondary(
            key: const ValueKey('shift.back'),
            label: 'Back',
            onPressed: onBack,
          ),
          const SizedBox(height: Space.x12),
        ],
        AppButton.secondary(
          key: const ValueKey('shift.signOut'),
          label: 'Sign out',
          onPressed: () => ref.read(sessionProvider.notifier).signOut(),
        ),
      ],
    );
  }
}
