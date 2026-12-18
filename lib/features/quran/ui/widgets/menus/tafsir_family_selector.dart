import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/helpers/tafsir_catalog.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/mushaf_widgets.dart';

class TafsirFamilySelector extends StatelessWidget {
  const TafsirFamilySelector({
    super.key,
    required this.groups,
    required this.selectedGroupId,
    required this.onChanged,
    this.downloadedStatus = const {},
    this.downloadingStatus = const {},
    this.paperColor,
  });

  final List<TafsirBookGroup> groups;
  final String selectedGroupId;
  final ValueChanged<TafsirBookGroup> onChanged;
  final Map<String, bool> downloadedStatus;
  final Map<String, bool> downloadingStatus;

  /// Current Mushaf paper colour (passed by the verse sheet, which
  /// captured it before opening).
  final Color? paperColor;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const SizedBox.shrink();
    final selected = groups.firstWhere(
      (group) => group.id == selectedGroupId,
      orElse: () => groups.first,
    );
    return InkWell(
      key: const ValueKey('tafsir-family-selector'),
      borderRadius: BorderRadius.circular(12),
      onTap: groups.length < 2 ? null : () => _choose(context),
      child: InputDecorator(
        decoration: InputDecoration(
          filled: true,
          fillColor: QuranColors.paperCard(paperColor),
          labelText: 'التفسير',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          suffixIcon: const Icon(Icons.search_rounded),
        ),
        child: Row(
          children: [
            Icon(
              Icons.menu_book_outlined,
              color: Theme.of(context).primaryColor,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                selected.displayName,
                softWrap: true,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: QuranColors.onPaper(paperColor)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _choose(BuildContext context) async {
    final paper = paperColor ?? mushafPaperColorOf(context);
    final selected = await showModalBottomSheet<TafsirBookGroup>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: QuranColors.paperSurface(paper),
      builder: (_) => _TafsirFamilySheet(
        groups: groups,
        selectedGroupId: selectedGroupId,
        downloadedStatus: downloadedStatus,
        downloadingStatus: downloadingStatus,
        paperColor: paper,
      ),
    );
    if (selected != null) onChanged(selected);
  }
}

class _TafsirFamilySheet extends StatefulWidget {
  const _TafsirFamilySheet({
    required this.groups,
    required this.selectedGroupId,
    required this.downloadedStatus,
    required this.downloadingStatus,
    required this.paperColor,
  });

  final List<TafsirBookGroup> groups;
  final String selectedGroupId;
  final Map<String, bool> downloadedStatus;
  final Map<String, bool> downloadingStatus;
  final Color? paperColor;

  @override
  State<_TafsirFamilySheet> createState() => _TafsirFamilySheetState();
}

class _TafsirFamilySheetState extends State<_TafsirFamilySheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onPaper = QuranColors.onPaper(widget.paperColor);
    final query = _query.trim().toLowerCase();
    final visibleGroups = widget.groups.where((group) {
      return query.isEmpty ||
          group.displayName.toLowerCase().contains(query) ||
          group.name.toLowerCase().contains(query) ||
          group.variants.any(
            (book) =>
                book.displayName.toLowerCase().contains(query) ||
                book.name.toLowerCase().contains(query),
          );
    }).toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.82,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'اختيار التفسير',
                    style: theme.textTheme.titleLarge?.copyWith(color: onPaper),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  autofocus: false,
                  onChanged: (value) => setState(() => _query = value),
                  style: TextStyle(color: onPaper),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: QuranColors.paperCard(widget.paperColor),
                    hintText: 'ابحث عن تفسير',
                    hintStyle: TextStyle(color: onPaper.withValues(alpha: 0.5)),
                    prefixIcon: const Icon(Icons.search_rounded),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    isDense: true,
                  ),
                ),
              ),
              Flexible(
                child: visibleGroups.isEmpty
                    ? Center(
                        child: Text(
                          'لا توجد نتائج مطابقة',
                          style: TextStyle(color: onPaper),
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                        itemCount: visibleGroups.length,
                        itemBuilder: (context, index) {
                          final group = visibleGroups[index];
                          final isDownloaded = group.variants.any(
                            (book) =>
                                widget.downloadedStatus[book.id] ??
                                book.isBuiltIn,
                          );
                          final isDownloading = group.variants.any(
                            (book) => widget.downloadingStatus[book.id] == true,
                          );
                          final isSelected = group.id == widget.selectedGroupId;
                          final languages = group.variants
                              .map((book) => book.languageLabel)
                              .toSet()
                              .join('، ');
                          return ListTile(
                            key: ValueKey('tafsir-family-option-${group.id}'),
                            tileColor: isSelected
                                ? theme.primaryColor.withValues(alpha: 0.10)
                                : null,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            leading: isDownloading
                                ? SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: theme.primaryColor,
                                    ),
                                  )
                                : Icon(
                                    isDownloaded
                                        ? Icons.offline_pin_outlined
                                        : Icons.cloud_download_outlined,
                                    color: theme.primaryColor,
                                  ),
                            title: Text(
                              group.displayName,
                              softWrap: true,
                              style: TextStyle(color: onPaper),
                            ),
                            subtitle: Text(
                              group.variants.length == 1
                                  ? languages
                                  : 'اللغات: $languages',
                              softWrap: true,
                              style: TextStyle(
                                color: onPaper.withValues(alpha: 0.65),
                              ),
                            ),
                            trailing: isSelected
                                ? Icon(
                                    Icons.check_circle,
                                    color: theme.primaryColor,
                                  )
                                : null,
                            onTap: () => Navigator.of(context).pop(group),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
