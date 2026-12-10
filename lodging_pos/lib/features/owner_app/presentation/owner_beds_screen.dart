import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/theme.dart';
import '../../../app/widgets/bed_status_tile.dart';
import '../../../app/widgets/dashed_border.dart';
import '../../bed_board/domain/bed_board.dart';
import '../data/owner_cloud.dart';
import 'owner_providers.dart';
import 'owner_states.dart';

/// The owner's Beds (v2, 9b), read-only: each bed's status worked out like
/// the desk's board (`statusOf`: active stays, the grace setting and the
/// server's time; never stored), on the desk's v2 tiles and room cards with
/// their category stripe. Status only: no guest is named anywhere, not even
/// in the overstay alert.
class OwnerBedsScreen extends ConsumerStatefulWidget {
  const OwnerBedsScreen({super.key});

  @override
  ConsumerState<OwnerBedsScreen> createState() => _OwnerBedsState();
}

class _OwnerBedsState extends ConsumerState<OwnerBedsScreen> {
  BoardStatus? _only;

  static const _order = [
    BoardStatus.occupied,
    BoardStatus.overstay,
    BoardStatus.toClean,
    BoardStatus.ready,
  ];

  Future<void> _reload() => ref.read(ownerTodayDataProvider.notifier).refresh();

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final now = ref.watch(ownerClockProvider).now();
    final data = ref.watch(ownerTodayDataProvider);
    final snapshot = data.value;
    if (snapshot == null) {
      return data.hasError
          ? OwnerProblem(
              screen: 'Beds',
              keyPrefix: 'owner.beds',
              offline: data.error is OwnerCloudOffline,
              onRetry: _reload,
            )
          : const OwnerLoading();
    }
    final today = snapshot.today;
    final all = boardView(
      today.rooms,
      const BoardFilter(),
      now: now,
      graceMinutes: today.graceMinutes,
    );
    final shown = _only == null
        ? all
        : boardView(
            today.rooms,
            BoardFilter(status: _only),
            now: now,
            graceMinutes: today.graceMinutes,
          );
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        key: const ValueKey('owner.beds'),
        padding: const EdgeInsets.all(Space.x16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (snapshot.offline) ...[
            OwnerOfflineNote(
              loadedAt: snapshot.loadedAt,
              now: now,
              textKey: 'owner.beds.offline',
            ),
            const SizedBox(height: Space.x16),
          ],
          Semantics(
            header: true,
            child: Text('Beds right now', style: t.pageTitle),
          ),
          const SizedBox(height: Space.x12),
          if (all.overstays.isNotEmpty) ...[
            _OverstayCard(all.overstays, now: now),
            const SizedBox(height: Space.x12),
          ],
          Row(
            children: [
              for (final (i, s) in _order.indexed) ...[
                if (i > 0) const SizedBox(width: Space.x8),
                Expanded(
                  child: _CountTile(
                    s,
                    all.counts[s] ?? 0,
                    selected: _only == s,
                    onTap: () => setState(() => _only = _only == s ? null : s),
                  ),
                ),
              ],
            ],
          ),
          if (_only case final only?) ...[
            const SizedBox(height: Space.x8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _showing(only),
                    key: const ValueKey('owner.beds.filter'),
                    style: t.secondary.copyWith(color: c.inkSoft),
                  ),
                ),
                TextButton(
                  key: const ValueKey('owner.beds.showAll'),
                  onPressed: () => setState(() => _only = null),
                  child: const Text('Show all'),
                ),
              ],
            ),
          ],
          const SizedBox(height: Space.x12),
          if (shown.rooms.isEmpty)
            Text(
              _only == null ? 'No beds yet.' : _none(_only!),
              key: const ValueKey('owner.beds.empty'),
              style: t.body.copyWith(color: c.inkSoft),
            ),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 320 ? 2 : 1;
              final width =
                  (constraints.maxWidth - Space.x12 * (columns - 1)) / columns;
              return Wrap(
                spacing: Space.x12,
                runSpacing: Space.x12,
                children: [
                  for (final room in shown.rooms)
                    SizedBox(
                      width: width,
                      child: _RoomCard(
                        room,
                        now: now,
                        grace: today.graceMinutes,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// The v2 tile for a board status (brief "Owner phone", 9b): Ready white
/// with a marine border, Occupied marine-tint, Overstay red, To clean
/// butter dashed.
BedTileStatus _tileStatus(BoardStatus s) => switch (s) {
  BoardStatus.ready => BedTileStatus.ready,
  BoardStatus.occupied => BedTileStatus.occupied,
  BoardStatus.overstay => BedTileStatus.overstay,
  BoardStatus.toClean => BedTileStatus.toClean,
};

/// "To clean", as the tiles and Today's Beds now say it.
String _word(BoardStatus s) => _tileStatus(s).spoken;

String _showing(BoardStatus s) => switch (s) {
  BoardStatus.ready => 'Showing ready beds only.',
  BoardStatus.occupied => 'Showing occupied beds only.',
  BoardStatus.overstay => 'Showing overstays only.',
  BoardStatus.toClean => 'Showing beds to clean only.',
};

String _none(BoardStatus s) => switch (s) {
  BoardStatus.ready => 'No beds are ready.',
  BoardStatus.occupied => 'No beds are occupied.',
  BoardStatus.overstay => 'No overstays.',
  BoardStatus.toClean => 'No beds to clean.',
};

/// Red: how many overstays, and where and how long past the grace period.
class _OverstayCard extends StatelessWidget {
  const _OverstayCard(this.overstays, {required this.now});

  final List<OverstayAlert> overstays;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Container(
      key: const ValueKey('owner.beds.overstays'),
      padding: const EdgeInsets.all(Space.x14),
      decoration: BoxDecoration(
        color: c.redTint,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: c.redBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Icon(LucideIcons.triangleAlert, size: 20, color: c.redText),
          ),
          const SizedBox(width: Space.x10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  overstayCount(overstays.length),
                  style: t.bodyMedium.copyWith(color: c.redText),
                ),
                for (final (i, a) in overstays.indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.x4),
                    child: Text(
                      overstayLine(a, now: now),
                      key: ValueKey('owner.beds.overstay.$i'),
                      style: t.secondary.copyWith(color: c.redText),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A count that filters the rooms, in its status's tile colours; a count of
/// 0 is plain white. The chosen one has a thick ink border.
class _CountTile extends StatelessWidget {
  const _CountTile(
    this.status,
    this.count, {
    required this.selected,
    required this.onTap,
  });

  final BoardStatus status;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    var (fill, ink, border, dashed) = switch (status) {
      BoardStatus.occupied => (c.marineTint, c.marine, c.fieldBorder, false),
      BoardStatus.overstay => (c.red, c.white, c.redDark, false),
      BoardStatus.toClean => (c.butter, c.butterText, c.butterBorder, true),
      BoardStatus.ready => (c.white, c.marine, c.marine, false),
    };
    if (count == 0) {
      (fill, ink, border, dashed) = (c.white, c.inkSoft, c.line, false);
    }
    final body = Container(
      constraints: const BoxConstraints(minHeight: Sizes.target),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x8,
        vertical: Space.x6,
      ),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(Radii.tile),
        border: selected
            ? Border.all(color: c.ink, width: Sizes.borderStrong * 2)
            : dashed
            ? null
            : Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$count', style: t.money.copyWith(color: ink)),
          Text(
            _word(status),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.meta.copyWith(color: ink),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: '$count ${_word(status)}',
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('owner.beds.count.${status.name}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(Radii.tile),
          child: dashed && !selected
              ? DashedBorder(color: border, radius: Radii.tile, child: body)
              : body,
        ),
      ),
    );
  }
}

/// A room as on the desk's board: its category stripe (two halves when its
/// beds differ), the room number and category, then a v2 tile per bed that
/// says only its status.
class _RoomCard extends StatelessWidget {
  const _RoomCard(this.room, {required this.now, required this.grace});

  final BoardRoom room;
  final DateTime now;
  final int grace;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final categories = roomCategories(room);
    return Container(
      key: ValueKey('owner.beds.room.${room.id}'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.white,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 4,
            child: Row(
              children: [
                for (final (_, colour) in categories)
                  Expanded(child: ColoredBox(color: c.category(colour).stripe)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.x12,
              Space.x10,
              Space.x12,
              Space.x12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'Room ${room.number}',
                      style: t.secondaryMedium.copyWith(color: c.ink),
                    ),
                    const SizedBox(width: Space.x8),
                    Expanded(
                      child: Text(
                        [for (final (name, _) in categories) name].join(' · '),
                        key: ValueKey('owner.beds.room.${room.id}.category'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: t.meta.copyWith(
                          color: categories.length == 1
                              ? c.category(categories.single.$2).text
                              : c.muted,
                        ),
                      ),
                    ),
                  ],
                ),
                for (final bed in room.beds) ...[
                  const SizedBox(height: Space.x6),
                  _bedTile(bed),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bedTile(BoardBed bed) {
    final status = statusOf(bed, now: now, graceMinutes: grace);
    return BedStatusTile(
      key: ValueKey('owner.beds.bed.${bed.id}'),
      label: bed.label.code,
      text: _word(status),
      status: _tileStatus(status),
      semanticLabel: bed.categoryName,
    );
  }
}
