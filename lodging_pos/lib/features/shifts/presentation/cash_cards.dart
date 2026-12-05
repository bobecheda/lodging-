/// The Cash page's shared parts (v2 PR 9c): To review with its cards and
/// the reject dialog, and History with its chips, rows and "Show older".
/// The desk's Cash (`cash_screen.dart`) and the owner's phone (More →
/// Cash) show the same widgets over the same rules (`domain/cash_page.dart`);
/// each screen brings its own data and its own way of deciding. Nothing
/// here reads the desk's database or sync.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../../app/widgets/filter_pill.dart';
import '../../../app/widgets/labeled_field.dart';
import '../../../app/widgets/notes.dart';
import '../domain/cash_page.dart';
import '../domain/cash_review.dart';
import '../domain/shift_close.dart';

/// Decides [item]; throws [CashReviewProblem] with what to show.
typedef DecideReview = Future<void> Function(
  ReviewItem item, {
  required bool approve,
  String? reason,
});

// ── To review ───────────────────────────────────────────────────────────

/// "To review" with its count and a card per item, oldest first.
class ToReviewSection extends StatelessWidget {
  const ToReviewSection({
    super.key,
    required this.reviews,
    required this.offline,
    required this.onDecide,
  });

  final List<ReviewCardData> reviews;

  /// No connection: the buttons are disabled, "Needs internet".
  final bool offline;
  final DecideReview onDecide;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Column(
      key: const ValueKey('cash.toReview'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Semantics(
              header: true,
              child: Text('To review', style: t.sectionTitle),
            ),
            const SizedBox(width: Space.x8),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.x8,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: c.butter,
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
              child: Text(
                '${reviews.length}',
                key: const ValueKey('cash.toReview.count'),
                style: t.meta.copyWith(color: c.butterText),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.x12),
        for (final (i, r) in reviews.indexed) ...[
          if (i > 0) const SizedBox(height: Space.x12),
          ReviewCard(
            key: ValueKey('review.card.${r.item.key}'),
            data: r,
            offline: offline,
            onDecide: onDecide,
          ),
        ],
      ],
    );
  }
}

/// One close or count to review: who and when, the figures and the gap,
/// voids after the close, the reason, and Approve / Reject, or why this
/// user can't decide it. Offline: "Needs internet".
class ReviewCard extends StatefulWidget {
  const ReviewCard({
    super.key,
    required this.data,
    required this.offline,
    required this.onDecide,
  });

  final ReviewCardData data;
  final bool offline;
  final DecideReview onDecide;

  @override
  State<ReviewCard> createState() => _ReviewCardState();
}

class _ReviewCardState extends State<ReviewCard> {
  String? _error;
  var _busy = false;
  var _leaving = false;

  ReviewItem get _item => widget.data.item;

  Future<void> _decide({required bool approve}) async {
    String? reason;
    if (!approve) {
      reason = await showDialog<String>(
        context: context,
        builder: (_) => const RejectReviewDialog(),
      );
      if (reason == null || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onDecide(_item, approve: approve, reason: reason);
      if (mounted) setState(() => _leaving = true);
    } on CashReviewProblem catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final m = LodgingMotion.of(context);
    final i = _item;
    final key = '${i.kind.code}.${i.id}';
    final blocker = widget.data.blocker;
    final offline = widget.offline;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(i.head, style: t.bodyMedium)),
            const SizedBox(width: Space.x12),
            Text(i.when, style: t.meta.copyWith(color: c.muted)),
          ],
        ),
        const SizedBox(height: Space.x8),
        Wrap(
          spacing: Space.x16,
          runSpacing: Space.x4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (label, value) in i.figures)
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$label ',
                      style: t.secondary.copyWith(color: c.muted),
                    ),
                    TextSpan(text: value, style: t.moneySmall),
                  ],
                ),
              ),
            Text(
              i.gapLine,
              key: ValueKey('review.gap.$key'),
              style: t.moneySmall.copyWith(color: c.redText),
            ),
          ],
        ),
        if (i.voidedLine case final v?) ...[
          const SizedBox(height: Space.x4),
          Text(
            v,
            key: ValueKey('review.voided.$key'),
            style: t.secondary.copyWith(color: c.redText),
          ),
        ],
        if (i.note case final n?) ...[
          const SizedBox(height: Space.x8),
          Text('“$n”', style: t.body),
        ],
        if (i.closedBy case final by?) ...[
          const SizedBox(height: Space.x4),
          Text(by, style: t.secondary.copyWith(color: c.muted)),
        ],
        const SizedBox(height: Space.x12),
        if (blocker != null)
          Text(
            blocker,
            key: ValueKey('review.blocked.$key'),
            style: t.meta.copyWith(color: c.inkSoft),
          )
        else ...[
          Wrap(
            spacing: Space.x8,
            runSpacing: Space.x8,
            children: [
              AppButton.primary(
                key: ValueKey('review.approve.$key'),
                label: 'Approve',
                busy: _busy,
                onPressed: _busy || offline
                    ? null
                    : () => _decide(approve: true),
              ),
              AppButton.secondary(
                key: ValueKey('review.reject.$key'),
                label: 'Reject',
                onPressed: _busy || offline
                    ? null
                    : () => _decide(approve: false),
              ),
            ],
          ),
          if (offline) ...[
            const SizedBox(height: Space.x4),
            Text(
              'Needs internet',
              key: ValueKey('review.offline.$key'),
              style: t.meta.copyWith(color: c.muted),
            ),
          ],
        ],
        if (_error case final e?) ...[
          const SizedBox(height: Space.x8),
          Text(
            e,
            key: ValueKey('review.error.$key'),
            style: t.meta.copyWith(color: c.redText),
          ),
        ],
      ],
    );

    return AnimatedOpacity(
      opacity: _leaving ? 0 : 1,
      duration: m.fade.duration,
      curve: m.fade.curve,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.card),
        child: Container(
          decoration: BoxDecoration(
            color: c.white,
            border: Border(
              left: BorderSide(color: c.butter, width: 4),
              top: BorderSide(color: c.line),
              right: BorderSide(color: c.line),
              bottom: BorderSide(color: c.line),
            ),
          ),
          padding: const EdgeInsets.all(Space.x16),
          child: content,
        ),
      ),
    );
  }
}

/// "Reject this?": a reason (required, at most [closeNoteMax] characters);
/// pops it, or null on Cancel.
class RejectReviewDialog extends StatefulWidget {
  const RejectReviewDialog({super.key});

  @override
  State<RejectReviewDialog> createState() => _RejectReviewDialogState();
}

class _RejectReviewDialogState extends State<RejectReviewDialog> {
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final r = _reason.text.trim();
    final problem = r.isEmpty
        ? 'Say why you reject it.'
        : r.length > closeNoteMax
        ? 'Use at most $closeNoteMax characters.'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.of(context).pop(r);
  }

  @override
  Widget build(BuildContext context) {
    final t = LodgingType.of(context);
    return AlertDialog(
      key: const ValueKey('review.rejectDialog'),
      title: Text('Reject this?', style: t.sectionTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: LabeledField(
          label: 'Reason',
          controller: _reason,
          fieldKey: const ValueKey('review.reason'),
          errorText: _error,
          autofocus: true,
          helperText: 'The owner sees it.',
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        AppButton.secondary(
          key: const ValueKey('review.reason.cancel'),
          label: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppButton.destructive(
          key: const ValueKey('review.reason.reject'),
          label: 'Reject',
          onPressed: _submit,
        ),
      ],
    );
  }
}

// ── History ─────────────────────────────────────────────────────────────

/// History: the chips, then the rows (30, then "Show older"), each
/// expanding to its detail. [expandedKey], when given, sits on the
/// expanded row (the phone scrolls to it).
class HistorySection extends StatelessWidget {
  const HistorySection({
    super.key,
    required this.page,
    required this.filter,
    required this.until,
    required this.expanded,
    required this.onFilter,
    required this.onOlder,
    required this.onToggle,
    required this.onRetry,
    this.expandedKey,
  });

  final AsyncValue<CashPageData> page;
  final HistoryFilter filter;
  final HistoryCursor? until;
  final String? expanded;
  final ValueChanged<HistoryFilter> onFilter;
  final ValueChanged<HistoryCursor> onOlder;
  final ValueChanged<String> onToggle;
  final VoidCallback onRetry;
  final GlobalKey? expandedKey;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);

    Widget frame(Widget child) => Container(
      key: const ValueKey('cash.history.frame'),
      decoration: BoxDecoration(
        color: c.white,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
    Widget message(String text, {String key = 'cash.history.empty'}) => frame(
      Padding(
        padding: const EdgeInsets.all(Space.x20),
        child: Text(
          text,
          key: ValueKey(key),
          style: t.secondary.copyWith(color: c.muted),
        ),
      ),
    );

    final Widget list = switch (page) {
      AsyncError() => frame(
        Padding(
          padding: const EdgeInsets.all(Space.x20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The drawer couldn’t be loaded.',
                key: const ValueKey('cash.history.error'),
                style: t.secondary.copyWith(color: c.redText),
              ),
              const SizedBox(height: Space.x12),
              AppButton.secondary(
                key: const ValueKey('cash.history.retry'),
                label: 'Try again',
                onPressed: onRetry,
              ),
            ],
          ),
        ),
      ),
      AsyncData(:final value) when value.chain.isEmpty => message(
        'Nothing yet. The chain starts with the starting cash.',
      ),
      AsyncData(:final value) => _rows(context, value),
      _ => const SizedBox(height: Space.x32),
    };

    return Column(
      key: const ValueKey('cash.history'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text('History', style: t.sectionTitle)),
        const SizedBox(height: Space.x12),
        Wrap(
          spacing: Space.x8,
          runSpacing: Space.x8,
          children: [
            for (final f in HistoryFilter.values)
              FilterPill(
                key: ValueKey('cash.chip.${f.name}'),
                label: f.label,
                selected: f == filter,
                onTap: () => onFilter(f),
              ),
          ],
        ),
        const SizedBox(height: Space.x12),
        list,
      ],
    );
  }

  Widget _rows(BuildContext context, CashPageData data) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final view = historyView(data.chain, filter: filter, until: until);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('cash.history.frame'),
          decoration: BoxDecoration(
            color: c.white,
            borderRadius: BorderRadius.circular(Radii.card),
            border: Border.all(color: c.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: view.rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Space.x20),
                  child: Text(
                    'Nothing yet.',
                    key: const ValueKey('cash.history.empty'),
                    style: t.secondary.copyWith(color: c.muted),
                  ),
                )
              : Column(
                  children: [
                    for (final (i, e) in view.rows.indexed) ...[
                      if (i > 0) Divider(height: 1, color: c.lineSoft),
                      KeyedSubtree(
                        key: expanded == e.key ? expandedKey : null,
                        child: HistoryTile(
                          row: historyRowOf(e, decision: data.decisionOf(e)),
                          expanded: expanded == e.key,
                          onTap: () => onToggle(e.key),
                        ),
                      ),
                    ],
                  ],
                ),
        ),
        if (view.older case final older?) ...[
          const SizedBox(height: Space.x12),
          Align(
            alignment: Alignment.centerLeft,
            child: AppButton.secondary(
              key: const ValueKey('cash.showOlder'),
              label: 'Show older',
              onPressed: () => onOlder(older),
            ),
          ),
        ],
      ],
    );
  }
}

/// One History row: its icon, title and meta (with Needs review, "Matched
/// on recount" or the decision), the result on the right, and its detail
/// when expanded.
class HistoryTile extends StatelessWidget {
  const HistoryTile({
    super.key,
    required this.row,
    required this.expanded,
    required this.onTap,
  });

  final HistoryRow row;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final m = LodgingMotion.of(context);
    final r = row;
    final alarm =
        r.kind == HistoryRowKind.openedBreak ||
        r.kind == HistoryRowKind.closedMissed;
    final icon = switch (r.kind) {
      HistoryRowKind.start => LucideIcons.banknote,
      HistoryRowKind.opened => LucideIcons.clock,
      HistoryRowKind.openedBreak => LucideIcons.triangleAlert,
      HistoryRowKind.closed || HistoryRowKind.closedMissed => LucideIcons.lock,
      HistoryRowKind.check => LucideIcons.check,
      HistoryRowKind.collect => LucideIcons.wallet,
    };
    final resultColour = switch (r.tone) {
      ResultTone.good => c.green,
      ResultTone.bad => c.redText,
      ResultTone.neutral => c.ink,
    };

    final head = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.x16,
          vertical: Space.x8,
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: alarm ? c.redTint : c.marineTint,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 16, color: alarm ? c.redText : c.marine),
            ),
            const SizedBox(width: Space.x12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(r.title, style: t.bodyMedium),
                  Wrap(
                    spacing: Space.x8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(r.meta, style: t.meta.copyWith(color: c.muted)),
                      if (r.needsReview && r.decision == null)
                        StatusBadge(
                          'Needs review',
                          key: ValueKey('cash.row.${r.key}.needsReview'),
                          tone: BadgeTone.warning,
                        ),
                      if (r.matchedOnRecount)
                        Text(
                          'Matched on recount',
                          key: ValueKey('cash.row.${r.key}.onRecount'),
                          style: t.meta.copyWith(color: c.inkSoft),
                        ),
                      if (r.decision case final d?)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!r.decisionRejected) ...[
                              Icon(LucideIcons.check, size: 14, color: c.green),
                              const SizedBox(width: Space.x4),
                            ],
                            Flexible(
                              child: Text(
                                d,
                                key: ValueKey('cash.row.${r.key}.decision'),
                                style: t.meta.copyWith(
                                  color: r.decisionRejected
                                      ? c.redText
                                      : c.green,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.x12),
            if (r.isBreak)
              StatusBadge(
                'Break',
                key: ValueKey('cash.row.${r.key}.break'),
                tone: BadgeTone.danger,
              )
            else if (r.result case final res?)
              Text(
                res,
                key: ValueKey('cash.row.${r.key}.result'),
                style: t.moneySmall.copyWith(color: resultColour),
              ),
          ],
        ),
      ),
    );

    final detail = r.detail.isEmpty
        ? const SizedBox(width: double.infinity)
        : Padding(
            key: ValueKey('cash.row.${r.key}.detail'),
            padding: const EdgeInsets.fromLTRB(
              Space.x16 + 32 + Space.x12,
              0,
              Space.x16,
              Space.x16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (label, value) in r.detail)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.x4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          // Narrower on a phone, so the value keeps room.
                          width: MediaQuery.sizeOf(context).width < 600
                              ? 112
                              : 148,
                          child: Text(
                            label,
                            style: t.secondary.copyWith(color: c.muted),
                          ),
                        ),
                        Expanded(child: Text(value, style: t.secondary)),
                      ],
                    ),
                  ),
              ],
            ),
          );

    return Semantics(
      button: true,
      expanded: r.detail.isEmpty ? null : expanded,
      child: InkWell(
        key: ValueKey('cash.row.${r.key}'),
        onTap: r.detail.isEmpty ? null : onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            head,
            AnimatedSize(
              duration: m.expand.duration,
              curve: m.expand.curve,
              alignment: Alignment.topCenter,
              child: expanded ? detail : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}
