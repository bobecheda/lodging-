import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../../app/widgets/focus_ring.dart';
import '../../../app/widgets/labeled_field.dart';
import '../../../app/widgets/notes.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/auth/session.dart';
import '../../shifts/domain/shift_close.dart' show reasonCounter, reasonHelper;
import '../../receipts/domain/receipt.dart' show refundIdOfKey;
import '../domain/void_rules.dart';
import 'voids_providers.dart';

/// The receipt's Void… (v2 PR 8b, brief "Receipts and voids (PR 8)"): first
/// "This payment" or "The whole stay", each with its help or the reason it
/// can't be voided (straight to the only possible one); then what the void
/// writes, the warning, the reason (required, 200 at most) and Void. It
/// writes through the same repository methods as the bed panel's "Void this
/// stay" (`VoidsRepository.voidPayment` / `voidStay`).
Future<void> showVoidDialog(BuildContext context, VoidChoices choices) =>
    showDialog<void>(context: context, builder: (_) => VoidDialog(choices));

class VoidDialog extends ConsumerStatefulWidget {
  const VoidDialog(this.choices, {super.key});

  final VoidChoices choices;

  @override
  ConsumerState<VoidDialog> createState() => _VoidDialogState();
}

class _VoidDialogState extends ConsumerState<VoidDialog> {
  late VoidOption? _chosen = widget.choices.single;
  final _reason = TextEditingController();
  String? _error;
  String? _problem;
  var _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit(VoidOption option) async {
    final user = ref.read(sessionProvider);
    if (user == null) return;
    final error = voidReasonError(_reason.text);
    setState(() {
      _error = error;
      _problem = null;
    });
    if (error != null) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(voidsRepositoryProvider);
      final plan = option.plan;
      await (plan.target == VoidTarget.payment
          ? repo.voidPayment(user, plan.targetId, _reason.text)
          : repo.voidStay(user, plan.targetId, _reason.text));
      if (mounted) Navigator.of(context).pop();
    } on VoidRuleViolation catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } on NotPermitted {
      if (mounted) setState(() => _problem = 'You can’t void records.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    return chosen == null ? _choose() : _confirm(chosen);
  }

  Widget _choose() {
    final t = LodgingType.of(context);
    return AlertDialog(
      key: const ValueKey('void.dialog'),
      title: Text('Void this receipt', style: t.sectionTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, o) in widget.choices.options.indexed) ...[
              if (i > 0) const SizedBox(height: Space.x12),
              _OptionCard(
                o,
                onTap: o.possible ? () => setState(() => _chosen = o) : null,
              ),
            ],
          ],
        ),
      ),
      actions: [
        AppButton.secondary(
          key: const ValueKey('void.cancel'),
          label: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _confirm(VoidOption option) {
    final t = LodgingType.of(context);
    final payment = option.target == VoidTarget.payment;
    final canGoBack = widget.choices.start == VoidStart.choose;
    return AlertDialog(
      key: const ValueKey('void.dialog'),
      title: Text(
        payment ? 'Void this payment?' : 'Void this stay?',
        style: t.sectionTitle,
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                option.plan.summary,
                key: const ValueKey('void.summary'),
                style: t.body,
              ),
              const SizedBox(height: Space.x8),
              Text(
                'It can’t be undone. The owner sees it with your reason.',
                style: t.secondary,
              ),
              const SizedBox(height: Space.x12),
              LabeledField(
                label: 'Reason',
                controller: _reason,
                fieldKey: const ValueKey('void.reason'),
                errorText: _error,
                autofocus: true,
                helperText: reasonHelper,
                counterText: reasonCounter(_reason.text),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(option),
              ),
              if (_problem case final p?) ...[
                const SizedBox(height: Space.x12),
                Note.error(p, key: const ValueKey('void.problem')),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (canGoBack)
          AppButton.secondary(
            key: const ValueKey('void.back'),
            label: 'Back',
            onPressed: _busy
                ? null
                : () => setState(() {
                    _chosen = null;
                    _error = null;
                    _problem = null;
                  }),
          )
        else
          AppButton.secondary(
            key: const ValueKey('void.cancel'),
            label: 'Cancel',
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
          ),
        AppButton.destructive(
          key: const ValueKey('void.confirm'),
          label: payment ? 'Void payment' : 'Void stay',
          busy: _busy,
          onPressed: _busy ? null : () => _submit(option),
        ),
      ],
    );
  }
}

/// "This payment" or "The whole stay": its help, or why it can't be
/// voided (then it can't be chosen).
class _OptionCard extends StatelessWidget {
  const _OptionCard(this.option, {required this.onTap});

  final VoidOption option;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final o = option;
    final key = o.target == VoidTarget.payment ? 'payment' : 'stay';
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      child: FocusRing(
        radius: Radii.control,
        child: Material(
          color: c.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.control),
            side: BorderSide(color: enabled ? c.fieldBorder : c.line),
          ),
          child: InkWell(
            key: ValueKey('void.option.$key'),
            borderRadius: BorderRadius.circular(Radii.control),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Sizes.target),
              child: Padding(
                padding: const EdgeInsets.all(Space.x16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      o.title,
                      style: t.bodyMedium.copyWith(
                        color: enabled ? c.ink : c.muted,
                      ),
                    ),
                    const SizedBox(height: Space.x4),
                    Text(
                      o.blocker ?? o.help,
                      key: ValueKey(
                        o.possible
                            ? 'void.option.$key.help'
                            : 'void.option.$key.blocked',
                      ),
                      style: o.possible
                          ? t.secondary.copyWith(color: c.inkSoft)
                          : t.meta.copyWith(color: c.inkSoft),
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

/// Void… under a receipt in the side panel (v2 PR 8b), for `voidRecords`
/// only: users without it see no control and no line about it. A REFUND
/// receipt gets one line instead; a receipt with nothing left to void gets
/// nothing.
class ReceiptVoidAction extends ConsumerWidget {
  const ReceiptVoidAction({super.key, required this.paymentId});

  /// The receipt's key: a payment's id, or a REFUND receipt's.
  final String paymentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final user = ref.watch(sessionProvider);
    if (user == null || !can(user, Permission.voidRecords)) {
      return const SizedBox.shrink();
    }
    if (refundIdOfKey(paymentId) != null) {
      return Text(
        'Refund payouts can’t be voided here. Write the correction in the '
        'corrections book.',
        key: const ValueKey('receipt.refundNoVoid'),
        style: t.meta.copyWith(color: c.inkSoft),
      );
    }
    final view = ref.watch(voidViewProvider(paymentId)).value;
    if (view == null) return const SizedBox.shrink();
    final choices = voidChoices(
      paymentPlan: view.paymentPlan,
      stayPlan: view.stayPlan,
      by: user,
    );
    if (!choices.offered) return const SizedBox.shrink();
    return AppButton.destructive(
      key: const ValueKey('receipt.voidOpen'),
      label: 'Void…',
      onPressed: () => showVoidDialog(context, choices),
    );
  }
}
