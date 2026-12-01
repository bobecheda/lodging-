import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../../app/widgets/notes.dart';

/// The focused flows of Cash and the shift (v2 PR 7b, brief "Cash (PR 7)"):
/// no navigation, one centred 480 px card. [onBack] puts "Back to Cash" at
/// the top left and makes Esc go back; null removes both (a count under
/// way has no way out, decision 6).
class CashFlowFrame extends StatelessWidget {
  const CashFlowFrame({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.onBack,
    this.backLabel = 'Back to Cash',
    this.appBar,
  });

  final String title;

  /// Meta under the title, e.g. "Akinyi · since Tue 24 Nov 07:58".
  final String? subtitle;
  final Widget child;
  final VoidCallback? onBack;
  final String backLabel;

  /// The gate's top bar (Open shift); flows have none.
  final PreferredSizeWidget? appBar;

  static const cardWidth = 480.0;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final back = onBack;
    final card = Container(
      key: const ValueKey('flow.card'),
      padding: const EdgeInsets.all(Space.x24),
      decoration: BoxDecoration(
        color: c.white,
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              key: const ValueKey('flow.title'),
              style: t.pageTitle,
            ),
          ),
          if (subtitle case final s?) ...[
            const SizedBox(height: Space.x4),
            Text(
              s,
              key: const ValueKey('flow.subtitle'),
              style: t.meta.copyWith(color: c.muted),
            ),
          ],
          const SizedBox(height: Space.x20),
          child,
        ],
      ),
    );
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): ?back},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: c.surface,
          appBar: appBar,
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.x16,
                    Space.x16,
                    Space.x16,
                    0,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: back == null
                        ? const SizedBox(height: Sizes.target)
                        : AppButton.secondary(
                            key: const ValueKey('flow.back'),
                            label: backLabel,
                            icon: LucideIcons.arrowLeft,
                            onPressed: back,
                          ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      Space.x16,
                      Space.x16,
                      Space.x16,
                      Space.x32,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: cardWidth),
                        child: card,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A butter banner that fades in (150 ms): "Doesn't match. …".
class FlowBanner extends StatelessWidget {
  const FlowBanner(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final m = LodgingMotion.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: m.reduced ? 1 : 0, end: 1),
      duration: m.fade.duration,
      curve: m.fade.curve,
      builder: (_, v, child) => Opacity(opacity: v, child: child),
      child: Note.warning(message),
    );
  }
}

/// The done step's green check circle and its word: "Counted",
/// "Collected", "Shift closed".
class FlowDone extends StatelessWidget {
  const FlowDone(this.word, {super.key});

  final String word;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.greenTint, shape: BoxShape.circle),
          child: Icon(LucideIcons.check, color: c.green, size: 22),
        ),
        const SizedBox(width: Space.x12),
        Expanded(child: Text(word, style: t.sectionTitle)),
      ],
    );
  }
}

/// A Meta line in the card.
class FlowMeta extends StatelessWidget {
  const FlowMeta(this.text, {super.key, this.center = false});

  final String text;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    return Text(
      text,
      textAlign: center ? TextAlign.center : TextAlign.start,
      style: LodgingType.of(context).meta.copyWith(color: c.muted),
    );
  }
}
