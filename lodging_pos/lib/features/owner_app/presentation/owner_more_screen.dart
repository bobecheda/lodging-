import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../domain/owner_more.dart';
import 'owner_app.dart';
import 'owner_more_pages.dart';
import 'owner_providers.dart';

/// More (v2 PR 9c): Reports (PR 10), Cash, the Audit trail, Staff and
/// Change password, one line each; who is signed in; Sign out.
class OwnerMoreScreen extends ConsumerWidget {
  const OwnerMoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final signedIn = ref.watch(ownerSessionProvider).value;
    final today = ref.watch(ownerTodayDataProvider).value?.today;
    final now = ref.watch(ownerClockProvider).now();
    Widget line() => Divider(height: 1, color: c.lineSoft);
    return ListView(
      key: const ValueKey('owner.more'),
      padding: const EdgeInsets.all(Space.x16),
      children: [
        Semantics(header: true, child: Text('More', style: t.pageTitle)),
        const SizedBox(height: Space.x12),
        OwnerCardFrame(
          child: Column(
            children: [
              _MenuRow(
                keyName: 'reports',
                icon: LucideIcons.chartColumn,
                title: 'Reports',
                onTap: () => context.go(OwnerRoutes.reports),
              ),
              line(),
              _MenuRow(
                keyName: 'cash',
                icon: LucideIcons.wallet,
                title: 'Cash',
                onTap: () => context.go(OwnerRoutes.cash),
              ),
              line(),
              _MenuRow(
                keyName: 'audit',
                icon: LucideIcons.history,
                title: 'Audit trail',
                onTap: () => context.go(OwnerRoutes.audit),
              ),
              line(),
              _MenuRow(
                keyName: 'staff',
                icon: LucideIcons.users,
                title: 'Staff',
                onTap: () => context.go(OwnerRoutes.staff),
              ),
              line(),
              _MenuRow(
                keyName: 'password',
                icon: LucideIcons.keyRound,
                title: 'Change password',
                onTap: () => context.go(OwnerRoutes.password),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.x16),
        OwnerCardFrame(
          padding: const EdgeInsets.all(Space.x16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Signed in as', style: t.meta.copyWith(color: c.muted)),
              const SizedBox(height: Space.x8),
              Text(
                [
                  'Owner',
                  if (today != null && today.lodgingName.isNotEmpty)
                    today.lodgingName,
                ].join(' · '),
                style: t.bodyMedium,
              ),
              Text(
                signedIn?.email ?? '',
                key: const ValueKey('owner.more.email'),
                style: t.body.copyWith(color: c.inkSoft),
              ),
              const SizedBox(height: Space.x8),
              Text(
                today == null ? '' : deskSyncedLine(today.desks, now),
                key: const ValueKey('owner.more.desk'),
                style: t.secondary.copyWith(color: c.muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.x16),
        AppButton.secondary(
          key: const ValueKey('owner.signOut'),
          label: 'Sign out',
          icon: LucideIcons.logOut,
          large: true,
          onPressed: () => ref.read(ownerSessionProvider.notifier).signOut(),
        ),
      ],
    );
  }
}

/// One line of More: an icon, the title, a chevron.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.keyName,
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final String keyName;
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        key: ValueKey('owner.more.$keyName'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Sizes.target + 8),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.x16,
              vertical: Space.x12,
            ),
            child: Row(
              children: [
                Icon(icon, size: 20, color: c.marine),
                const SizedBox(width: Space.x12),
                Expanded(child: Text(title, style: t.bodyMedium)),
                Icon(LucideIcons.chevronRight, size: 18, color: c.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
