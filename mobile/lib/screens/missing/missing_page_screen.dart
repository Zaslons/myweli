import 'package:flutter/material.dart';

import '../../core/theme/colors.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/screen_title.dart';

/// « Page introuvable »: a path the app does not have
/// (docs/design/salon-state-and-refusals.md §10.5, decision 316). The website's
/// words (`web/app/not-found.tsx`), and each app's own way out, its router's.
///
/// No button leads here that we know of. A notification written by a server
/// newer than the app does, on a phone that has not updated.
class MissingPageScreen extends StatelessWidget {
  const MissingPageScreen({
    super.key,
    required this.actionText,
    required this.onAction,
  });

  final String actionText;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(title: const ScreenTitle('Page introuvable')),
    body: EmptyState(
      icon: Icons.explore_off_outlined,
      // « (ou plus) » stays in one piece: it broke inside at 390.
      title: 'Cette page n’existe pas (ou\u00A0plus).',
      actionText: actionText,
      onAction: onAction,
    ),
  );
}
