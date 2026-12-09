import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/gate.dart';
import '../../../app/shell/shell_layout.dart';
import '../../../app/shell/desk_shell.dart' show Avatar;
import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/auth/session.dart';
import '../../../core/auth/user_account.dart';
import '../../../core/clock/nairobi.dart';
import '../../../core/money/kes.dart';
import '../../../core/sync/sync_engine.dart' show SyncPhase;
import '../../../core/sync/sync_providers.dart';
import '../../sync/presentation/owner_cloud_prompt.dart';
import '../domain/cash_page.dart';
import '../domain/cash_review.dart';
import '../domain/drawer.dart';
import 'cash_cards.dart';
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

  /// [user] decides [item] on this desk: cloud-first once connected (the
  /// owner's sign-in asked for if it lapsed). A refusal (decided on the
  /// phone first, say) reads the page again, so it shows the real decision
  /// once it is here.
  Future<void> _decide(
    UserAccount user,
    ReviewItem item, {
    required bool approve,
    String? reason,
  }) async {
    try {
      await withOwnerCloud(
        context,
        ref,
        () => ref
            .read(cashReviewsRepositoryProvider)
            .decide(user, item.kind, item.id, approve: approve, reason: reason),
      );
    } on CashReviewProblem {
      ref.invalidate(cashPageProvider);
      rethrow;
    } on NotPermitted {
      throw const CashReviewProblem('You can’t review cash.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider);
    if (user == null) return const SizedBox.shrink();
    final page = ref.watch(cashPageProvider);
    final data = page.value ?? CashPageData.empty;
    final wide =
        deskWidthOf(MediaQuery.sizeOf(context).width) == DeskWidth.wide;

    final hero = _Hero(chain: data.chain);
    const onShift = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_AfterRestoreCards(), _OnShiftCard()],
    );
    final offline =
        ref.watch(syncStatusProvider).value?.phase == SyncPhase.offline;
    final toReview = data.reviews.isEmpty
        ? null
        : ToReviewSection(
            reviews: data.reviews,
            offline: offline,
            onDecide: (item, {required approve, reason}) =>
                _decide(user, item, approve: approve, reason: reason),
          );
    final history = HistorySection(
      page: page,
      filter: _filter,
      until: _until,
      expanded: _expanded,
      onFilter: _setFilter,
      onOlder: (c) => setState(() => _until = c),
      onToggle: _toggle,
      onRetry: () => ref.invalidate(drawerChainProvider),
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
  const _Hero({required this.chain});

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
          onPressed: () => context.go(Routes.drawerCountFor('start')),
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

// ── Open after a restore ────────────────────────────────────────────────

/// Shifts left open when a restore was caught up (story/desk-db-guards-4):
/// they take no money, and a supervisor closes each with the usual blind
/// count, which always goes to review and never moves the drawer's float.
class _AfterRestoreCards extends ConsumerWidget {
  const _AfterRestoreCards();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final user = ref.watch(sessionProvider)!;
    final shifts = ref.watch(afterRestoreShiftsProvider).value ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in shifts) ...[
          Container(
            key: ValueKey('cash.afterRestore.${s.id}'),
            padding: const EdgeInsets.all(Space.x20),
            decoration: BoxDecoration(
              color: c.butter,
              borderRadius: BorderRadius.circular(Radii.card),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 20,
                      color: c.butterText,
                    ),
                    const SizedBox(width: Space.x10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Open after the restore',
                            style: t.bodyMedium.copyWith(color: c.butterText),
                          ),
                          Text(
                            '${s.userName}, since '
                            '${formatDayDate(s.openedAt)} '
                            '${formatTime(s.openedAt)}. It takes no money. '
                            'Count its cash and close it; the close goes to '
                            'review.',
                            style: t.body.copyWith(color: c.butterText),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (can(user, Permission.closeOtherShifts)) ...[
                  const SizedBox(height: Space.x16),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AppButton.secondary(
                      key: ValueKey('cash.afterRestore.close.${s.id}'),
                      label: 'Close this shift',
                      onPressed: () => context.go(Routes.closeShiftFor(s.id)),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: Space.x16),
        ],
      ],
    );
  }
}
