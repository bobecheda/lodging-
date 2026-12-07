import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/theme.dart';
import '../../../app/widgets/brand_wordmark.dart';
import '../../dashboard/domain/dashboard.dart';
import '../domain/owner_today.dart';
import 'owner_app.dart';
import 'owner_providers.dart';
import '../../../app/widgets/focus_ring.dart';

/// The phone's frame (v2 PR 9a): the header (wordmark and date, then how
/// fresh the figures are and the desk's state), the screen, and the bottom
/// bar with Lucide icons and labels. Since story/ui-bars-tint both bars
/// are marine-tint with a field-border line, the active tab a solid marine
/// pill. Coming back to the app reloads Today.
class OwnerShell extends ConsumerStatefulWidget {
  const OwnerShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  ConsumerState<OwnerShell> createState() => _OwnerShellState();
}

class _OwnerShellState extends ConsumerState<OwnerShell> {
  late final AppLifecycleListener _lifecycle;

  /// Moves "Updated N min ago" on between reloads (off in tests).
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () =>
          unawaited(ref.read(ownerTodayDataProvider.notifier).refresh()),
    );
    if (ref.read(ownerRefreshIntervalProvider) != null) {
      _tick = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final at = widget.location == OwnerRoutes.refund
        ? OwnerRoutes.today
        : widget.location.startsWith('${OwnerRoutes.more}/')
        ? OwnerRoutes.more
        : widget.location;
    final index = OwnerRoutes.tabs.indexOf(at);
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(now: ref.watch(ownerClockProvider).now()),
          Expanded(child: widget.child),
        ],
      ),
      bottomNavigationBar: _BottomBar(
        index: index < 0 ? 0 : index,
        onTap: (i) => context.go(OwnerRoutes.tabs[i]),
      ),
    );
  }
}

/// The bottom bar's tabs, in [OwnerRoutes.tabs] order.
const _tabs = [
  ('today', LucideIcons.house, 'Today'),
  ('money', LucideIcons.banknote, 'Money'),
  ('beds', LucideIcons.bedDouble, 'Beds'),
  ('prices', LucideIcons.tag, 'Prices'),
  ('more', LucideIcons.ellipsis, 'More'),
];

/// Above the pill, inside each tab.
const _pillTop = Space.x8;

/// The bottom bar (brief, "Bars in light blue"): marine-tint with a
/// field-border line at the top; inactive tabs ink-soft; the active one a
/// solid marine pill behind a white icon, its label marine 600. The pill
/// moves with the tab-change motion (instant with reduced motion).
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.index, required this.onTap});

  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final m = LodgingMotion.of(context);
    const pill = Sizes.phoneTabPill;
    return Container(
      key: const ValueKey('owner.nav'),
      decoration: BoxDecoration(
        color: c.marineTint,
        border: Border(top: BorderSide(color: c.fieldBorder)),
      ),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final tab = box.maxWidth / _tabs.length;
            return Stack(
              children: [
                AnimatedPositioned(
                  key: const ValueKey('owner.nav.pill'),
                  duration: m.tabIndicator.duration,
                  curve: m.tabIndicator.curve,
                  left: tab * index + (tab - pill.width) / 2,
                  top: _pillTop,
                  width: pill.width,
                  height: pill.height,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.marine,
                      borderRadius: BorderRadius.circular(pill.height / 2),
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, (key, icon, label)) in _tabs.indexed)
                      Expanded(
                        child: _Tab(
                          key: ValueKey('owner.nav.$key'),
                          icon: icon,
                          label: label,
                          active: i == index,
                          onTap: () => onTap(i),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Where the pill sits in a tab: centred, [_pillTop] from the top.
Rect _pillArea(Size tab) => Rect.fromLTWH(
  (tab.width - Sizes.phoneTabPill.width) / 2,
  _pillTop,
  Sizes.phoneTabPill.width,
  Sizes.phoneTabPill.height,
);

class _Tab extends StatelessWidget {
  const _Tab({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    const pill = Sizes.phoneTabPill;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      // The ring goes round the pill (white inside it on the active one),
      // not the whole tab.
      child: FocusRing(
        radius: pill.height / 2,
        onMarine: active,
        area: _pillArea,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(Radii.tab),
            focusColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Sizes.target),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.x4,
                  _pillTop,
                  Space.x4,
                  Space.x8,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: pill.width,
                      height: pill.height,
                      child: Icon(
                        icon,
                        size: 20,
                        color: active ? c.white : c.inkSoft,
                      ),
                    ),
                    const SizedBox(height: Space.x4),
                    Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: t.meta.copyWith(
                        color: active ? c.marine : c.inkSoft,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final snapshot = ref.watch(ownerTodayDataProvider).value;
    final meta = t.meta.copyWith(color: c.inkSoft);
    final desk = snapshot == null ? null : deskLine(snapshot.today.desks, now);
    // A small white pill on the bar (brief, "Bars in light blue").
    Widget chip(String key, Widget child) => Container(
      key: ValueKey(key),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x10,
        vertical: Space.x4,
      ),
      decoration: BoxDecoration(
        color: c.white,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: child,
    );
    return Container(
      key: const ValueKey('owner.header'),
      decoration: BoxDecoration(
        color: c.marineTint,
        border: Border(bottom: BorderSide(color: c.fieldBorder)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.x16,
            Space.x12,
            Space.x16,
            Space.x12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: Space.x12,
                runSpacing: Space.x4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  // Not before the first load: the name comes with it, and
                  // the wordmark's "[LODGING NAME]" placeholder is for setup.
                  if (snapshot?.today.lodgingName.trim() case final name?
                      when name.isNotEmpty)
                    BrandWordmark(
                      key: const ValueKey('owner.wordmark'),
                      name: name,
                      size: WordmarkSize.bar,
                      onDark: false,
                      showWord: false,
                    ),
                  Text(
                    formatLongDate(now),
                    key: const ValueKey('owner.date'),
                    style: t.body.copyWith(color: c.marine),
                  ),
                ],
              ),
              if (snapshot != null) ...[
                const SizedBox(height: Space.x6),
                // Two white pills: freshness, then the desk with its dot.
                // Offline there is no freshness pill: Today's butter note
                // says it, once.
                Wrap(
                  spacing: Space.x8,
                  runSpacing: Space.x4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!snapshot.offline)
                      chip(
                        'owner.updated.pill',
                        Text(
                          updatedLine(snapshot.loadedAt, now),
                          key: const ValueKey('owner.updated'),
                          style: meta,
                        ),
                      ),
                    chip(
                      'owner.desk.pill',
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            key: const ValueKey('owner.desk.dot'),
                            width: Space.x8,
                            height: Space.x8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: desk!.problem
                                  ? c.red
                                  : desk.online
                                  ? c.green
                                  : c.muted,
                            ),
                          ),
                          const SizedBox(width: Space.x6),
                          Flexible(
                            child: Text(
                              desk.text,
                              key: const ValueKey('owner.desk'),
                              style: desk.problem
                                  ? meta.copyWith(color: c.redText)
                                  : meta,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
