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

/// The phone's frame (v2 PR 9a): the light header (wordmark and date, then
/// one Meta line: how fresh the figures are and the desk's state), the
/// screen, and the bottom bar with Lucide icons and labels. Coming back to
/// the app reloads Today.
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
      bottomNavigationBar: NavigationBar(
        key: const ValueKey('owner.nav'),
        selectedIndex: index < 0 ? 0 : index,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (i) => context.go(OwnerRoutes.tabs[i]),
        destinations: const [
          NavigationDestination(
            key: ValueKey('owner.nav.today'),
            icon: Icon(LucideIcons.house),
            label: 'Today',
          ),
          NavigationDestination(
            key: ValueKey('owner.nav.money'),
            icon: Icon(LucideIcons.banknote),
            label: 'Money',
          ),
          NavigationDestination(
            key: ValueKey('owner.nav.beds'),
            icon: Icon(LucideIcons.bedDouble),
            label: 'Beds',
          ),
          NavigationDestination(
            key: ValueKey('owner.nav.prices'),
            icon: Icon(LucideIcons.tag),
            label: 'Prices',
          ),
          NavigationDestination(
            key: ValueKey('owner.nav.more'),
            icon: Icon(LucideIcons.ellipsis),
            label: 'More',
          ),
        ],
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
    return Container(
      key: const ValueKey('owner.header'),
      decoration: BoxDecoration(
        color: c.white,
        border: Border(bottom: BorderSide(color: c.line)),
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
                    style: t.secondary.copyWith(color: c.inkSoft),
                  ),
                ],
              ),
              if (snapshot != null) ...[
                const SizedBox(height: Space.x6),
                // One Meta line: freshness, then the desk with its dot.
                Wrap(
                  spacing: Space.x12,
                  runSpacing: Space.x4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (snapshot.offline)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.x6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: c.butterTint,
                          borderRadius: BorderRadius.circular(Radii.pill),
                        ),
                        child: Text(
                          updatedLine(snapshot.loadedAt, now, offline: true),
                          key: const ValueKey('owner.updated'),
                          style: meta.copyWith(color: c.butterText),
                        ),
                      )
                    else
                      Text(
                        updatedLine(snapshot.loadedAt, now, offline: false),
                        key: const ValueKey('owner.updated'),
                        style: meta,
                      ),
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
