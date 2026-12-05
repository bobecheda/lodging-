import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../../app/widgets/filter_pill.dart';
import '../../../app/widgets/labeled_field.dart';
import '../../../app/widgets/notes.dart';
import '../../../core/auth/user_account.dart';
import '../../../core/clock/nairobi.dart';
import '../../auth/domain/credentials.dart';
import '../data/owner_cloud.dart';
import '../data/owner_more_repository.dart';
import '../domain/owner_more.dart';
import 'owner_app.dart';
import 'owner_providers.dart';
import 'owner_states.dart';

/// A page under More: "‹ More", its title, then [children]; or, while it
/// loads or after a load failed, [state] instead (the phone's shared
/// states, v2 PR 9a).
class OwnerMorePage extends StatelessWidget {
  const OwnerMorePage({
    super.key,
    required this.title,
    required this.listKey,
    required this.children,
    this.onRefresh,
  }) : state = null;

  /// Loading or a load that failed: [state] under "‹ More".
  const OwnerMorePage.state({super.key, required Widget this.state})
    : title = '',
      listKey = '',
      children = const [],
      onRefresh = null;

  final String title;
  final String listKey;
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final Widget? state;

  @override
  Widget build(BuildContext context) {
    final t = LodgingType.of(context);
    final body = state;
    final list = ListView(
      key: ValueKey(listKey),
      padding: const EdgeInsets.fromLTRB(
        Space.x16,
        Space.x8,
        Space.x16,
        Space.x16,
      ),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        Semantics(header: true, child: Text(title, style: t.pageTitle)),
        const SizedBox(height: Space.x12),
        ...children,
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.x8, Space.x8, Space.x16, 0),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('more.back'),
              onPressed: () => context.go(OwnerRoutes.more),
              icon: const Icon(LucideIcons.arrowLeft, size: 18),
              label: Text('More', style: t.bodyMedium),
            ),
          ),
        ),
        Expanded(
          child:
              body ??
              (onRefresh == null
                  ? list
                  : RefreshIndicator(onRefresh: onRefresh!, child: list)),
        ),
      ],
    );
  }
}

/// [value]'s page: [data] once loaded; the skeleton, or "[what] couldn’t
/// be loaded." with Try again (never the raw error).
Widget ownerMorePageOf<T>(
  AsyncValue<T> value, {
  required String what,
  required String keyPrefix,
  required VoidCallback onRetry,
  required Widget Function(T data) data,
}) => switch (value) {
  AsyncData(:final value) => data(value),
  AsyncError(:final error) => OwnerMorePage.state(
    state: OwnerProblem(
      screen: what,
      keyPrefix: keyPrefix,
      offline: error is OwnerCloudOffline,
      onRetry: onRetry,
    ),
  ),
  _ => const OwnerMorePage.state(state: OwnerLoading()),
};

/// A white v2 card: 1 px line, card radius (the desk's L1 card).
class OwnerCardFrame extends StatelessWidget {
  const OwnerCardFrame({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: c.white,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

// ── Audit trail ──────────────────────────────────────────────────────────

/// More → Audit trail (read-only): the latest entries, newest first, with
/// who, what, where and when; details only where they hold no guest data.
class OwnerAuditScreen extends ConsumerStatefulWidget {
  const OwnerAuditScreen({super.key});

  @override
  ConsumerState<OwnerAuditScreen> createState() => _OwnerAuditState();
}

class _OwnerAuditState extends ConsumerState<OwnerAuditScreen> {
  String? _userId;
  AuditKind? _kind;
  int? _days;

  static const _periods = {null: 'All', 1: 'Today', 7: '7 days', 30: '30 days'};

  AuditFilter _filter(DateTime now) => AuditFilter(
    userId: _userId,
    kind: _kind,
    since: switch (_days) {
      null => null,
      1 => dayStartOf(now),
      final d => now.subtract(Duration(days: d)),
    },
  );

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final now = ref.watch(ownerClockProvider).now();
    final filter = _filter(now);
    final entries = ref.watch(ownerAuditProvider(filter));
    final staff = ref.watch(ownerStaffProvider).value ?? const [];
    Widget chip<T>(
      String key,
      String label,
      T value,
      T selected,
      void Function(T) on,
    ) => FilterPill(
      key: ValueKey(key),
      label: label,
      selected: value == selected,
      onTap: () => setState(() => on(value)),
    );
    return OwnerMorePage(
      title: 'Audit trail',
      listKey: 'owner.audit',
      onRefresh: () => ref.refresh(ownerAuditProvider(filter).future),
      children: [
        Wrap(
          spacing: Space.x8,
          runSpacing: Space.x8,
          children: [
            chip<AuditKind?>(
              'audit.kind.all',
              'Everything',
              null,
              _kind,
              (v) => _kind = v,
            ),
            for (final k in AuditKind.values)
              chip<AuditKind?>(
                'audit.kind.${k.name}',
                k.label,
                k,
                _kind,
                (v) => _kind = v,
              ),
          ],
        ),
        const SizedBox(height: Space.x8),
        Wrap(
          spacing: Space.x8,
          runSpacing: Space.x8,
          children: [
            for (final MapEntry(:key, :value) in _periods.entries)
              chip<int?>(
                'audit.days.${key ?? 'all'}',
                value,
                key,
                _days,
                (v) => _days = v,
              ),
          ],
        ),
        const SizedBox(height: Space.x8),
        DropdownButton<String?>(
          key: const ValueKey('audit.person'),
          isExpanded: true,
          value: _userId,
          items: [
            const DropdownMenuItem(value: null, child: Text('Everyone')),
            for (final s in staff)
              DropdownMenuItem(value: s.id, child: Text(s.name)),
          ],
          onChanged: (v) => setState(() => _userId = v),
        ),
        const SizedBox(height: Space.x12),
        switch (entries) {
          AsyncData(value: final list) =>
            list.isEmpty
                ? Text(
                    'Nothing matches.',
                    key: const ValueKey('owner.audit.empty'),
                    style: t.secondary.copyWith(color: c.muted),
                  )
                : OwnerCardFrame(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, e) in list.indexed) ...[
                          if (i > 0) Divider(height: 1, color: c.lineSoft),
                          Padding(
                            key: ValueKey('audit.entry.$i'),
                            padding: const EdgeInsets.all(Space.x12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(e.action, style: t.bodyMedium),
                                if (e.detail case final d?)
                                  Text(
                                    d,
                                    key: ValueKey('audit.entry.$i.detail'),
                                    style: t.secondary.copyWith(
                                      color: c.inkSoft,
                                    ),
                                  ),
                                Text(
                                  '${e.who} · ${e.where} · '
                                  '${formatWhen(e.at, now: now)}',
                                  key: ValueKey('audit.entry.$i.who'),
                                  style: t.secondary.copyWith(color: c.muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
          AsyncError(:final error) => OwnerProblem(
            screen: 'The audit trail',
            keyPrefix: 'owner.audit',
            offline: error is OwnerCloudOffline,
            onRetry: () => ref.invalidate(ownerAuditProvider(filter)),
            inline: true,
          ),
          _ => const OwnerLoading(inline: true),
        },
      ],
    );
  }
}

/// Nairobi midnight starting [now]'s day.
DateTime dayStartOf(DateTime now) {
  final t = toNairobi(now);
  return nairobiInstant(t.year, t.month, t.day);
}

// ── Staff ────────────────────────────────────────────────────────────────

/// More → Staff (read-only): everyone on the desk, and who is disabled.
class OwnerStaffScreen extends ConsumerWidget {
  const OwnerStaffScreen({super.key});

  static String _role(Role r) => switch (r) {
    Role.owner => 'Owner',
    Role.supervisor => 'Supervisor',
    Role.receptionist => 'Receptionist',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return ownerMorePageOf(
      ref.watch(ownerStaffProvider),
      what: 'Staff',
      keyPrefix: 'owner.staff',
      onRetry: () => ref.invalidate(ownerStaffProvider),
      data: (list) => OwnerMorePage(
        title: 'Staff',
        listKey: 'owner.staff',
        onRefresh: () => ref.refresh(ownerStaffProvider.future),
        children: [
          OwnerCardFrame(
            child: Column(
              children: [
                for (final (i, s) in list.indexed) ...[
                  if (i > 0) Divider(height: 1, color: c.lineSoft),
                  Padding(
                    key: ValueKey('owner.staff.${s.username}'),
                    padding: const EdgeInsets.all(Space.x12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.name,
                                style: t.bodyMedium.copyWith(
                                  color: s.active ? c.ink : c.muted,
                                ),
                              ),
                              Text(
                                '${_role(s.role)} · ${s.username}'
                                '${s.active ? '' : ' · Disabled'}',
                                style: t.secondary.copyWith(color: c.muted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Change password ──────────────────────────────────────────────────────

/// More → Change password: current, new, new again. It is also the
/// owner's password at the desk, which asks for the new one (online) the
/// next time.
class OwnerPasswordScreen extends ConsumerStatefulWidget {
  const OwnerPasswordScreen({super.key});

  @override
  ConsumerState<OwnerPasswordScreen> createState() => _OwnerPasswordState();
}

class _OwnerPasswordState extends ConsumerState<OwnerPasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _repeat = TextEditingController();
  String? _problem;
  var _done = false;
  var _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final signedIn = ref.read(ownerSessionProvider).value;
    if (signedIn == null) return;
    if (_next.text != _repeat.text) {
      setState(() => _problem = 'The new passwords don’t match.');
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
      _done = false;
    });
    try {
      await ref
          .read(ownerMoreRepositoryProvider)
          .changePassword(
            ownerAccount(signedIn),
            current: _current.text,
            next: _next.text,
          );
      if (mounted) {
        setState(() => _done = true);
        _current.clear();
        _next.clear();
        _repeat.clear();
      }
    } on OwnerPasswordRefused catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } on OwnerCloudOffline {
      if (mounted) {
        setState(
          () =>
              _problem = 'Changing your password needs an internet connection.',
        );
      }
    } on OwnerCloudRefused catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } on OwnerSignInRefused {
      ref.read(ownerSessionProvider.notifier).ended();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return OwnerMorePage(
      title: 'Change password',
      listKey: 'owner.password',
      children: [
        Text(
          'It is also your password at the desk: the desk asks for the new '
          'one, once, the next time you sign in there (it needs the '
          'internet then).',
          style: t.secondary.copyWith(color: c.inkSoft),
        ),
        const SizedBox(height: Space.x12),
        if (_done) ...[
          const Note.info(
            'Password changed.',
            key: ValueKey('ownerPassword.done'),
          ),
          const SizedBox(height: Space.x12),
        ],
        LabeledField(
          label: 'Current password',
          controller: _current,
          fieldKey: const ValueKey('ownerPassword.current'),
          obscureText: true,
          autofillHints: const [AutofillHints.password],
        ),
        const SizedBox(height: Space.x12),
        LabeledField(
          label: 'New password',
          controller: _next,
          fieldKey: const ValueKey('ownerPassword.new'),
          obscureText: true,
          helperText: 'At least $minPasswordLength characters',
          autofillHints: const [AutofillHints.newPassword],
        ),
        const SizedBox(height: Space.x12),
        LabeledField(
          label: 'New password again',
          controller: _repeat,
          fieldKey: const ValueKey('ownerPassword.repeat'),
          obscureText: true,
          onSubmitted: (_) => _save(),
        ),
        if (_problem != null) ...[
          const SizedBox(height: Space.x12),
          Note.error(_problem!, key: const ValueKey('ownerPassword.problem')),
        ],
        const SizedBox(height: Space.x16),
        AppButton.primary(
          key: const ValueKey('ownerPassword.save'),
          label: 'Change password',
          large: true,
          busy: _busy,
          onPressed: _save,
        ),
      ],
    );
  }
}
