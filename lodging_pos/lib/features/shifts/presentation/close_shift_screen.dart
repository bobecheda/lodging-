import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/gate.dart';
import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../../app/widgets/labeled_field.dart';
import '../../../app/widgets/money_input.dart';
import '../../../app/widgets/notes.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/auth/session.dart';
import '../../../core/clock/nairobi.dart';
import '../../../core/money/kes.dart';
import '../../backup/presentation/backup_providers.dart';
import '../data/shift_repository.dart';
import '../domain/cash_page.dart' show firstNameOf;
import '../domain/shift.dart';
import '../domain/shift_close.dart';
import 'cash_flow_frame.dart';
import 'shift_providers.dart';

/// FD-11 "Close shift", blind (Story B; v2 PR 7b, brief "Cash (PR 7)"): a
/// focused flow, one centred card. Count the cash; a count that matches
/// closes the shift. One that doesn't says so, with no amount and no short
/// or over, and asks for one recount; a recount that still doesn't match
/// asks why, and the shift closes anyway, for review. Each count is saved
/// on the shift before the next is asked for, so leaving and coming back
/// resumes at the same stage. Only users with `viewShiftTotals` (supervisor,
/// owner) see any figure, and only once the shift is closed.
class CloseShiftScreen extends ConsumerStatefulWidget {
  const CloseShiftScreen({super.key, this.shiftId});

  /// Someone else's shift (`?shift=`); null closes your own.
  final String? shiftId;

  @override
  ConsumerState<CloseShiftScreen> createState() => _CloseShiftScreenState();
}

class _CloseShiftScreenState extends ConsumerState<CloseShiftScreen> {
  final _count = TextEditingController();
  final _reason = TextEditingController();
  CloseFigures? _closed;
  var _needsReview = false;
  String? _countError;
  String? _reasonError;
  String? _problem;
  var _busy = false;
  OpenShift? _lastShift;

  @override
  void dispose() {
    _count.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await action();
    } on ShiftCloseRefused catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } on NotPermitted {
      if (mounted) setState(() => _problem = 'You can’t close this shift.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _closedWith(
    OpenShift shift,
    CloseFigures figures, {
    bool review = false,
  }) {
    final user = ref.read(sessionProvider)!;
    // The day's takings go into a backup straight away, in the background.
    ref.read(backupsProvider.notifier).afterShiftClose(user);
    setState(() {
      _closed = figures;
      _needsReview = review;
    });
    // Someone else's shift: the device is free now. (Your own is let go on
    // Sign out, so the gate doesn't take this screen away first.)
    if (shift.userId != user.id) ref.invalidate(currentShiftProvider);
  }

  Future<void> _submitCount(OpenShift shift) async {
    final user = ref.read(sessionProvider);
    final amount = parseKes(_count.text);
    final problem = countError(amount);
    setState(() => _countError = problem);
    if (user == null || problem != null) return;
    await _run(() async {
      final result = await ref
          .read(shiftRepositoryProvider)
          .submitCount(user, shift.id, amount!);
      if (!mounted) return;
      _count.clear();
      switch (result) {
        case CountClosed(:final figures):
          _closedWith(shift, figures);
        case CountAgain() || ReasonNeeded():
          ref.invalidate(closeStageProvider(shift.id));
      }
    });
  }

  Future<void> _submitReason(OpenShift shift) async {
    final user = ref.read(sessionProvider);
    final problem = closeReasonError(_reason.text);
    setState(() => _reasonError = problem);
    if (user == null || problem != null) return;
    await _run(() async {
      final figures = await ref
          .read(shiftRepositoryProvider)
          .closeWithReason(user, shift.id, _reason.text);
      if (mounted) _closedWith(shift, figures, review: true);
    });
  }

  void _signOut() {
    ref.read(sessionProvider.notifier).signOut();
    ref.invalidate(currentShiftProvider);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider);
    final id = widget.shiftId;
    final AsyncValue<OpenShift?> found = id == null
        ? ref.watch(currentShiftProvider)
        : ref.watch(openShiftByIdProvider(id));
    // Keep the shift being closed on screen after it's closed.
    final shift = _lastShift = found.value ?? _lastShift;
    final seesFigures = user != null && can(user, Permission.viewShiftTotals);

    final closed = _closed;
    final Widget body;
    if (user == null) {
      body = const SizedBox.shrink();
    } else if (closed != null && shift != null) {
      body = _doneStep(
        closed,
        // From Cash (`?shift=`), even your own shift open after a restore:
        // back to Cash, your shift taking money carries on.
        own: id == null && shift.userId == user.id,
        seesFigures: seesFigures,
      );
    } else if (shift == null || (id == null && shift.userId != user.id)) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Note.info(
            'You have no open shift on this computer.',
            key: ValueKey('closeShift.none'),
          ),
          const SizedBox(height: Space.x16),
          _back(),
        ],
      );
    } else {
      body = switch (ref.watch(closeStageProvider(shift.id)).value) {
        null => const SizedBox(
          height: 120,
          child: Center(child: CircularProgressIndicator()),
        ),
        CountStage.reason => _reasonStep(shift),
        final stage => _countStep(shift, recount: stage == CountStage.recount),
      };
    }

    return CashFlowFrame(
      title: 'Close shift',
      subtitle: shift == null
          ? null
          : '${firstNameOf(shift.userName)} · since '
                '${formatDayDate(shift.openedAt)} ${formatTime(shift.openedAt)}',
      child: body,
    );
  }

  /// Close shift has its own way back: to the beds, or to Cash when closing
  /// someone else's shift. The stage is saved on the shift, so leaving
  /// mid-close gives no fresh first count.
  Widget _back() {
    final user = ref.read(sessionProvider);
    final toCash = widget.shiftId != null;
    return AppButton.secondary(
      key: const ValueKey('closeShift.back'),
      label: toCash ? 'Back to Cash' : 'Back to beds',
      onPressed: () => context.go(toCash ? Routes.cash : Routes.homeFor(user)),
    );
  }

  Widget _countStep(OpenShift shift, {required bool recount}) {
    final t = LodgingType.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (recount) ...[
          const FlowBanner(
            closeCountAgainMessage,
            key: ValueKey('closeShift.countAgain'),
          ),
          const SizedBox(height: Space.x16),
        ] else ...[
          Text('Count all the cash in the drawer.', style: t.body),
          const SizedBox(height: Space.x16),
        ],
        MoneyInput(
          label: 'Cash counted',
          controller: _count,
          fieldKey: const ValueKey('closeShift.count'),
          large: true,
          autofocus: true,
          errorText: _countError,
          onSubmitted: (_) => _submitCount(shift),
        ),
        ..._problemLine(),
        const SizedBox(height: Space.x20),
        AppButton.primary(
          key: const ValueKey('closeShift.submit'),
          label: recount ? 'Submit the recount' : 'Submit the count',
          busy: _busy,
          onPressed: () => _submitCount(shift),
        ),
        const SizedBox(height: Space.x8),
        const FlowMeta(
          'A closed shift can’t be reopened.',
          key: ValueKey('closeShift.final'),
          center: true,
        ),
        const SizedBox(height: Space.x16),
        _back(),
      ],
    );
  }

  List<Widget> _problemLine() => [
    if (_problem case final p?) ...[
      const SizedBox(height: Space.x12),
      Note.error(p, key: const ValueKey('closeShift.problem')),
    ],
  ];

  Widget _reasonStep(OpenShift shift) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const FlowBanner(
        reasonNeededMessage,
        key: ValueKey('closeShift.reasonNeeded'),
      ),
      const SizedBox(height: Space.x16),
      LabeledField(
        label: 'Reason',
        controller: _reason,
        fieldKey: const ValueKey('closeShift.reason'),
        errorText: _reasonError,
        autofocus: true,
        helperText: reasonHelper,
        counterText: reasonCounter(_reason.text),
        onChanged: (_) => setState(() {}),
      ),
      ..._problemLine(),
      const SizedBox(height: Space.x20),
      AppButton.primary(
        key: const ValueKey('closeShift.confirm'),
        label: 'Close shift',
        busy: _busy,
        onPressed: () => _submitReason(shift),
      ),
      const SizedBox(height: Space.x8),
      const FlowMeta('A closed shift can’t be reopened.', center: true),
      const SizedBox(height: Space.x16),
      _back(),
    ],
  );

  Widget _doneStep(
    CloseFigures f, {
    required bool own,
    required bool seesFigures,
  }) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Column(
      key: const ValueKey('closeShift.done'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FlowDone('Shift closed'),
        const SizedBox(height: Space.x8),
        Text(
          _needsReview
              ? 'Your count and reason are recorded for review.'
              : 'Your count is recorded.',
          key: const ValueKey('closeShift.recorded'),
          style: t.body.copyWith(color: c.inkSoft),
        ),
        if (seesFigures) ...[
          const SizedBox(height: Space.x16),
          Container(
            key: const ValueKey('closeShift.figures'),
            padding: const EdgeInsets.all(Space.x16),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(Radii.control),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Row('Expected', formatKes(f.expectedCash)),
                _Row('Counted', formatKes(f.counted)),
                if (recountLine(f.firstCount, f.counted) case final line?)
                  Text(line, style: t.secondary.copyWith(color: c.muted)),
                _Row(
                  'Variance',
                  varianceLabel(f.variance),
                  strong: true,
                  valueKey: 'closeShift.variance',
                  valueColour: f.variance == 0 ? c.green : c.redText,
                ),
                _Row('M-Pesa taken', formatKes(f.expectedPaybill)),
              ],
            ),
          ),
        ],
        const SizedBox(height: Space.x20),
        if (own)
          AppButton.primary(
            key: const ValueKey('closeShift.signOut'),
            label: 'Sign out',
            onPressed: _signOut,
          )
        else
          AppButton.primary(
            key: const ValueKey('closeShift.backToCash'),
            label: 'Back to Cash',
            onPressed: () => context.go(Routes.cash),
          ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(
    this.label,
    this.value, {
    this.strong = false,
    this.valueKey,
    this.valueColour,
  });

  final String label;
  final String value;
  final bool strong;
  final String? valueKey;
  final Color? valueColour;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.x4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: (strong ? t.bodyMedium : t.body).copyWith(
                color: strong ? c.ink : c.inkSoft,
              ),
            ),
          ),
          Text(
            value,
            key: switch (valueKey) {
              final String k => ValueKey<String>(k),
              null => null,
            },
            style: t.moneySmall.copyWith(color: valueColour),
          ),
        ],
      ),
    );
  }
}
