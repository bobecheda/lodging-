import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/gate.dart';
import '../../../app/shell/desk_shell.dart' show Avatar;
import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../../app/widgets/labeled_dropdown.dart';
import '../../../app/widgets/labeled_field.dart';
import '../../../app/widgets/money_input.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/auth/session.dart';
import '../../../core/auth/user_account.dart';
import '../../../core/money/kes.dart';
import '../data/drawer_repository.dart';
import '../data/shift_repository.dart';
import '../domain/cash_page.dart' show firstNameOf;
import '../domain/drawer.dart';
import '../domain/shift_close.dart';
import 'cash_flow_frame.dart';
import 'shift_providers.dart';

/// Which count of the drawer (v2 PR 7b).
enum CashFlow {
  check('check', 'Count drawer', 'Counted'),
  collect('collect', 'Collect cash', 'Collected'),
  start('start', 'Starting cash', 'Counted');

  const CashFlow(this.code, this.title, this.doneWord);

  /// `/cash/count?kind=…`.
  final String code;
  final String title;
  final String doneWord;

  static CashFlow parse(String? code) => switch (code) {
    'collect' => collect,
    'start' => start,
    _ => check,
  };
}

enum _Step { loading, refused, present, count, recount, reason, removed, done }

/// The drawer's counts as focused flows (Story B1/B2; brief "Cash (PR 7)"):
///
/// 1. **Who is here**: the person on shift, or (none open) whoever is at
///    the desk, confirms with their own password. The starting cash takes
///    an active receptionist only, and skips this step when there is none
///    (decision 5).
/// 2. **Count**, blind: a miss asks for one recount, a second for a reason.
///    The starting cash is one count.
/// 3. A collection then says what is taken away.
/// 4. **Done**: "Counted" or "Collected", never a figure; a collection's
///    figures stay behind "Show the week's figures".
///
/// Back and Esc only on Who is here and Done (decision 6): from the count
/// on, the only way out is to finish. If the flow is left anyway (auto-lock,
/// a crash, a sign-out) after a miss, the next count resumes at the recount
/// or the reason (`DrawerRepository.pendingCount`).
class DrawerCountScreen extends ConsumerStatefulWidget {
  const DrawerCountScreen({super.key, required this.flow});

  final CashFlow flow;

  @override
  ConsumerState<DrawerCountScreen> createState() => _DrawerCountScreenState();
}

class _DrawerCountScreenState extends ConsumerState<DrawerCountScreen> {
  final _password = TextEditingController();
  final _count = TextEditingController();
  final _reason = TextEditingController();
  final _removed = TextEditingController();
  var _step = _Step.loading;

  /// The person on shift, fixed; or null with [_choices] to pick from.
  UserAccount? _onShift;
  List<UserAccount> _choices = const [];
  String? _chosenId;
  var _showPassword = false;
  CosignToken? _token;
  int? _firstCount;
  int? _recount;
  DrawerEventRow? _saved;
  var _showWeek = false;
  String? _error;
  var _busy = false;

  CashFlow get _flow => widget.flow;
  DrawerRepository get _repo => ref.read(drawerRepositoryProvider);

  /// The person who confirms: the one on shift or the one picked.
  UserAccount? get _present =>
      _onShift ?? _choices.where((u) => u.id == _chosenId).firstOrNull;

  /// Back and Esc: only before a count starts, and once it is done.
  bool get _mayLeave => switch (_step) {
    _Step.loading || _Step.refused || _Step.present || _Step.done => true,
    // The starting cash with no receptionist starts at its one count:
    // nothing can miss there (no recount), so it may still be left.
    _Step.count => _flow == CashFlow.start && _token == null,
    _ => false,
  };

  @override
  void initState() {
    super.initState();
    Future(_load);
  }

  Future<void> _load() async {
    final user = ref.read(sessionProvider);
    if (user == null) return;
    if (_flow == CashFlow.start) {
      if (await ref.read(shiftRepositoryProvider).drawerStarted()) {
        return _go(_Step.refused, error: DrawerRepository.startedTwice);
      }
      final cosigners = await _repo.startCosigners();
      if (!mounted) return;
      setState(() => _choices = cosigners);
      return _go(cosigners.isEmpty ? _Step.count : _Step.present);
    }
    final onShift = await _repo.presentForCount();
    final choices = onShift == null
        ? await _repo.peopleWhoMayBePresent(user)
        : const <UserAccount>[];
    if (!mounted) return;
    setState(() {
      _onShift = onShift;
      _choices = choices;
    });
    _go(_Step.present);
  }

  void _go(_Step step, {String? error}) {
    if (!mounted) return;
    setState(() {
      _step = step;
      _error = error;
    });
  }

  @override
  void dispose() {
    for (final c in [_password, _count, _reason, _removed]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function(UserAccount user) action) async {
    final user = ref.read(sessionProvider);
    if (user == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(user);
    } on CosignRefused catch (e) {
      if (!mounted) return;
      setState(() {
        if (_step == _Step.present) {
          _error = e.message;
        } else {
          // Any later refusal starts again from the co-sign.
          _step = _Step.present;
          _token = null;
          final first = firstNameOf(_present?.fullName ?? '');
          _error = '$first needs to confirm again.';
        }
      });
    } on DrawerCountProblem catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on DrawerRefused catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on NotPermitted {
      if (mounted) setState(() => _error = 'You can’t count the drawer.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _leave() => context.go(Routes.cash);

  // ── Who is here ─────────────────────────────────────────────────────

  Future<void> _cosign() => _run((user) async {
    final id = _present?.id;
    if (id == null) {
      setState(() => _error = 'Choose who is at the desk.');
      return;
    }
    final token = await _repo.cosign(
      user,
      presentUserId: id,
      password: _password.text,
      forStart: _flow == CashFlow.start,
    );
    _password.clear();
    // A count left after a miss resumes where it stopped (decision 6).
    final pending = _flow == CashFlow.start ? null : await _repo.pendingCount();
    if (!mounted) return;
    setState(() {
      _token = token;
      _firstCount = pending?.firstCount;
      _recount = pending?.recount;
      _step = switch (pending?.stage) {
        null => _Step.count,
        DrawerStage.recount => _Step.recount,
        DrawerStage.reason => _Step.reason,
      };
    });
  });

  // ── The count ───────────────────────────────────────────────────────

  Future<void> _submitCount() => _run((user) async {
    final amount = parseKes(_count.text);
    if (countError(amount) case final p?) {
      setState(() => _error = p);
      return;
    }
    if (_flow == CashFlow.start) {
      await _repo.startDrawer(user, counted: amount!, token: _token);
      ref.invalidate(drawerStartedProvider);
      _count.clear();
      return _go(_Step.done);
    }
    final step = await _repo.submitCount(user, _token!, amount!);
    _count.clear();
    final recounting = _step == _Step.recount;
    if (recounting) {
      _recount = amount;
    } else {
      _firstCount = amount;
    }
    switch (step) {
      case DrawerCountStep.matched:
        await _afterCount();
      case DrawerCountStep.countAgain:
        _go(_Step.recount);
      case DrawerCountStep.reasonNeeded:
        _go(_Step.reason);
    }
  });

  /// The count is settled: a check is saved now, a collection asks what is
  /// taken away first.
  Future<void> _afterCount() async {
    if (_flow == CashFlow.collect) return _go(_Step.removed);
    await _save();
  }

  Future<void> _submitReason() => _run((user) async {
    if (closeReasonError(_reason.text) case final p?) {
      setState(() => _error = p);
      return;
    }
    await _afterCount();
  });

  Future<void> _submitRemoved() => _run((user) async {
    final amount = parseKes(_removed.text);
    final counted = _recount ?? _firstCount!;
    if (removedError(amount, counted: counted) case final p?) {
      setState(() => _error = p);
      return;
    }
    await _save(removed: amount!);
  });

  Future<void> _save({int removed = 0}) async {
    final user = ref.read(sessionProvider)!;
    final row = await _repo.recordCount(
      user,
      _token!,
      kind: _flow == CashFlow.collect
          ? DrawerCountKind.collect
          : DrawerCountKind.check,
      firstCount: _firstCount!,
      recount: _recount,
      note: _reason.text.trim().isEmpty ? null : _reason.text,
      removed: removed,
    );
    if (!mounted) return;
    setState(() {
      _saved = row;
      _step = _Step.done;
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (_step) {
      _Step.loading => const SizedBox(
        height: 120,
        child: Center(child: CircularProgressIndicator()),
      ),
      _Step.refused => _refusedStep(),
      _Step.present => _presentStep(),
      _Step.count => _countStep(recount: false),
      _Step.recount => _countStep(recount: true),
      _Step.reason => _reasonStep(),
      _Step.removed => _removedStep(),
      _Step.done => _doneStep(),
    };
    return CashFlowFrame(
      key: ValueKey('drawer.step.${_step.name}'),
      title: _flow.title,
      onBack: _mayLeave ? _leave : null,
      child: body,
    );
  }

  Widget _errorLine() => _error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: Space.x12),
          child: Text(
            _error!,
            key: const ValueKey('drawer.error'),
            style: LodgingType.of(context).secondary
                .copyWith(color: LodgingColors.of(context).redText),
          ),
        );

  /// The starting cash's help, in the flow's first step.
  List<Widget> _startHelp() => [
    if (_flow == CashFlow.start) ...[
      const FlowMeta(
        'Count all the cash in the drawer on the day, before the first '
        'shift. Every float follows from it.',
        key: ValueKey('drawer.startHelp'),
      ),
      const SizedBox(height: Space.x16),
    ],
  ];

  Widget _refusedStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        _error ?? '',
        key: const ValueKey('drawer.refused'),
        style: LodgingType.of(context).body,
      ),
      const SizedBox(height: Space.x20),
      AppButton.primary(
        key: const ValueKey('drawer.back'),
        label: 'Back to Cash',
        onPressed: _leave,
      ),
    ],
  );

  Widget _presentStep() {
    final t = LodgingType.of(context);
    final present = _present;
    final first = present == null ? null : firstNameOf(present.fullName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._startHelp(),
        if (_onShift case final u?)
          Row(
            key: const ValueKey('drawer.present'),
            children: [
              Avatar(u),
              const SizedBox(width: Space.x12),
              Expanded(child: Text(u.fullName, style: t.bodyMedium)),
            ],
          )
        else
          LabeledDropdown<String>(
            label: 'Who is at the desk',
            fieldKey: const ValueKey('drawer.presentPick'),
            value: _chosenId,
            options: [
              for (final u in _choices) DropdownOption(u.id, u.fullName),
            ],
            onChanged: (id) => setState(() {
              _chosenId = id;
              _error = null;
            }),
          ),
        const SizedBox(height: Space.x16),
        LabeledField(
          label: first == null ? 'Their password' : '$first’s password',
          controller: _password,
          fieldKey: const ValueKey('drawer.password'),
          obscureText: !_showPassword,
          helperText: 'They type it themselves.',
          suffixIcon: IconButton(
            key: const ValueKey('drawer.showPassword'),
            tooltip: _showPassword ? 'Hide password' : 'Show password',
            icon: Icon(
              _showPassword ? LucideIcons.eyeOff : LucideIcons.eye,
              size: 18,
            ),
            onPressed: () => setState(() => _showPassword = !_showPassword),
          ),
          onSubmitted: (_) => _cosign(),
        ),
        _errorLine(),
        const SizedBox(height: Space.x20),
        AppButton.primary(
          key: const ValueKey('drawer.cosign'),
          label: first == null
              ? 'Confirm who is here'
              : 'Confirm $first is here',
          busy: _busy,
          onPressed: _cosign,
        ),
      ],
    );
  }

  Widget _countStep({required bool recount}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_token == null) ..._startHelp(),
      if (recount) ...[
        const FlowBanner(countAgainMessage, key: ValueKey('drawer.countAgain')),
        const SizedBox(height: Space.x16),
      ],
      MoneyInput(
        label: 'Cash counted',
        controller: _count,
        fieldKey: const ValueKey('drawer.count'),
        large: true,
        autofocus: true,
        onSubmitted: (_) => _submitCount(),
      ),
      _errorLine(),
      const SizedBox(height: Space.x20),
      AppButton.primary(
        key: const ValueKey('drawer.submit'),
        label: recount ? 'Submit the recount' : 'Submit the count',
        busy: _busy,
        onPressed: _submitCount,
      ),
    ],
  );

  Widget _reasonStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const FlowBanner(
        drawerReasonMessage,
        key: ValueKey('drawer.reasonNeeded'),
      ),
      const SizedBox(height: Space.x16),
      LabeledField(
        label: 'Reason',
        controller: _reason,
        fieldKey: const ValueKey('drawer.reason'),
        autofocus: true,
        helperText: reasonHelper,
        counterText: reasonCounter(_reason.text),
        onChanged: (_) => setState(() {}),
      ),
      _errorLine(),
      const SizedBox(height: Space.x20),
      AppButton.primary(
        key: const ValueKey('drawer.reasonSave'),
        label: 'Continue',
        busy: _busy,
        onPressed: _submitReason,
      ),
    ],
  );

  Widget _removedStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      MoneyInput(
        label: 'Cash taken away',
        controller: _removed,
        fieldKey: const ValueKey('drawer.removed'),
        large: true,
        autofocus: true,
        helperText: 'No more than you counted',
        onSubmitted: (_) => _submitRemoved(),
      ),
      _errorLine(),
      const SizedBox(height: Space.x20),
      AppButton.primary(
        key: const ValueKey('drawer.removedSave'),
        label: 'Save the collection',
        busy: _busy,
        onPressed: _submitRemoved,
      ),
    ],
  );

  Widget _doneStep() {
    final user = ref.watch(sessionProvider);
    final saved = _saved;
    return Column(
      key: const ValueKey('drawer.done'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FlowDone(_flow.doneWord),
        if (_flow == CashFlow.collect &&
            saved != null &&
            user != null &&
            can(user, Permission.viewShiftTotals)) ...[
          const SizedBox(height: Space.x16),
          if (_showWeek)
            _WeekFigures(saved)
          else
            AppButton.secondary(
              key: const ValueKey('drawer.showWeek'),
              label: 'Show the week’s figures',
              onPressed: () => setState(() => _showWeek = true),
            ),
        ],
        const SizedBox(height: Space.x20),
        AppButton.primary(
          key: const ValueKey('drawer.back'),
          label: 'Back to Cash',
          onPressed: _leave,
        ),
      ],
    );
  }
}

/// The collector's reconciliation since the last collection: this
/// collection's expected, count, gap and what was taken, then the shift
/// closes, checks, reviews and recount matches since the one before.
class _WeekFigures extends ConsumerWidget {
  const _WeekFigures(this.saved);

  final DrawerEventRow saved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final chain = ref.watch(drawerChainProvider).value ?? const [];
    final week = sinceLastCollection(chain);
    Widget row(String label, String value, {String? key}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.x4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: t.body.copyWith(color: c.inkSoft)),
          ),
          Text(
            value,
            key: key == null ? null : ValueKey(key),
            style: t.moneySmall,
          ),
        ],
      ),
    );
    final expected = saved.expected!;
    return Column(
      key: const ValueKey('drawer.week'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row('Expected', formatKes(expected)),
        row('Counted', formatKes(saved.counted)),
        row(
          'Gap',
          varianceLabel(saved.counted - expected),
          key: 'drawer.week.gap',
        ),
        row('Taken away', formatKes(saved.removed)),
        row('Left in the drawer', formatKes(saved.counted - saved.removed)),
        Divider(color: c.lineSoft),
        Text('Since the last collection', style: t.meta),
        row('Shift closes', '${week.closes}'),
        row('Drawer checks', '${week.checks}'),
        row('Needing review', '${week.reviews}', key: 'drawer.week.reviews'),
        row('Matched on recount', '${week.recountMatches}'),
      ],
    );
  }
}
