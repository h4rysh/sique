import 'package:flutter/material.dart';
import 'package:sique/presentation/theme/app_theme.dart';

/// Shared uppercase section header for settings & inset card groups.
class SiqueSectionHeader extends StatelessWidget {
  const SiqueSectionHeader({
    super.key,
    required this.title,
    this.padding = const EdgeInsets.only(left: 16, bottom: 8, top: 2),
  });

  final String title;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Text(
        title.toUpperCase(),
        style: AppTypography.overline.copyWith(color: context.sc.textSecondary),
      ),
    );
  }
}
