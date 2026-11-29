import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/gate.dart';
import '../../../app/shell/shell_layout.dart';
import '../../../app/shell/desk_shell.dart' show Avatar;
import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../../app/widgets/filter_pill.dart';
import '../../../app/widgets/labeled_field.dart';
import '../../../app/widgets/money_input.dart';
import '../../../app/widgets/notes.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/auth/session.dart';
import '../../../core/clock/nairobi.dart';
import '../../../core/money/kes.dart';
import '../../../core/sync/sync_engine.dart' show SyncPhase;
import '../../../core/sync/sync_providers.dart';
import '../../sync/presentation/owner_cloud_prompt.dart';
import '../data/shift_repository.dart';
import '../domain/cash_page.dart';
import '../domain/cash_review.dart';
import '../domain/drawer.dart';
import '../domain/shift_close.dart';
import 'shift_providers.dart';

/// Cash (v2 PR 7a, brief "Cash (PR 7)"; supervisor and owner,
/// `viewShiftTotals`): an inbox with one hero. The hero says what the drawer
/// should hold, with Count drawer and Collect cash; On shift is the shift
/// open on this desk; To review holds the closes and counts that need a
/// decision; History is the drawer's chain, newest first, with filter chips,
/// rows that expand inline and "Show older". Cash took over the Shifts page.
class CashScreen extends ConsumerStatefulWidget {
  const CashScreen({super.key});

  @override
  ConsumerState<CashScreen> createState() => _CashScreenState();
}

class _CashScreenState extends ConsumerState<CashScreen> {
  var _filter = HistoryFilter.all;
  HistoryCursor? _until;
  String? _expanded;
  var _startOpen = false;
  final _pageFocus = FocusNode(debugLabel: 'cash.page');

  @override
  void dispose() {
    _pageFocus.dispose();
    super.dispose();
  }

  void _setFilter(HistoryFilter f) => setState(() {
    _filter = f;
    _until = null;
    _expanded = null;
  });

  /// Expands [key]'s row, or collapses it; Esc collapses too.
  void _toggle(String key) {
    _pageFocus.requestFocus();
    setState(() => _expanded = _expanded == key ? null : key);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider);
    if (user == null) return const SizedBox.shrink();
    final page = ref.watch(cashPageProvider);
    final data = page.value ?? CashPageData.empty;
    final wide =
        deskWidthOf(MediaQuery.sizeOf(context).width) == DeskWidth.wide;

    final hero = _Hero(
      onCountStart: () => setState(() => _startOpen = true),
      chain: data.chain,
    );
    final start =
        ref.watch(drawerStartedProvider).value == false &&
            _startOpen &&
            can(user, Permission.checkDrawer)
        ? const _StartCard()
        : null;
    const onShift = _OnShiftCard();
    final toReview = data.reviews.isEmpty ? null : _ToReview(data.reviews);
    final history = _History(
      page: page,
      filter: _filter,
      until: _until,
      expanded: _expanded,
      onFilter: _setFilter,
      onOlder: (c) => setState(() => _until = c),
      onToggle: _toggle,
    );

    const gap = SizedBox(height: Space.x24);
    final Widget body = wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 400,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    hero,
                    if (start != null) ...[
                      const SizedBox(height: Space.x16),
                      start,
                    ],
                    const SizedBox(height: Space.x16),
                    onShift,
                  ],
                ),
              ),
              const SizedBox(width: Space.x24),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (toReview != null) ...[toReview, gap],
                    history,
                  ],
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (toReview != null) ...[toReview, gap],
              hero,
              if (start != null) ...[const SizedBox(height: Space.x16), start],
              const SizedBox(height: Space.x16),
              onShift,
              gap,
              history,
            ],
          );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_expanded != null) setState(() => _expanded = null);
        },
      },
      child: Focus(
        focusNode: _pageFocus,
        child: SingleChildScrollView(
          key: const ValueKey('cash.page'),
          child: body,
        ),
      ),
    );
  }
}

// ── The hero ────────────────────────────────────────────────────────────

/// Marine, one per screen: what the drawer should hold, the last check and
/// collection, Count drawer and Collect cash. Before the first count: "Not
/// counted yet" and only "Count the starting cash".
class _Hero extends ConsumerWidget {
  const _Hero({required this.onCountStart, required this.chain});

  final VoidCallback onCountStart;
  final List<ChainEntry> chain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final user = ref.watch(sessionProvider)!;
    final now = ref.watch(drawerNowProvider).value;
    final started = ref.watch(drawerStartedProvider).value;
    final light = t.secondary.copyWith(color: c.marineTint);

    final money = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Drawer should hold', style: t.meta.copyWith(color: c.marineTint)),
        const SizedBox(height: Space.x4),
        Text(
          now == null ? 'Not counted yet' : formatKes(now),
          key: const ValueKey('cash.now'),
          style: now == null
              ? t.sectionTitle.copyWith(color: c.white)
              : t.moneyHero.copyWith(color: c.white),
        ),
        if (lastCheckLine(chain) case final line?) ...[
          const SizedBox(height: Space.x8),
          Text(line, key: const ValueKey('cash.lastCheck'), style: light),
        ],
        if (lastCollectionLine(chain) case final line?) ...[
          const SizedBox(height: Space.x4),
          Text(line, key: const ValueKey('cash.lastCollection'), style: light),
        ],
      ],
    );

    final buttons = <Widget>[
      if (started == false && can(user, Permission.checkDrawer))
        AppButton.inverse(
          key: const ValueKey('cash.countStart'),
          label: 'Count the starting cash',
          onPressed: onCountStart,
        ),
      if (started == true && can(user, Permission.checkDrawer))
        AppButton.inverse(
          key: const ValueKey('cash.check'),
          label: 'Count drawer',
          onPressed: () =>
              context.go(Routes.drawerCountFor(DrawerCountKind.check.code)),
        ),
      if (started == true && can(user, Permission.collectCash))
        AppButton.inverseOutline(
          key: const ValueKey('cash.collect'),
          label: 'Collect cash',
          onPressed: () =>
              context.go(Routes.drawerCountFor(DrawerCountKind.collect.code)),
        ),
    ];
    final buttonRow = Wrap(
      spacing: Space.x12,
      runSpacing: Space.x12,
      children: buttons,
    );

    return Container(
      key: const ValueKey('cash.hero'),
      padding: const EdgeInsets.all(Space.x24),
      decoration: BoxDecoration(
        color: c.marine,
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth >= 900
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: money),
                  if (buttons.isNotEmpty) buttonRow,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  money,
                  if (buttons.isNotEmpty) ...[
                    const SizedBox(height: Space.x20),
                    buttonRow,
                  ],
                ],
              ),
      ),
    );
  }
}

/// Counting the starting cash, once, before the first shift
/// (`drawer.start`); opened from the hero. PR 7b makes it a focused flow
/// with the receptionist's co-sign.
class _StartCard extends ConsumerStatefulWidget {
  const _StartCard();

  @override
  ConsumerState<_StartCard> createState() => _StartCardState();
}

class _StartCardState extends ConsumerState<_StartCard> {
  final _count = TextEditingController();
  String? _error;
  var _busy = false;

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final user = ref.read(sessionProvider);
    final amount = parseKes(_count.text);
    final problem = countError(amount);
    setState(() => _error = problem);
    if (user == null || problem != null) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(shiftRepositoryProvider)
          .startDrawer(user, counted: amount!);
      ref.invalidate(drawerStartedProvider);
    } on DrawerRefused catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on NotPermitted {
      if (mounted) setState(() => _error = 'You can’t count the drawer.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return _CardFrame(
      key: const ValueKey('cash.startCard'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Starting cash', style: t.sectionTitle),
          const SizedBox(height: Space.x4),
          Text(
            'Count all the cash in the drawer on the day, before the first '
            'shift. Every float follows from it.',
            style: t.meta.copyWith(color: c.muted),
          ),
          const SizedBox(height: Space.x12),
          MoneyInput(
            label: 'Cash counted',
            controller: _count,
            fieldKey: const ValueKey('cash.startCount'),
            errorText: _error,
            autofocus: true,
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: Space.x12),
          AppButton.primary(
            key: const ValueKey('cash.startSave'),
            label: 'Save the starting cash',
            busy: _busy,
            onPressed: _save,
          ),
        ],
      ),
    );
  }
}

/// A white L1 card.
class _CardFrame extends StatelessWidget {
  const _CardFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    return Container(
      padding: const EdgeInsets.all(Space.x20),
      decoration: BoxDecoration(
        color: c.white,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: c.line),
      ),
      child: child,
    );
  }
}

// ── On shift ────────────────────────────────────────────────────────────

/// The shift open on this desk: who, since when, its float and takings,
/// and "Close this shift" for someone who may close another's (never on
/// your own; the owner never has it).
class _OnShiftCard extends ConsumerWidget {
  const _OnShiftCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final user = ref.watch(sessionProvider)!;
    final on = ref.watch(onShiftProvider);
    if (on case AsyncData(value: null)) {
      return _CardFrame(
        key: const ValueKey('cash.noShift'),
        child: Text(
          'No shift open',
          style: t.secondary.copyWith(color: c.muted),
        ),
      );
    }
    final o = on.value;
    if (o == null) return const SizedBox.shrink();
    final s = o.shift;
    Widget figure(String label, int amount, String key) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.meta.copyWith(color: c.muted)),
        Text(formatKes(amount), key: ValueKey(key), style: t.moneySmall),
      ],
    );
    return _CardFrame(
      key: const ValueKey('cash.onShift'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Avatar(o.user),
              const SizedBox(width: Space.x12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.userName, style: t.bodyMedium),
                    Text(
                      'since ${formatDayDate(s.openedAt)} '
                      '${formatTime(s.openedAt)}',
                      style: t.meta.copyWith(color: c.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.x16),
          Wrap(
            spacing: Space.x24,
            runSpacing: Space.x12,
            children: [
              figure('Float', s.openingFloat, 'cash.onShift.float'),
              figure('Cash taken', o.cashTaken, 'cash.onShift.cash'),
              figure('M-Pesa', o.mpesa, 'cash.onShift.mpesa'),
            ],
          ),
          if (s.userId != user.id &&
              can(user, Permission.closeOtherShifts)) ...[
            const SizedBox(height: Space.x16),
            Align(
              alignment: Alignment.centerLeft,
              child: AppButton.secondary(
                key: const ValueKey('cash.onShift.close'),
                label: 'Close this shift',
                onPressed: () => context.go(Routes.closeShiftFor(s.id)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── To review ───────────────────────────────────────────────────────────

class _ToReview extends StatelessWidget {
  const _ToReview(this.reviews);

  final List<ReviewCardData> reviews;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Column(
      key: const ValueKey('cash.toReview'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Semantics(
              header: true,
              child: Text('To review', style: t.sectionTitle),
            ),
            const SizedBox(width: Space.x8),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.x8,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: c.butter,
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
              child: Text(
                '${reviews.length}',
                key: const ValueKey('cash.toReview.count'),
                style: t.meta.copyWith(color: c.butterText),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.x12),
        for (final (i, r) in reviews.indexed) ...[
          if (i > 0) const SizedBox(height: Space.x12),
          _ReviewCard(key: ValueKey('review.card.${r.item.key}'), data: r),
        ],
      ],
    );
  }
}

/// One close or count to review: who and when, the figures and the gap,
/// voids after the close, the reason, and Approve / Reject, or why this
/// user can't decide it. Offline on a connected desk: "Needs internet".
class _ReviewCard extends ConsumerStatefulWidget {
  const _ReviewCard({super.key, required this.data});

  final ReviewCardData data;

  @override
  ConsumerState<_ReviewCard> createState() => _ReviewCardState();
}

class _ReviewCardState extends ConsumerState<_ReviewCard> {
  String? _error;
  var _busy = false;
  var _leaving = false;

  ReviewItem get _item => widget.data.item;

  Future<void> _decide({required bool approve}) async {
    final user = ref.read(sessionProvider);
    if (user == null) return;
    String? reason;
    if (!approve) {
      reason = await showDialog<String>(
        context: context,
        builder: (_) => const _RejectReviewDialog(),
      );
      if (reason == null || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await withOwnerCloud(
        context,
        ref,
        () => ref
            .read(cashReviewsRepositoryProvider)
            .decide(
              user,
              _item.kind,
              _item.id,
              approve: approve,
              reason: reason,
            ),
      );
      if (mounted) setState(() => _leaving = true);
    } on CashReviewProblem catch (e) {
      // Refused (decided on the phone first, say): say why, and read the
      // card again so it shows the real decision once it is here.
      if (mounted) setState(() => _error = e.message);
      ref.invalidate(cashPageProvider);
    } on NotPermitted {
      if (mounted) setState(() => _error = 'You can’t review cash.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final m = LodgingMotion.of(context);
    final i = _item;
    final key = '${i.kind.code}.${i.id}';
    final blocker = widget.data.blocker;
    final offline =
        ref.watch(syncStatusProvider).value?.phase == SyncPhase.offline;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(i.head, style: t.bodyMedium)),
            const SizedBox(width: Space.x12),
            Text(i.when, style: t.meta.copyWith(color: c.muted)),
          ],
        ),
        const SizedBox(height: Space.x8),
        Wrap(
          spacing: Space.x16,
          runSpacing: Space.x4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (label, value) in i.figures)
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$label ',
                      style: t.secondary.copyWith(color: c.muted),
                    ),
                    TextSpan(text: value, style: t.moneySmall),
                  ],
                ),
              ),
            Text(
              i.gapLine,
              key: ValueKey('review.gap.$key'),
              style: t.moneySmall.copyWith(color: c.redText),
            ),
          ],
        ),
        if (i.voidedLine case final v?) ...[
          const SizedBox(height: Space.x4),
          Text(
            v,
            key: ValueKey('review.voided.$key'),
            style: t.secondary.copyWith(color: c.redText),
          ),
        ],
        if (i.note case final n?) ...[
          const SizedBox(height: Space.x8),
          Text('“$n”', style: t.body),
        ],
        if (i.closedBy case final by?) ...[
          const SizedBox(height: Space.x4),
          Text(by, style: t.secondary.copyWith(color: c.muted)),
        ],
        const SizedBox(height: Space.x12),
        if (blocker != null)
          Text(
            blocker,
            key: ValueKey('review.blocked.$key'),
            style: t.meta.copyWith(color: c.inkSoft),
          )
        else ...[
          Wrap(
            spacing: Space.x8,
            runSpacing: Space.x8,
            children: [
              AppButton.primary(
                key: ValueKey('review.approve.$key'),
                label: 'Approve',
                busy: _busy,
                onPressed: _busy || offline
                    ? null
                    : () => _decide(approve: true),
              ),
              AppButton.secondary(
                key: ValueKey('review.reject.$key'),
                label: 'Reject',
                onPressed: _busy || offline
                    ? null
                    : () => _decide(approve: false),
              ),
            ],
          ),
          if (offline) ...[
            const SizedBox(height: Space.x4),
            Text(
              'Needs internet',
              key: ValueKey('review.offline.$key'),
              style: t.meta.copyWith(color: c.muted),
            ),
          ],
        ],
        if (_error case final e?) ...[
          const SizedBox(height: Space.x8),
          Text(
            e,
            key: ValueKey('review.error.$key'),
            style: t.meta.copyWith(color: c.redText),
          ),
        ],
      ],
    );

    return AnimatedOpacity(
      opacity: _leaving ? 0 : 1,
      duration: m.fade.duration,
      curve: m.fade.curve,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.card),
        child: Container(
          decoration: BoxDecoration(
            color: c.white,
            border: Border(
              left: BorderSide(color: c.butter, width: 4),
              top: BorderSide(color: c.line),
              right: BorderSide(color: c.line),
              bottom: BorderSide(color: c.line),
            ),
          ),
          padding: const EdgeInsets.all(Space.x16),
          child: content,
        ),
      ),
    );
  }
}

class _RejectReviewDialog extends StatefulWidget {
  const _RejectReviewDialog();

  @override
  State<_RejectReviewDialog> createState() => _RejectReviewDialogState();
}

class _RejectReviewDialogState extends State<_RejectReviewDialog> {
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final r = _reason.text.trim();
    final problem = r.isEmpty
        ? 'Say why you reject it.'
        : r.length > closeNoteMax
        ? 'Use at most $closeNoteMax characters.'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.of(context).pop(r);
  }

  @override
  Widget build(BuildContext context) {
    final t = LodgingType.of(context);
    return AlertDialog(
      key: const ValueKey('review.rejectDialog'),
      title: Text('Reject this?', style: t.sectionTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: LabeledField(
          label: 'Reason',
          controller: _reason,
          fieldKey: const ValueKey('review.reason'),
          errorText: _error,
          autofocus: true,
          helperText: 'The owner sees it.',
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        AppButton.secondary(
          key: const ValueKey('review.reason.cancel'),
          label: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppButton.destructive(
          key: const ValueKey('review.reason.reject'),
          label: 'Reject',
          onPressed: _submit,
        ),
      ],
    );
  }
}

// ── History ─────────────────────────────────────────────────────────────

class _History extends ConsumerWidget {
  const _History({
    required this.page,
    required this.filter,
    required this.until,
    required this.expanded,
    required this.onFilter,
    required this.onOlder,
    required this.onToggle,
  });

  final AsyncValue<CashPageData> page;
  final HistoryFilter filter;
  final HistoryCursor? until;
  final String? expanded;
  final ValueChanged<HistoryFilter> onFilter;
  final ValueChanged<HistoryCursor> onOlder;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);

    Widget frame(Widget child) => Container(
      key: const ValueKey('cash.history.frame'),
      decoration: BoxDecoration(
        color: c.white,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
    Widget message(String text, {String key = 'cash.history.empty'}) => frame(
      Padding(
        padding: const EdgeInsets.all(Space.x20),
        child: Text(
          text,
          key: ValueKey(key),
          style: t.secondary.copyWith(color: c.muted),
        ),
      ),
    );

    final Widget list = switch (page) {
      AsyncError() => frame(
        Padding(
          padding: const EdgeInsets.all(Space.x20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The drawer couldn’t be loaded.',
                key: const ValueKey('cash.history.error'),
                style: t.secondary.copyWith(color: c.redText),
              ),
              const SizedBox(height: Space.x12),
              AppButton.secondary(
                key: const ValueKey('cash.history.retry'),
                label: 'Try again',
                onPressed: () => ref.invalidate(drawerChainProvider),
              ),
            ],
          ),
        ),
      ),
      AsyncData(:final value) when value.chain.isEmpty => message(
        'Nothing yet. The chain starts with the starting cash.',
      ),
      AsyncData(:final value) => _rows(context, value),
      _ => const SizedBox(height: Space.x32),
    };

    return Column(
      key: const ValueKey('cash.history'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text('History', style: t.sectionTitle)),
        const SizedBox(height: Space.x12),
        Wrap(
          spacing: Space.x8,
          runSpacing: Space.x8,
          children: [
            for (final f in HistoryFilter.values)
              FilterPill(
                key: ValueKey('cash.chip.${f.name}'),
                label: f.label,
                selected: f == filter,
                onTap: () => onFilter(f),
              ),
          ],
        ),
        const SizedBox(height: Space.x12),
        list,
      ],
    );
  }

  Widget _rows(BuildContext context, CashPageData data) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final view = historyView(data.chain, filter: filter, until: until);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('cash.history.frame'),
          decoration: BoxDecoration(
            color: c.white,
            borderRadius: BorderRadius.circular(Radii.card),
            border: Border.all(color: c.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: view.rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Space.x20),
                  child: Text(
                    'Nothing yet.',
                    key: const ValueKey('cash.history.empty'),
                    style: t.secondary.copyWith(color: c.muted),
                  ),
                )
              : Column(
                  children: [
                    for (final (i, e) in view.rows.indexed) ...[
                      if (i > 0) Divider(height: 1, color: c.lineSoft),
                      _HistoryTile(
                        row: historyRowOf(e, decision: data.decisionOf(e)),
                        expanded: expanded == e.key,
                        onTap: () => onToggle(e.key),
                      ),
                    ],
                  ],
                ),
        ),
        if (view.older case final older?) ...[
          const SizedBox(height: Space.x12),
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton.secondary(
              key: const ValueKey('cash.showOlder'),
              label: 'Show older',
              onPressed: () => onOlder(older),
            ),
          ),
        ],
      ],
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.row,
    required this.expanded,
    required this.onTap,
  });

  final HistoryRow row;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final m = LodgingMotion.of(context);
    final r = row;
    final alarm =
        r.kind == HistoryRowKind.openedBreak ||
        r.kind == HistoryRowKind.closedMissed;
    final icon = switch (r.kind) {
      HistoryRowKind.start => LucideIcons.banknote,
      HistoryRowKind.opened => LucideIcons.clock,
      HistoryRowKind.openedBreak => LucideIcons.triangleAlert,
      HistoryRowKind.closed || HistoryRowKind.closedMissed => LucideIcons.lock,
      HistoryRowKind.check => LucideIcons.check,
      HistoryRowKind.collect => LucideIcons.wallet,
    };
    final resultColour = switch (r.tone) {
      ResultTone.good => c.green,
      ResultTone.bad => c.redText,
      ResultTone.neutral => c.ink,
    };

    final head = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.x16,
          vertical: Space.x8,
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: alarm ? c.redTint : c.marineTint,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 16, color: alarm ? c.redText : c.marine),
            ),
            const SizedBox(width: Space.x12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(r.title, style: t.bodyMedium),
                  Wrap(
                    spacing: Space.x8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(r.meta, style: t.meta.copyWith(color: c.muted)),
                      if (r.needsReview && r.decision == null)
                        StatusBadge(
                          'Needs review',
                          key: ValueKey('cash.row.${r.key}.needsReview'),
                          tone: BadgeTone.warning,
                        ),
                      if (r.matchedOnRecount)
                        Text(
                          'Matched on recount',
                          key: ValueKey('cash.row.${r.key}.onRecount'),
                          style: t.meta.copyWith(color: c.inkSoft),
                        ),
                      if (r.decision case final d?)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!r.decisionRejected) ...[
                              Icon(LucideIcons.check, size: 14, color: c.green),
                              const SizedBox(width: Space.x4),
                            ],
                            Flexible(
                              child: Text(
                                d,
                                key: ValueKey('cash.row.${r.key}.decision'),
                                style: t.meta.copyWith(
                                  color: r.decisionRejected
                                      ? c.redText
                                      : c.green,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.x12),
            if (r.isBreak)
              StatusBadge(
                'Break',
                key: ValueKey('cash.row.${r.key}.break'),
                tone: BadgeTone.danger,
              )
            else if (r.result case final res?)
              Text(
                res,
                key: ValueKey('cash.row.${r.key}.result'),
                style: t.moneySmall.copyWith(color: resultColour),
              ),
          ],
        ),
      ),
    );

    final detail = r.detail.isEmpty
        ? const SizedBox(width: double.infinity)
        : Padding(
            key: ValueKey('cash.row.${r.key}.detail'),
            padding: const EdgeInsets.fromLTRB(
              Space.x16 + 32 + Space.x12,
              0,
              Space.x16,
              Space.x16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (label, value) in r.detail)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.x4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 148,
                          child: Text(
                            label,
                            style: t.secondary.copyWith(color: c.muted),
                          ),
                        ),
                        Expanded(child: Text(value, style: t.secondary)),
                      ],
                    ),
                  ),
              ],
            ),
          );

    return Semantics(
      button: true,
      expanded: r.detail.isEmpty ? null : expanded,
      child: InkWell(
        key: ValueKey('cash.row.${r.key}'),
        onTap: r.detail.isEmpty ? null : onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            head,
            AnimatedSize(
              duration: m.expand.duration,
              curve: m.expand.curve,
              alignment: Alignment.topCenter,
              child: expanded ? detail : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}
