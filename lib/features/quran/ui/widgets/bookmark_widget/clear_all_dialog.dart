import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/mushaf_widgets.dart';

class ClearAllDialog extends StatelessWidget {
  final VoidCallback onConfirm;

  /// Current Mushaf paper colour (captured before opening the dialog).
  final Color? paperColor;

  const ClearAllDialog({super.key, required this.onConfirm, this.paperColor});

  @override
  Widget build(BuildContext context) {
    final onPaper = QuranColors.onPaper(paperColor);
    return AlertDialog(
      backgroundColor: QuranColors.paperSurface(paperColor),
      surfaceTintColor: Colors.transparent,
      title: Text('Clear All Bookmarks', style: TextStyle(color: onPaper)),
      content: Text(
        'Are you sure you want to remove all bookmarked verses? This action cannot be undone.',
        style: TextStyle(color: onPaper),
      ),
      actions: [
        MushafSecondaryButton(
          label: 'Cancel',
          paperColor: paperColor,
          onPressed: () => Navigator.pop(context),
        ),
        MushafSecondaryButton(
          label: 'Clear All',
          paperColor: paperColor,
          foregroundColor: Colors.red,
          onPressed: () {
            onConfirm();
            Navigator.pop(context);
          },
        ),
      ],
    );
  }
}
