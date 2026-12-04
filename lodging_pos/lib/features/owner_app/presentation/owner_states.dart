/// The phone's shared screen states (v2 PR 9a, brief "Owner phone (PR 9)"):
/// loading, a load that failed, and figures shown while offline. Never the
/// raw error text.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../../core/clock/nairobi.dart';

/// The phone never retries a failed load by itself: the screen shows
/// [OwnerProblem] with Try again (and Today's periodic refresh keeps
/// trying), never a skeleton flickering between attempts. Used by
/// `main_owner.dart` and the tests' containers.
Duration? ownerNoRetry(int retryCount, Object error) => null;

/// How long a load may take before its skeleton shows (a quick load shows
/// nothing in between).
const ownerSkeletonAfter = Duration(milliseconds: 300);

/// Loading: nothing for [ownerSkeletonAfter], then grey blocks shaped like
/// the cards. Never a spinner.
class OwnerLoading extends StatefulWidget {
  const OwnerLoading({super.key, this.inline = false});

  /// Inside a page's own list (Audit trail under its filters): the blocks
  /// only, no list of its own.
  final bool inline;

  @override
  State<OwnerLoading> createState() => _OwnerLoadingState();
}

class _OwnerLoadingState extends State<OwnerLoading> {
  Timer? _timer;
  var _shown = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(ownerSkeletonAfter, () {
      if (mounted) setState(() => _shown = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown) {
      return widget.inline ? const SizedBox.shrink() : const SizedBox.expand();
    }
    final c = LodgingColors.of(context);
    Widget block(double height) => Container(
      height: height,
      decoration: BoxDecoration(
        color: c.white,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: c.line),
      ),
      padding: const EdgeInsets.all(Space.x20),
      alignment: Alignment.topLeft,
      child: FractionallySizedBox(
        widthFactor: 0.4,
        child: Container(
          height: Space.x12,
          decoration: BoxDecoration(
            color: c.lineSoft,
            borderRadius: BorderRadius.circular(Radii.pill),
          ),
        ),
      ),
    );
    final blocks = [
      block(120),
      const SizedBox(height: Space.x16),
      block(160),
      const SizedBox(height: Space.x16),
      block(140),
    ];
    return Semantics(
      label: 'Loading',
      child: widget.inline
          ? Column(
              key: const ValueKey('owner.skeleton'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: blocks,
            )
          : ListView(
              key: const ValueKey('owner.skeleton'),
              padding: const EdgeInsets.all(Space.x16),
              physics: const NeverScrollableScrollPhysics(),
              children: blocks,
            ),
    );
  }
}

/// A load that failed with nothing to show: "`<Screen>` couldn’t be loaded.",
/// "No internet." when [offline], and Try again. Keys: `<keyPrefix>.problem`,
/// `.offline`, `.retry`.
class OwnerProblem extends StatelessWidget {
  const OwnerProblem({
    super.key,
    required this.screen,
    required this.keyPrefix,
    required this.offline,
    required this.onRetry,
    this.inline = false,
  });

  /// "Today", "The refund", …
  final String screen;
  final String keyPrefix;
  final bool offline;
  final VoidCallback onRetry;

  /// Inside a page's own list: no list of its own, no padding.
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final children = [
      Text(
        '$screen couldn’t be loaded.',
        key: ValueKey('$keyPrefix.problem'),
        style: t.bodyMedium,
      ),
      if (offline) ...[
        const SizedBox(height: Space.x4),
        Text(
          'No internet.',
          key: ValueKey('$keyPrefix.offline'),
          style: t.body.copyWith(color: c.inkSoft),
        ),
      ],
      const SizedBox(height: Space.x16),
      Align(
        alignment: Alignment.centerLeft,
        child: AppButton.secondary(
          key: ValueKey('$keyPrefix.retry'),
          label: 'Try again',
          onPressed: onRetry,
        ),
      ),
    ];
    return inline
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          )
        : ListView(
            padding: const EdgeInsets.all(Space.x24),
            children: children,
          );
  }
}

/// Figures shown while offline: "No internet. Showing what was loaded at
/// 08:10." on butter.
class OwnerOfflineNote extends StatelessWidget {
  const OwnerOfflineNote({
    super.key,
    required this.loadedAt,
    required this.now,
    this.textKey = 'owner.today.offline',
  });

  final DateTime loadedAt;
  final DateTime now;

  /// The text's key: `owner.today.offline`, `owner.cash.offline`.
  final String textKey;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final at = formatWhen(loadedAt, now: now).replaceFirst('today ', '');
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x12,
        vertical: Space.x10,
      ),
      decoration: BoxDecoration(
        color: c.butterTint,
        borderRadius: BorderRadius.circular(Radii.control),
        border: Border.all(color: c.butterBorder),
      ),
      child: Text(
        'No internet. Showing what was loaded at $at.',
        key: ValueKey(textKey),
        style: t.body.copyWith(color: c.butterText),
      ),
    );
  }
}
