/// The cards of Today (Figma "01 Today"), shared by the desk's Today and the
/// owner's phone. They show what they're given; where a row leads is the
/// screen's to say.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/theme.dart';
import '../../../core/money/kes.dart';
import '../../shifts/domain/cash_review.dart';
import '../../shifts/domain/drawer.dart';
import '../domain/dashboard.dart';

/// A white card with a caps heading, like the phone design's.
class TodayCard extends StatelessWidget {
  const TodayCard({
    required this.title,
    required this.child,
    this.badge,
    super.key,
  });

  final String title;
  final Widget? badge;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = LodgingType.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(Space.x20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Flexible(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: t.secondary),
                  ),
                ),
                if (badge != null) ...[const SizedBox(width: Space.x8), badge!],
              ],
            ),
            const SizedBox(height: Space.x12),
            child,
          ],
        ),
      ),
    );
  }
}

/// A text-sized ▲ or ▼ (v2 PR 9a): drawn, since the bundled fonts have no
/// ▲ ▼. Always beside words that say the change, so colour is never the
/// only signal.
class TrendArrow extends StatelessWidget {
  const TrendArrow({
    super.key,
    required this.up,
    required this.colour,
    required this.size,
  });

  final bool up;
  final Color colour;

  /// The text's font size.
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size * 0.8,
      child: CustomPaint(
        painter: _TrianglePainter(up: up, colour: colour),
      ),
    ),
  );
}

class _TrianglePainter extends CustomPainter {
  _TrianglePainter({required this.up, required this.colour});

  final bool up;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height * 0.8;
    final top = (size.height - h) / 2;
    final path = up
        ? (Path()
            ..moveTo(w / 2, top)
            ..lineTo(w, top + h)
            ..lineTo(0, top + h))
        : (Path()
            ..moveTo(0, top)
            ..lineTo(w, top)
            ..lineTo(w / 2, top + h));
    canvas.drawPath(path..close(), Paint()..color = colour);
  }

  @override
  bool shouldRepaint(_TrianglePainter old) =>
      old.up != up || old.colour != colour;
}

/// A comparison line, "▲ 12% vs last Wednesday (KES 16,400)": the arrow
/// (green up, red text down; the light tints on the marine hero), then the
/// words in ink-soft. Read aloud as "Up 12% vs …".
class ChangeLine extends StatelessWidget {
  const ChangeLine(
    this.line, {
    super.key,
    required this.keyName,
    this.onHero = false,
  });

  final String line;

  /// The text's key; the arrow's is `<keyName>.up` or `.down`.
  final String keyName;
  final bool onHero;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final style = t.secondary.copyWith(
      color: onHero ? c.marineTint : c.inkSoft,
    );
    final (up, rest) = switch (line) {
      _ when line.startsWith('▲ ') => (true, line.substring(2)),
      _ when line.startsWith('▼ ') => (false, line.substring(2)),
      _ => (null, line),
    };
    final colour = switch ((up, onHero)) {
      (true, false) => c.green,
      (true, true) => c.greenTint,
      (false, false) => c.redText,
      _ => c.redTint,
    };
    return Semantics(
      label: switch (up) {
        true => 'Up $rest',
        false => 'Down $rest',
        null => rest,
      },
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (up != null) ...[
            TrendArrow(
              key: ValueKey('$keyName.${up ? 'up' : 'down'}'),
              up: up,
              colour: colour,
              size: style.fontSize!,
            ),
            const SizedBox(width: Space.x4),
          ],
          Flexible(
            child: Text(rest, key: ValueKey(keyName), style: style),
          ),
        ],
      ),
    );
  }
}

/// A thin bar of coloured segments, e.g. cash and M-Pesa.
/// A bar split by amount. Each segment is its amount, fill and, for the
/// lighter shade of a hue, an outline (M-Pesa marine, cash marine-tint with
/// a marine outline; docs/design-system.md, "Colour").
class SegmentBar extends StatelessWidget {
  const SegmentBar(
    this.segments, {
    super.key,
    required this.height,
    this.empty,
  });

  final List<(int, Color, Color?)> segments;
  final double height;

  /// The bar with nothing in it (default: the line colour).
  final Color? empty;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final shown = [
      for (final (n, fill, outline) in segments)
        if (n > 0) (n, fill, outline),
    ];
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: shown.isEmpty
              ? ColoredBox(color: empty ?? c.line)
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (n, fill, outline) in shown)
                      Expanded(
                        flex: n,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: fill,
                            border: outline == null
                                ? null
                                : Border.all(color: outline),
                            borderRadius: BorderRadius.circular(height / 2),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Needs you: the [rows] given (oldest first in each kind), at most
/// [shown], with their count as a red badge.
class AttentionCard extends StatelessWidget {
  const AttentionCard({required this.rows, this.shown = 4, super.key});

  final List<Widget> rows;
  final int shown;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return TodayCard(
      key: const ValueKey('today.attention'),
      title: 'Needs you',
      badge: rows.isEmpty
          ? null
          : Container(
              key: const ValueKey('today.attention.count'),
              padding: const EdgeInsets.symmetric(
                horizontal: Space.x8,
                vertical: 1,
              ),
              decoration: BoxDecoration(
                color: c.red,
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
              child: Text(
                '${rows.length}',
                style: t.meta.copyWith(color: c.white),
              ),
            ),
      child: rows.isEmpty
          ? Text(
              'Nothing needs you right now.',
              key: const ValueKey('today.attention.empty'),
              style: t.body.copyWith(color: c.inkSoft),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...rows.take(shown),
                if (rows.length > shown)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.x8),
                    child: Text(
                      'And ${rows.length - shown} more.',
                      style: t.secondary.copyWith(color: c.muted),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Which icon and colours an attention row has (Figma "Attention row").
enum AttentionKind { refund, price, shortage, voided }

/// One row of Needs your attention: an icon in its tint, a title and a
/// one-line subtitle, a figure, and a chevron when it opens something.
class AttentionRow extends StatelessWidget {
  const AttentionRow({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.figure,
    this.onTap,
    super.key,
  });

  /// A refund waiting for the owner; opens its decision (AD-7).
  factory AttentionRow.refund(RefundAwaiting refund, {VoidCallback? onTap}) =>
      AttentionRow(
        key: ValueKey('today.attention.refund.${refund.refundId}'),
        kind: AttentionKind.refund,
        title: 'Refund to approve',
        subtitle: refund.subtitle,
        figure: formatKes(refund.amount),
        onTap: onTap,
      );

  /// A price request waiting for the owner; opens Prices, where it's decided.
  /// A guest in a bed whose payment was voided (AD-7).
  factory AttentionRow.unpaid(UnpaidStay stay, {VoidCallback? onTap}) =>
      AttentionRow(
        key: ValueKey('today.attention.unpaid.${stay.stayId}'),
        kind: AttentionKind.voided,
        title: stay.title,
        subtitle: stay.subtitle,
        figure: stay.figure,
        onTap: onTap,
      );

  /// A cash review rejected (Story B3): the owner follows it up; on the
  /// phone it opens Cash at that entry (v2 PR 9c).
  factory AttentionRow.rejectedReview(
    RejectedReview r, {
    VoidCallback? onTap,
  }) => AttentionRow(
    key: ValueKey('today.attention.rejected.${r.targetId}'),
    kind: AttentionKind.shortage,
    title: r.title,
    subtitle: r.subtitle,
    figure: r.figure,
    onTap: onTap,
  );

  /// Void rows the cloud refused, held on the desk (AD-7); null for none.
  static AttentionRow? heldVoids(int count) => switch (heldVoidsRow(count)) {
    final r? => AttentionRow(
      key: const ValueKey('today.attention.heldVoids'),
      kind: AttentionKind.voided,
      title: r.title,
      subtitle: r.subtitle,
      figure: r.figure,
    ),
    null => null,
  };

  factory AttentionRow.price(
    PriceAwaiting price, {
    required DateTime now,
    VoidCallback? onTap,
  }) => AttentionRow(
    key: ValueKey('today.attention.price.${price.requestId}'),
    kind: AttentionKind.price,
    title: price.title,
    subtitle: price.subtitle(now),
    figure: price.change,
    onTap: onTap,
  );

  final AttentionKind kind;
  final String title;
  final String subtitle;
  final String figure;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final (icon, tint, ink) = switch (kind) {
      AttentionKind.refund => (LucideIcons.rotateCcw, c.redTint, c.redText),
      AttentionKind.price => (LucideIcons.tag, c.marineTint, c.marine),
      AttentionKind.shortage => (LucideIcons.banknote, c.butter, c.butterText),
      AttentionKind.voided => (LucideIcons.ban, c.redTint, c.redText),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.control),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.x8),
        child: Row(
          children: [
            Container(
              width: Sizes.target - 4,
              height: Sizes.target - 4,
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(Radii.control),
              ),
              child: Icon(icon, color: ink, size: 20),
            ),
            const SizedBox(width: Space.x12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.bodyMedium),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.secondary.copyWith(color: c.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.x12),
            Text(figure, style: t.moneySmall),
            if (onTap != null) ...[
              const SizedBox(width: Space.x8),
              Icon(LucideIcons.chevronRight, color: c.muted, size: 20),
            ],
          ],
        ),
      ),
    );
  }
}

/// Collected today (v2 PR 9a): the marine hero, net takings so far
/// against the same time last week, with cash and M-Pesa as two shades of
/// the light tint (M-Pesa solid, cash outlined).
class MoneyCard extends StatelessWidget {
  const MoneyCard(this.money, {required this.vsLine, super.key});

  final TodaysMoney money;
  final String vsLine;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final today = money.today;
    final light = t.body.copyWith(color: c.marineTint);
    Widget method(
      String label,
      int amount,
      Color dot,
      Color? outline,
      String key,
    ) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: Space.x8,
          height: Space.x8,
          decoration: BoxDecoration(
            color: dot,
            shape: BoxShape.circle,
            border: outline == null ? null : Border.all(color: outline),
          ),
        ),
        const SizedBox(width: Space.x6),
        Text(label, style: light),
        const SizedBox(width: Space.x8),
        Text(
          formatKes(amount),
          key: ValueKey(key),
          style: t.moneySmall.copyWith(color: c.white),
        ),
      ],
    );
    return Container(
      key: const ValueKey('today.money'),
      padding: const EdgeInsets.all(Space.x20),
      decoration: BoxDecoration(
        color: c.marine,
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Collected today',
              style: t.secondary.copyWith(color: c.marineTint),
            ),
          ),
          const SizedBox(height: Space.x8),
          Text(
            formatKes(today.net),
            key: const ValueKey('today.money.total'),
            style: t.moneyHero.copyWith(color: c.white),
          ),
          const SizedBox(height: Space.x6),
          ChangeLine(vsLine, keyName: 'today.money.vs', onHero: true),
          const SizedBox(height: Space.x12),
          SegmentBar(
            [
              (today.cash, c.marine, c.marineTint),
              (today.mpesa, c.marineTint, null),
            ],
            height: Space.x8,
            empty: c.marineTint,
          ),
          const SizedBox(height: Space.x12),
          Wrap(
            spacing: Space.x24,
            runSpacing: Space.x6,
            children: [
              method(
                'Cash',
                today.cash,
                c.marine,
                c.marineTint,
                'today.money.cash',
              ),
              method(
                'M-Pesa',
                today.mpesa,
                c.marineTint,
                null,
                'today.money.mpesa',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Drawer should hold (v2 PR 9a): the desk's figure ([drawerHold]) and its
/// last count; "Not counted yet" before the starting cash. Read-only:
/// counting happens at the desk.
class DrawerCard extends StatelessWidget {
  const DrawerCard(this.hold, {required this.now, super.key});

  final DrawerHold? hold;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final hold = this.hold;
    return TodayCard(
      key: const ValueKey('today.drawer'),
      title: 'Drawer should hold',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hold == null ? 'Not counted yet' : formatKes(hold.amount),
            key: const ValueKey('today.drawer.amount'),
            style: hold == null ? t.body.copyWith(color: c.inkSoft) : t.money,
          ),
          if (hold != null) ...[
            const SizedBox(height: Space.x4),
            Text(
              lastCountLine(hold, now: now),
              key: const ValueKey('today.drawer.lastCount'),
              style: t.secondary.copyWith(color: c.inkSoft),
            ),
          ],
        ],
      ),
    );
  }
}

/// Beds now: in use of all, and the four statuses in the v2 tile colours
/// (Occupied the quiet marine tint, Overstay red, To clean butter, Ready
/// white with a marine border); a count of 0 is calm, white with a line.
class BedsCard extends StatelessWidget {
  const BedsCard(this.beds, {super.key});

  final BedsNow beds;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final percent = beds.percentInUse;
    Widget chip(
      String key,
      int count,
      String label, {
      required Color fill,
      required Color ink,
      Color? border,
    }) {
      if (count == 0) {
        fill = c.white;
        ink = c.inkSoft;
        border = c.line;
      }
      return Container(
        key: ValueKey('today.beds.$key'),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.x10,
          vertical: Space.x6,
        ),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(Radii.tile),
          border: Border.all(color: border ?? fill),
        ),
        child: Row(
          children: [
            Text('$count', style: t.moneySmall.copyWith(color: ink)),
            const SizedBox(width: Space.x8),
            Flexible(
              child: Text(label, style: t.body.copyWith(color: ink)),
            ),
          ],
        ),
      );
    }

    Widget pair(Widget a, Widget b) => Row(
      children: [
        Expanded(child: a),
        const SizedBox(width: Space.x8),
        Expanded(child: b),
      ],
    );
    return TodayCard(
      key: const ValueKey('today.beds'),
      title: 'Beds now',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Wraps on a narrow phone.
          Wrap(
            spacing: Space.x10,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(
                '${beds.inUse} of ${beds.total}',
                key: const ValueKey('today.beds.inUse'),
                style: t.money,
              ),
              Text(
                percent == null ? 'No beds yet' : '$percent% occupied',
                key: const ValueKey('today.beds.percent'),
                style: t.body.copyWith(color: c.inkSoft),
              ),
            ],
          ),
          const SizedBox(height: Space.x10),
          SegmentBar([
            (beds.occupied, c.marineTint, c.marine),
            (beds.overstay, c.red, null),
            (beds.toClean, c.butter, null),
            (beds.ready, c.line, null),
          ], height: Space.x10),
          const SizedBox(height: Space.x12),
          pair(
            chip(
              'occupied',
              beds.occupied,
              'Occupied',
              fill: c.marineTint,
              ink: c.marine,
            ),
            chip(
              'overstay',
              beds.overstay,
              'Overstay',
              fill: c.red,
              ink: c.white,
            ),
          ),
          const SizedBox(height: Space.x8),
          pair(
            chip(
              'toClean',
              beds.toClean,
              'To clean',
              fill: c.butter,
              ink: c.butterText,
            ),
            chip(
              'ready',
              beds.ready,
              'Ready',
              fill: c.white,
              ink: c.marine,
              border: c.marine,
            ),
          ),
        ],
      ),
    );
  }
}

/// This month so far: revenue and occupancy, against last month.
class MonthCard extends StatelessWidget {
  const MonthCard(this.month, {required this.now, super.key});

  final ThisMonth month;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    Widget column(String label, String value, String line, String key) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: t.secondary.copyWith(color: c.muted)),
            const SizedBox(height: Space.x4),
            Text(value, key: ValueKey('today.month.$key'), style: t.money),
            const SizedBox(height: Space.x4),
            ChangeLine(line, keyName: 'today.month.${key}Vs'),
          ],
        );
    final occupancy = month.occupancy;
    return TodayCard(
      key: const ValueKey('today.month'),
      title: 'This month · ${monthName(now)}',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: column(
              'Revenue so far',
              formatKes(month.revenue),
              month.revenueLine,
              'revenue',
            ),
          ),
          const SizedBox(width: Space.x16),
          Expanded(
            child: column(
              'Occupancy',
              occupancy == null ? '—' : '$occupancy%',
              month.occupancyLine,
              'occupancy',
            ),
          ),
        ],
      ),
    );
  }
}
