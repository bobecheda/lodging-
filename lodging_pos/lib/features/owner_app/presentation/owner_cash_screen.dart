import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../core/clock/nairobi.dart';
import '../../../core/money/kes.dart';
import '../../shifts/domain/cash_page.dart';
import '../../shifts/domain/cash_review.dart';
import '../../shifts/domain/drawer.dart';
import '../../shifts/presentation/cash_cards.dart';
import '../data/owner_cash_repository.dart';
import '../data/owner_cloud.dart';
import 'owner_more_pages.dart';
import 'owner_providers.dart';
import 'owner_states.dart';

/// More → Cash on the phone (v2 PR 9c, brief "Owner phone"): the desk's
/// Cash in one column. To review first (Approve and Reject, cloud-first;
/// offline the buttons wait with "Needs internet"), then the marine
/// "Drawer should hold" (no buttons: counting is done at the desk), On
/// shift, and History with its chips, rows that expand and "Show older".
/// [open] (`shift:<id>` or `drawer_event:<id>`, from Today) opens History
/// at that entry, expanded. Pull down to reload.
class OwnerCashScreen extends ConsumerStatefulWidget {
  const OwnerCashScreen({super.key, this.open});

  final String? open;

  @override
  ConsumerState<OwnerCashScreen> createState() => _OwnerCashScreenState();
}

class _OwnerCashScreenState extends ConsumerState<OwnerCashScreen> {
  var _filter = HistoryFilter.all;
  HistoryCursor? _until;
  String? _expanded;
  var _opened = false;
  final _expandedKey = GlobalKey();

  void _setFilter(HistoryFilter f) => setState(() {
    _filter = f;
    _until = null;
    _expanded = null;
  });

  void _toggle(String key) =>
      setState(() => _expanded = _expanded == key ? null : key);

  /// Once the page is first here: [OwnerCashScreen.open]'s entry expanded,
  /// History reaching down to it, scrolled into view.
  void _openOnce(List<ChainEntry> chain) {
    if (_opened) return;
    _opened = true;
    final key = widget.open;
    if (key == null) return;
    final entry = entryForReview(chain, key);
    if (entry == null) return;
    _expanded = entry.key;
    if (!historyView(chain).rows.contains(entry)) {
      _until = HistoryCursor.of(entry);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final at = _expandedKey.currentContext;
      if (at != null && at.mounted) {
        Scrollable.ensureVisible(at, alignment: 0.2);
      }
    });
  }

  /// The owner decides [item], cloud-first; then the page loads again. A
  /// refusal (decided at the desk first, say) stays on the card, which
  /// stays too, so the owner reads why; the next pull shows the real
  /// decision.
  Future<void> _decide(
    ReviewItem item, {
    required bool approve,
    String? reason,
  }) async {
    final signedIn = ref.read(ownerSessionProvider).value;
    if (signedIn == null) return;
    final data = ref.read(ownerCashDataProvider.notifier);
    try {
      await ref
          .read(ownerCashRepositoryProvider)
          .decide(
            ownerAccount(signedIn),
            item,
            approve: approve,
            reason: reason,
          );
    } on OwnerCloudOffline {
      data.markOffline();
      throw const CashReviewProblem('Deciding needs an internet connection.');
    } on OwnerSignInRefused {
      ref.read(ownerSessionProvider.notifier).ended();
      throw const CashReviewProblem('Your sign-in ended. Sign in again.');
    }
    await data.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(ownerClockProvider).now();
    return ownerMorePageOf(
      ref.watch(ownerCashDataProvider),
      what: 'Cash',
      keyPrefix: 'owner.cash',
      onRetry: () => ref.invalidate(ownerCashDataProvider),
      data: (snapshot) {
        if (snapshot == null) return const SizedBox.shrink();
        final cash = snapshot.cash;
        final page = cash.page;
        _openOnce(page.chain);
        const gap = SizedBox(height: Space.x24);
        return OwnerMorePage(
          title: 'Cash',
          listKey: 'owner.cash',
          onRefresh: () => ref.read(ownerCashDataProvider.notifier).refresh(),
          children: [
            if (snapshot.offline) ...[
              OwnerOfflineNote(
                loadedAt: snapshot.loadedAt,
                now: now,
                textKey: 'owner.cash.offline',
              ),
              const SizedBox(height: Space.x16),
            ],
            if (page.reviews.isNotEmpty) ...[
              // Keyed: the offline note arriving above keeps the cards
              // (and a card's error).
              ToReviewSection(
                key: const ValueKey('owner.cash.toReview'),
                reviews: page.reviews,
                offline: snapshot.offline,
                onDecide: _decide,
              ),
              gap,
            ],
            _HoldCard(hold: cash.hold, chain: page.chain),
            const SizedBox(height: Space.x16),
            _OnShiftCard(cash.onShift),
            gap,
            HistorySection(
              page: AsyncData(page),
              filter: _filter,
              until: _until,
              expanded: _expanded,
              onFilter: _setFilter,
              onOlder: (c) => setState(() => _until = c),
              onToggle: _toggle,
              onRetry: () => ref.invalidate(ownerCashDataProvider),
              expandedKey: _expandedKey,
            ),
          ],
        );
      },
    );
  }
}

/// Marine, the screen's one hero: what the drawer should hold, the last
/// check and collection. No buttons: counting is done at the desk.
class _HoldCard extends StatelessWidget {
  const _HoldCard({required this.hold, required this.chain});

  final DrawerHold? hold;
  final List<ChainEntry> chain;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final light = t.secondary.copyWith(color: c.marineTint);
    final amount = hold?.amount;
    return Container(
      key: const ValueKey('cash.hero'),
      padding: const EdgeInsets.all(Space.x20),
      decoration: BoxDecoration(
        color: c.marine,
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Drawer should hold',
            style: t.meta.copyWith(color: c.marineTint),
          ),
          const SizedBox(height: Space.x4),
          Text(
            amount == null ? 'Not counted yet' : formatKes(amount),
            key: const ValueKey('cash.now'),
            style: amount == null
                ? t.sectionTitle.copyWith(color: c.white)
                : t.moneyHero.copyWith(color: c.white),
          ),
          if (lastCheckLine(chain) case final line?) ...[
            const SizedBox(height: Space.x8),
            Text(line, key: const ValueKey('cash.lastCheck'), style: light),
          ],
          if (lastCollectionLine(chain) case final line?) ...[
            const SizedBox(height: Space.x4),
            Text(
              line,
              key: const ValueKey('cash.lastCollection'),
              style: light,
            ),
          ],
        ],
      ),
    );
  }
}

/// The shift open at the desk: who, since when, its float and takings.
class _OnShiftCard extends StatelessWidget {
  const _OnShiftCard(this.onShift);

  final OwnerOnShift? onShift;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final o = onShift;
    if (o == null) {
      return OwnerCardFrame(
        key: const ValueKey('cash.noShift'),
        padding: const EdgeInsets.all(Space.x16),
        child: Text(
          'No shift open',
          style: t.secondary.copyWith(color: c.muted),
        ),
      );
    }
    Widget figure(String label, int amount, String key) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.meta.copyWith(color: c.muted)),
        Text(formatKes(amount), key: ValueKey(key), style: t.moneySmall),
      ],
    );
    return OwnerCardFrame(
      key: const ValueKey('cash.onShift'),
      padding: const EdgeInsets.all(Space.x16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('On shift', style: t.meta.copyWith(color: c.muted)),
          const SizedBox(height: Space.x4),
          Text(o.userName, style: t.bodyMedium),
          Text(
            'since ${formatDayDate(o.openedAt)} ${formatTime(o.openedAt)}',
            style: t.meta.copyWith(color: c.muted),
          ),
          const SizedBox(height: Space.x12),
          Wrap(
            spacing: Space.x24,
            runSpacing: Space.x12,
            children: [
              figure('Float', o.float, 'cash.onShift.float'),
              figure('Cash taken', o.cashTaken, 'cash.onShift.cash'),
              figure('M-Pesa', o.mpesa, 'cash.onShift.mpesa'),
            ],
          ),
        ],
      ),
    );
  }
}
