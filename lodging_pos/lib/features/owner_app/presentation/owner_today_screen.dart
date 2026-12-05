import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/theme.dart';
import '../../bed_board/domain/bed_board.dart';
import '../../dashboard/domain/dashboard.dart';
import '../../dashboard/presentation/today_cards.dart';
import '../data/owner_cloud.dart';
import 'owner_app.dart';
import 'owner_providers.dart';
import 'owner_states.dart';

/// The owner's Today on the phone (v2 PR 9a, Figma "Phone · Owner
/// Today"): Needs you, Collected today (the hero), Beds now, Drawer should
/// hold and This month, the desk owner's cards stacked. Rows open
/// something only where the phone can: a refund its request, a price
/// Prices, a shift short and a rejected review More → Cash at that entry
/// (9c). Pull down to reload.
class OwnerTodayScreen extends ConsumerWidget {
  const OwnerTodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(ownerTodayDataProvider);
    final now = ref.watch(ownerClockProvider).now();
    Future<void> reload() =>
        ref.read(ownerTodayDataProvider.notifier).refresh();

    final snapshot = data.value;
    if (snapshot == null) {
      if (data.hasError) {
        return OwnerProblem(
          screen: 'Today',
          keyPrefix: 'owner.today',
          offline: data.error is OwnerCloudOffline,
          onRetry: reload,
        );
      }
      return const OwnerLoading();
    }

    final d = snapshot.today;
    final beds = BedsNow.fromCounts(
      boardView(
        d.rooms,
        const BoardFilter(),
        now: now,
        graceMinutes: d.graceMinutes,
      ).counts,
    );
    final money = todaysMoney(d.moves, now);
    final month = thisMonth(
      moves: d.moves,
      stays: d.stays,
      activeBeds: beds.total,
      now: now,
    );
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        key: const ValueKey('owner.today'),
        padding: const EdgeInsets.all(Space.x16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (snapshot.offline) ...[
            OwnerOfflineNote(loadedAt: snapshot.loadedAt, now: now),
            const SizedBox(height: Space.x16),
          ],
          AttentionCard(
            rows: [
              for (final r in d.refunds)
                AttentionRow.refund(
                  r,
                  onTap: () => context.go(OwnerRoutes.refundFor(r.refundId)),
                ),
              // A cash review rejected (Story B3): opens Cash at it (9c).
              for (final r in d.rejectedReviews)
                AttentionRow.rejectedReview(
                  r,
                  onTap: () => context.go(
                    OwnerRoutes.cashFor('${r.kind.code}:${r.targetId}'),
                  ),
                ),
              // A guest in a bed with no money behind the nights (AD-7).
              for (final u in d.unpaid) AttentionRow.unpaid(u),
              // Decided on Prices.
              for (final p in d.prices)
                AttentionRow.price(
                  p,
                  now: now,
                  onTap: () => context.go(OwnerRoutes.prices),
                ),
              ?AttentionRow.heldVoids(d.voidsHeld),
              // A shift short: opens Cash at its close (9c).
              for (final s in d.shortages)
                AttentionRow(
                  key: ValueKey('today.attention.short.${s.shiftId}'),
                  kind: AttentionKind.shortage,
                  title: s.title,
                  subtitle: s.subtitle(now),
                  figure: s.figure,
                  onTap: () =>
                      context.go(OwnerRoutes.cashFor('shift:${s.shiftId}')),
                ),
              for (final v in d.voids)
                AttentionRow(
                  key: ValueKey('today.attention.void.${v.voidId}'),
                  kind: AttentionKind.voided,
                  title: v.title,
                  subtitle: v.subtitle(now),
                  figure: v.figure,
                ),
            ],
          ),
          const SizedBox(height: Space.x16),
          MoneyCard(money, vsLine: vsLastWeekLine(money, now)),
          const SizedBox(height: Space.x16),
          BedsCard(beds),
          const SizedBox(height: Space.x16),
          DrawerCard(d.drawer, now: now),
          const SizedBox(height: Space.x16),
          MonthCard(month, now: now),
        ],
      ),
    );
  }
}
