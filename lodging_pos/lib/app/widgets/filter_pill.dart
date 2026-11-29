import 'package:flutter/material.dart';

import '../theme/theme.dart';
import 'focus_ring.dart';

/// v2/Filter chip: a 36 px pill with its label and, if given, its count;
/// the selected one marine-tint with a marine border (the bed board's
/// filters, Cash's History).
class FilterPill extends StatelessWidget {
  const FilterPill({
    super.key,
    required this.label,
    this.count,
    required this.selected,
    required this.onTap,
    this.trailing,
  });

  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: count == null ? label : '$label, $count',
      excludeSemantics: true,
      child: FocusRing(
        radius: Radii.pill,
        child: Material(
          color: selected ? c.marineTint : c.white,
          shape: StadiumBorder(
            side: BorderSide(
              color: selected ? c.marine : c.line,
              width: selected ? Sizes.borderStrong : Sizes.borderThin,
            ),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Container(
              height: Sizes.targetCompact,
              padding: const EdgeInsets.symmetric(horizontal: Space.x12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: t.secondary.copyWith(
                      color: selected ? c.marine : c.ink,
                    ),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: Space.x6),
                    Text(
                      '$count',
                      style: t.moneySmall.copyWith(
                        color: selected ? c.marine : c.inkSoft,
                      ),
                    ),
                  ],
                  ?trailing,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
