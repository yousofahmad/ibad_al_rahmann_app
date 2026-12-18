import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/helpers/alert_helper.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/data/quran_word.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/core/mushaf_tashkeel_spans.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/screens/mistakes_list_screen.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:quran/quran.dart' as quran;

import '../../../../../screens/share_setup_screen.dart';

import 'package:ibad_al_rahmann/features/quran/ui/quran_colors.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/mushaf_widgets.dart';

import './verse_details_bottom_sheet.dart';
import '../audio/reciter_dropdown.dart';

class VerseBottomSheet extends StatefulWidget {
  final bool? isDarkOverride;
  final int pageNumber;

  /// الكلمة التي ضُغط عليها مطوّلًا — تُمرَّر من راسم الصفحة.
  /// عندما تكون null (مداخل قديمة لا تمرّر الكلمة) يُخفى زر "علّم خطأ".
  final QuranWord? word;

  /// السياق الافتراضي في شيت التعليم (حسب الشاشة التي جاء منها الضغط).
  final MistakeContext defaultMistakeContext;

  const VerseBottomSheet({
    super.key,
    this.isDarkOverride,
    required this.pageNumber,
    this.word,
    this.defaultMistakeContext = MistakeContext.reading,
  });

  @override
  State<VerseBottomSheet> createState() => _VerseBottomSheetState();
}

class _VerseBottomSheetState extends State<VerseBottomSheet> {
  bool _isOpeningShare = false;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<VersePlayerCubit>();
    final bool isDark =
        widget.isDarkOverride ??
        (Theme.of(context).brightness == Brightness.dark);

    // Background color: strictly use the solid primary color
    final Color bgColor = Theme.of(context).primaryColor;
    final Color onBar = QuranColors.onAccent(bgColor);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 10,
            spreadRadius: 2,
          ),
        ],
        border: Border.all(color: onBar.withValues(alpha: 0.2), width: 0.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              BlocBuilder<VersePlayerCubit, VersePlayerState>(
                builder: (context, state) {
                  final isBookmarked = cubit.isCurrentVerseBookmarked();
                  return IconButton(
                    iconSize: 40.w,
                    onPressed: _isOpeningShare
                        ? null
                        : () async {
                            final navigator = Navigator.of(context);
                            if (isBookmarked) {
                              await cubit.toggleBookmark();
                              if (context.mounted) {
                                AlertHelper.showSuccessAlert(
                                  context,
                                  message: 'تم حذف الآية من المحفوظات',
                                );
                                navigator.pop();
                              }
                            } else {
                              final label = await _showNamingDialog(context);
                              if (label != null) {
                                final wasAdded = await cubit.toggleBookmark(
                                  label: label.isEmpty ? null : label,
                                );
                                if (context.mounted && wasAdded) {
                                  AlertHelper.showSuccessAlert(
                                    context,
                                    message: 'تم حفظ الآية بنجاح',
                                  );
                                  navigator.pop();
                                }
                              }
                            }
                          },
                    icon: Icon(
                      isBookmarked
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_add_rounded,
                      color: onBar,
                    ),
                  );
                },
              ),
              IconButton(
                iconSize: 32.w,
                onPressed: _isOpeningShare
                    ? null
                    : () async {
                        final currentVerse = cubit.currnetVerse;
                        if (currentVerse == null) return;

                        setState(() => _isOpeningShare = true);

                        // Close the bottom sheet first
                        Navigator.of(context).pop();

                        // Show the advanced share screen
                        ShareSetupScreen.show(
                          context,
                          surahNumber: currentVerse.surahNumber,
                          initialVerse: currentVerse.verseNumber,
                        );
                      },
                icon: _isOpeningShare
                    ? SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: onBar,
                        ),
                      )
                    : Icon(Icons.share_rounded, color: onBar),
              ),
              IconButton(
                iconSize: 32.w,
                onPressed: _isOpeningShare
                    ? null
                    : () {
                        final currentVerse = cubit.currnetVerse;
                        if (currentVerse == null) return;
                        final text = quran.getVerse(
                          currentVerse.surahNumber,
                          currentVerse.verseNumber,
                          verseEndSymbol: true,
                        );
                        Clipboard.setData(ClipboardData(text: text));
                        AlertHelper.showSuccessAlert(
                          context,
                          message: 'تم نسخ الآية',
                        );
                      },
                icon: Icon(Icons.copy_rounded, color: onBar),
              ),
              IconButton(
                iconSize: 40.w,
                onPressed: _isOpeningShare
                    ? null
                    : () {
                        final currentVerse = cubit.currnetVerse!;

                        showModalBottomSheet(
                          barrierColor: Colors.transparent,
                          context: context,
                          builder: (_) {
                            return BlocProvider.value(
                              value: cubit,
                              child: VerseDetailsBottomSheet(
                                currentVerse: currentVerse,
                                isDarkOverride: isDark,
                              ),
                            );
                          },
                        );
                      },
                icon: Icon(Icons.menu_book_rounded, color: onBar),
              ),
              IconButton(
                iconSize: 34.w,
                tooltip: 'اختيار القارئ والتظليل',
                onPressed: _isOpeningShare
                    ? null
                    : () {
                        ReciterDropdown.showReciterSelectionModal(
                          context,
                          cubit,
                        );
                      },
                icon: Icon(Icons.record_voice_over_rounded, color: onBar),
              ),
              IconButton(
                iconSize: 34.w,
                tooltip: 'تشغيل الصوت',
                onPressed: _isOpeningShare
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        cubit.show();
                        cubit.initVerse(autoPlay: true);
                      },
                icon: Icon(Icons.play_circle_filled_rounded, color: onBar),
              ),
            ],
          ),
          // ── المصحف الشخصي ──────────────────────────────────────────
          // يظهر فقط عندما يكون أي وضع تعليم مفعّلًا؛ وإلا تبقى القائمة
          // كما هي تمامًا بدون أي زر إضافي.
          if (MushafMistakeService.isMarkingEnabled)
            _buildMistakesRow(context, onBar),
        ],
      ),
    );
  }

  /// هل الكلمة الحالية قابلة للتعليم؟ (ليست زخرفة نهاية الآية)
  bool get _isWordMarkable {
    final word = widget.word;
    if (word == null) return false;
    final surah = word.suraNumber;
    final ayah = word.ayahNumber;
    if (surah == null || ayah == null || surah == 0 || ayah == 0) {
      return false;
    }
    return MushafMistakeService.isWordMarkable(
      surah: surah,
      ayah: ayah,
      position: word.position,
    );
  }

  bool get _isWordMarked {
    final word = widget.word;
    if (!_isWordMarkable || !MushafMistakeService.isInitialized) {
      return false;
    }
    return MushafMistakeService.getMistakeForActiveScope(
          word!.suraNumber!,
          word.ayahNumber!,
          word.position!,
        ) !=
        null;
  }

  Widget _buildMistakesRow(BuildContext context, Color onBar) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_isWordMarkable)
            TextButton.icon(
              onPressed: () async {
                final saved = await MistakeEditorSheet.show(
                  context,
                  word: widget.word!,
                  defaultContext: widget.defaultMistakeContext,
                );
                if (saved == true && context.mounted) setState(() {});
              },
              icon: Icon(
                Icons.flag_rounded,
                size: 20,
                color: _isWordMarked ? Colors.redAccent : onBar,
              ),
              label: Text(
                _isWordMarked ? 'الخطأ معلَّم — تعديل' : 'علّم خطأ',
                style: TextStyle(
                  fontFamily: 'cairo',
                  color: onBar,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MistakesListScreen()),
              );
            },
            icon: Icon(Icons.list_alt_rounded, size: 20, color: onBar),
            label: Text(
              'قائمة الأخطاء',
              style: TextStyle(
                fontFamily: 'cairo',
                color: onBar,
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<String?> _showNamingDialog(BuildContext context) async {
    final controller = TextEditingController();
    final paperColor = mushafPaperColorOf(context);
    final onPaper = QuranColors.onPaper(paperColor);
    return showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: QuranColors.paperSurface(paperColor),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'تسمية المحفوظة',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'cairo',
              fontWeight: FontWeight.bold,
              color: onPaper,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'يمكنك كتابة اسم لهذا البوك مارك لسهولة الوصول إليه لاحقاً (مثال: مراجعة، جديد).',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontSize: 13,
                  color: onPaper,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                autofocus: true,
                textAlign: TextAlign.center,
                style: TextStyle(color: onPaper),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: QuranColors.paperCard(paperColor),
                  hintText: 'أدخل الاسم هنا (اختياري)',
                  hintStyle: TextStyle(color: onPaper.withValues(alpha: 0.5)),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            MushafSecondaryButton(
              label: 'إلغاء',
              paperColor: paperColor,
              onPressed: () => Navigator.pop(context),
            ),
            MushafPrimaryButton(
              label: 'حفظ',
              onPressed: () => Navigator.pop(context, controller.text),
            ),
          ],
        );
      },
    );
  }
}

/// شيت تعليم خطأ على كلمة (المصحف الشخصي).
///
/// يُفتح من زر "علّم خطأ" في VerseBottomSheet. يعرض نوع الخطأ (الستة)
/// + اختيار الحرف/التشكيل الذي وقع عليه الخطأ بالضبط (يوسف،
/// 2026-12-14: كل تشكيل لوحده وكل حرف لوحده، ولا يتلوّن إلا هو)
/// + ملاحظة حرة + السياق (تسميع/مراجعة/قراءة). إن كانت الكلمة معلَّمة
/// أصلًا في النطاق الأساسي يعرض قيمها مع زر حذف.
/// يرجع true عند الحفظ أو الحذف، وnull عند الإلغاء.
class MistakeEditorSheet extends StatefulWidget {
  final QuranWord word;
  final MistakeContext defaultContext;

  const MistakeEditorSheet({
    super.key,
    required this.word,
    this.defaultContext = MistakeContext.reading,
    this.paperColor,
  });

  /// Current Mushaf paper colour (captured by [show]).
  final Color? paperColor;

  static Future<bool?> show(
    BuildContext context, {
    required QuranWord word,
    MistakeContext defaultContext = MistakeContext.reading,
  }) {
    final paperColor = mushafPaperColorOf(context);
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MistakeEditorSheet(
        word: word,
        defaultContext: defaultContext,
        paperColor: paperColor,
      ),
    );
  }

  @override
  State<MistakeEditorSheet> createState() => _MistakeEditorSheetState();
}

class _MistakeEditorSheetState extends State<MistakeEditorSheet> {
  late MistakeType _selectedType;
  late MistakeContext _selectedContext;
  late final TextEditingController _noteController;
  MistakeModel? _existing;
  bool _saving = false;

  /// الحرف المختار داخل الكلمة (null = الكلمة كلها) وعلامة التشكيل
  /// المختارة داخل تشكيله (null = كل تشكيل الحرف).
  int? _letterIndex;
  int? _markIndex;

  @override
  void initState() {
    super.initState();
    final word = widget.word;
    if (MushafMistakeService.isInitialized &&
        word.suraNumber != null &&
        word.ayahNumber != null &&
        word.position != null) {
      _existing = MushafMistakeService.getMistakeForActiveScope(
        word.suraNumber!,
        word.ayahNumber!,
        word.position!,
      );
    }
    _selectedType = _existing?.mistakeType ?? MistakeType.tashkeel;
    _selectedContext = _existing?.context ?? widget.defaultContext;
    _noteController = TextEditingController(text: _existing?.note ?? '');
    _letterIndex = _existing?.letterIndex;
    _markIndex = _existing?.markIndex;
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  /// في وضع المعلم لا بد من وجود طالب واحد على الأقل.
  bool get _teacherNeedsStudent =>
      MushafMistakeService.isTeacherMode &&
      MushafMistakeService.getStudents().isEmpty;

  /// الكلمة باليونيكود (null في الآيات الست الاستثنائية — عندها لا
  /// يمكن اختيار حرف بعينه بثقة، فيبقى التعليم على الكلمة كلها).
  String? get _unicodeWord {
    final word = widget.word;
    if (word.suraNumber == null ||
        word.ayahNumber == null ||
        word.position == null) {
      return null;
    }
    final unicode = MushafMistakeService.unicodeWordFor(
      word.suraNumber!,
      word.ayahNumber!,
      word.position!,
    );
    return (unicode == null || unicode.isEmpty) ? null : unicode;
  }

  List<WordGrapheme> get _graphemes {
    final unicode = _unicodeWord;
    return unicode == null ? const [] : splitWordGraphemes(unicode);
  }

  /// اختيار حرف بعينه متاح لكل الأنواع إلا تبديل كلمة (خطأ على
  /// الكلمة كلها بطبيعته).
  bool get _canPickLetter =>
      _selectedType != MistakeType.wordSwap && _graphemes.length > 1;

  String get _wordDisplay {
    final unicode = _unicodeWord;
    if (unicode != null) return unicode;
    return 'الكلمة رقم ${widget.word.position ?? '؟'} من الآية';
  }

  /// معاينة الكلمة كما ستظهر في المصحف اليونيكود: الجزء المختار
  /// فقط أحمر. بدون اختيار حرف: تشكيل = كل التشكيل أحمر، وغيره =
  /// الكلمة كلها حمراء (الخلفية في المصحف).
  Widget _buildWordPreview() {
    const style = TextStyle(
      fontFamily: 'cairo',
      fontSize: 24,
      fontWeight: FontWeight.bold,
    );
    final unicode = _unicodeWord;
    if (unicode == null) {
      return Text(
        _wordDisplay,
        textAlign: TextAlign.center,
        style: style.copyWith(color: Colors.red),
      );
    }
    final preview = MistakeModel(
      surah: widget.word.suraNumber ?? 1,
      ayah: widget.word.ayahNumber ?? 1,
      wordPosition: widget.word.position ?? 1,
      mistakeTypeIndex: _selectedType.index,
      contextIndex: _selectedContext.index,
      scopeIndex: MistakeScope.general.index,
      letterIndex: _canPickLetter ? _letterIndex : null,
      markIndex: _selectedType == MistakeType.tashkeel ? _markIndex : null,
    );
    final graphemes = _graphemes;
    if (!mistakeColorsTextOnly(preview, graphemes)) {
      return Text(
        unicode,
        textAlign: TextAlign.center,
        style: style.copyWith(color: Colors.red),
      );
    }
    return Text.rich(
      TextSpan(style: style, children: buildMistakeSpans(unicode, [preview])),
      textAlign: TextAlign.center,
    );
  }

  /// صف الحروف القابلة للضغط: كل حرف مع تشكيله في زر واحد. الضغط
  /// على الحرف المختار يلغي الاختيار (الكلمة كلها).
  Widget _buildLetterPicker() {
    final graphemes = _graphemes;
    final isTashkeel = _selectedType == MistakeType.tashkeel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isTashkeel
              ? 'اختر الحرف الذي أخطأت في تشكيله (أو اتركه لتشكيل الكلمة كلها)'
              : 'اختر الحرف الذي وقع عليه الخطأ (أو اتركه للكلمة كلها)',
          style: const TextStyle(fontFamily: 'cairo', fontSize: 13),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < graphemes.length; i++)
              ChoiceChip(
                label: Text(
                  graphemeText(graphemes[i]),
                  style: const TextStyle(fontFamily: 'cairo', fontSize: 20),
                ),
                selected: _letterIndex == i,
                selectedColor: Colors.red.shade100,
                backgroundColor: QuranColors.paperCard(widget.paperColor),
                labelStyle: TextStyle(
                  color: QuranColors.onPaper(widget.paperColor),
                ),
                onSelected: (_) => setState(() {
                  if (_letterIndex == i) {
                    _letterIndex = null;
                    _markIndex = null;
                  } else {
                    _letterIndex = i;
                    _markIndex = null;
                  }
                }),
              ),
          ],
        ),
        if (isTashkeel &&
            _letterIndex != null &&
            _letterIndex! < graphemes.length &&
            graphemes[_letterIndex!].marks.where(isTashkeelMark).length >
                1) ...[
          const SizedBox(height: 12),
          const Text(
            'وعلامة التشكيل بعينها إن أردت',
            style: TextStyle(fontFamily: 'cairo', fontSize: 13),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              ChoiceChip(
                label: const Text(
                  'كل تشكيل الحرف',
                  style: TextStyle(fontFamily: 'cairo'),
                ),
                selected: _markIndex == null,
                selectedColor: Colors.red.shade100,
                backgroundColor: QuranColors.paperCard(widget.paperColor),
                labelStyle: TextStyle(
                  color: QuranColors.onPaper(widget.paperColor),
                ),
                onSelected: (_) => setState(() => _markIndex = null),
              ),
              for (var m = 0; m < graphemes[_letterIndex!].marks.length; m++)
                if (isTashkeelMark(graphemes[_letterIndex!].marks[m]))
                  ChoiceChip(
                    // ◌ dotted circle so the mark renders visibly alone.
                    label: Text(
                      '◌${String.fromCharCode(graphemes[_letterIndex!].marks[m])}',
                      style: const TextStyle(fontFamily: 'cairo', fontSize: 20),
                    ),
                    selected: _markIndex == m,
                    selectedColor: Colors.red.shade100,
                    backgroundColor: QuranColors.paperCard(widget.paperColor),
                    labelStyle: TextStyle(
                      color: QuranColors.onPaper(widget.paperColor),
                    ),
                    onSelected: (_) => setState(() => _markIndex = m),
                  ),
            ],
          ),
        ],
      ],
    );
  }

  String get _scopeLabel {
    final scope = MushafMistakeService.activeScope;
    if (scope == MistakeScope.teacher) {
      final student = MushafMistakeService.activeStudent;
      return 'معلم — الطالب: ${student?.name ?? '؟'}';
    }
    return scope.label;
  }

  Future<void> _save() async {
    if (_saving) return;
    final word = widget.word;
    final surah = word.suraNumber;
    final ayah = word.ayahNumber;
    final position = word.position;
    if (surah == null || ayah == null || position == null) return;
    if (!MushafMistakeService.isWordMarkable(
      surah: surah,
      ayah: ayah,
      position: position,
    )) {
      return;
    }
    setState(() => _saving = true);
    try {
      final scope = MushafMistakeService.activeScope;
      final now = DateTime.now();
      final model = MistakeModel(
        surah: surah,
        ayah: ayah,
        wordPosition: position,
        wordId: word.wordId,
        wordText: word.text,
        wordTextUnicode:
            MushafMistakeService.unicodeWordFor(surah, ayah, position) ?? '',
        mistakeTypeIndex: _selectedType.index,
        note: _noteController.text.trim(),
        contextIndex: _selectedContext.index,
        scopeIndex: scope.index,
        studentId: scope == MistakeScope.teacher
            ? MushafMistakeService.activeStudent?.id
            : null,
        createdAt: _existing?.createdAt ?? now,
        updatedAt: now,
        letterIndex: _canPickLetter ? _letterIndex : null,
        markIndex: _selectedType == MistakeType.tashkeel && _letterIndex != null
            ? _markIndex
            : null,
      );
      await MushafMistakeService.saveMistake(model);
      if (mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final existing = _existing;
    if (existing == null || _saving) return;
    setState(() => _saving = true);
    try {
      await MushafMistakeService.deleteMistake(existing);
      if (mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final word = widget.word;
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final paperColor = widget.paperColor;
    final onPaper = QuranColors.onPaper(paperColor);
    final primary = Theme.of(context).primaryColor;
    return Container(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottom),
      decoration: BoxDecoration(
        color: QuranColors.paperSurface(paperColor),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: onPaper),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _existing != null ? 'تعديل الخطأ' : 'علّم خطأ',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 8),
              _buildWordPreview(),
              Text(
                'سورة ${quran.getSurahNameArabic(word.suraNumber ?? 1)} — آية ${word.ayahNumber ?? '؟'} • $_scopeLabel',
                textAlign: TextAlign.center,
                style: const TextStyle(fontFamily: 'cairo', fontSize: 13),
              ),
              const SizedBox(height: 16),
              const Text(
                'نوع الخطأ',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: MistakeType.values.map((type) {
                  final selected = type == _selectedType;
                  return ChoiceChip(
                    label: Text(
                      type.label,
                      style: const TextStyle(fontFamily: 'cairo'),
                    ),
                    selected: selected,
                    selectedColor: Colors.red.shade100,
                    backgroundColor: QuranColors.paperCard(paperColor),
                    labelStyle: TextStyle(color: onPaper),
                    onSelected: (_) => setState(() {
                      _selectedType = type;
                      if (type == MistakeType.wordSwap) {
                        _letterIndex = null;
                        _markIndex = null;
                      }
                      if (type != MistakeType.tashkeel) _markIndex = null;
                    }),
                  );
                }).toList(),
              ),
              if (_canPickLetter) ...[
                const SizedBox(height: 16),
                _buildLetterPicker(),
              ],
              const SizedBox(height: 16),
              const Text(
                'السياق',
                style: TextStyle(
                  fontFamily: 'cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: MistakeContext.values.map((ctx) {
                  final selected = ctx == _selectedContext;
                  return ChoiceChip(
                    label: Text(
                      ctx.label,
                      style: const TextStyle(fontFamily: 'cairo'),
                    ),
                    selected: selected,
                    selectedColor: primary.withValues(alpha: 0.35),
                    backgroundColor: QuranColors.paperCard(paperColor),
                    labelStyle: TextStyle(color: onPaper),
                    onSelected: (_) => setState(() => _selectedContext = ctx),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _noteController,
                maxLines: 3,
                textAlign: TextAlign.right,
                style: TextStyle(color: onPaper),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: QuranColors.paperCard(paperColor),
                  hintText: 'ملاحظة على الخطأ (اختياري)',
                  hintStyle: TextStyle(color: onPaper.withValues(alpha: 0.5)),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              if (_teacherNeedsStudent) ...[
                const SizedBox(height: 12),
                const Text(
                  'وضع المعلم مفعّل ولا يوجد أي طالب — أضف طالبًا أولًا من شاشة أوضاع المصحف الشخصي.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'cairo',
                    color: Colors.red,
                    fontSize: 13,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: MushafPrimaryButton(
                      label: 'حفظ',
                      onPressed: (_saving || _teacherNeedsStudent)
                          ? null
                          : _save,
                      child: _saving
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Theme.of(context).colorScheme.onPrimary,
                              ),
                            )
                          : null,
                    ),
                  ),
                  if (_existing != null) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: MushafSecondaryButton(
                        label: 'حذف الخطأ',
                        paperColor: paperColor,
                        foregroundColor: Colors.red,
                        onPressed: _saving ? null : _delete,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
