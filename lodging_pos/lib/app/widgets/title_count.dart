import 'package:flutter/material.dart';

import '../theme/theme.dart';

/// A count beside a card or section title that asks for attention: butter with butterText
/// (Cash's "To review", Today's "Needs you"). Butter, not red: waiting is
/// not an error.
class TitleCount extends StatelessWidget {
  const TitleCount(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.x8, vertical: 2),
      decoration: BoxDecoration(
        color: c.butter,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Text('$count', style: t.meta.copyWith(color: c.butterText)),
    );
  }
}
