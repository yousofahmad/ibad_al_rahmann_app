import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/core/theme/app_themes.dart';
import 'package:ibad_al_rahmann/core/helpers/mushaf_pagination.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/core/mushaf_tashkeel_spans.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/ui/quran_screen.dart';
import 'package:ibad_al_rahmann/models/mistake_model.dart';
import 'package:ibad_al_rahmann/screens/mushaf_modes_screen.dart';
import 'package:ibad_al_rahmann/screens/widgets/mistakes_share_actions.dart';
import 'package:ibad_al_rahmann/services/mushaf_mistake_service.dart';
import 'package:quran/quran.dart' as quran;
import 'package:ibad_al_rahmann/core/widgets/gold_dropdown_button.dart';

/// قائمة أخطاء المصحف الشخصي.
///
/// فلاتر: السورة / التاريخ / نوع الخطأ / السياق / الطالب (في وضع المعلم).
/// كل صف: الكلمة + السورة والآية + النوع + أول سطر من الملاحظة + التاريخ.
/// الضغط على الصف يفتح صفحة المصحف على الكلمة (تظهر بالتلوين الأحمر).
/// زر "اسمع الآية" يشغّل الآية بالقارئ المختار عبر مشغّل الآيات الموجود.
/// زر "اسمع الكلمة" يظهر فقط عندما يكون للقارئ الحالي توقيتات كلمة-بكلمة.
class MistakesListScreen extends StatefulWidget {
  const MistakesListScreen({super.key});

  @override
  State<MistakesListScreen> createState() => _MistakesListScreenState();
}

enum _DateRange { all, today, week, month }

class _MistakesListScreenState extends State<MistakesListScreen> {
  late final VersePlayerCubit _playerCubit;
  VoidCallback? _mistakesListener;
  bool _ready = false;

  int? _surahFilter;
  MistakeType? _typeFilter;
  MistakeContext? _contextFilter;
  _DateRange _dateFilter = _DateRange.all;
  // 'all' | 'general' | studentId — يظهر فقط في وضع المعلم.
  String _studentFilter = 'all';

  @override
  void initState() {
    super.initState();
    _playerCubit = VersePlayerCubit();
    _ensureReady();
  }

  Future<void> _ensureReady() async {
    try {
      if (!MushafMistakeService.isInitialized) {
        await MushafMistakeService.init();
      }
    } catch (_) {
      // تبقى الشاشة على حالة التحميل مع رسالة بدل الانهيار.
      return;
    }
    if (!mounted) return;
    _mistakesListener = () {
      if (mounted) setState(() {});
    };
    MushafMistakeService.listenable().addListener(_mistakesListener!);
    setState(() => _ready = true);
  }

  @override
  void dispose() {
    final listener = _mistakesListener;
    if (listener != null && MushafMistakeService.isInitialized) {
      MushafMistakeService.listenable().removeListener(listener);
    }
    _playerCubit.close();
    super.dispose();
  }

  List<MistakeModel> get _filteredMistakes {
    var list = MushafMistakeService.getMistakesForEnabledScopes();
    if (_surahFilter != null) {
      list = list.where((m) => m.surah == _surahFilter).toList();
    }
    if (_typeFilter != null) {
      list = list.where((m) => m.mistakeType == _typeFilter).toList();
    }
    if (_contextFilter != null) {
      list = list.where((m) => m.context == _contextFilter).toList();
    }
    if (MushafMistakeService.isTeacherMode && _studentFilter != 'all') {
      if (_studentFilter == 'general') {
        list = list.where((m) => m.scope != MistakeScope.teacher).toList();
      } else {
        list = list
            .where(
              (m) =>
                  m.scope == MistakeScope.teacher &&
                  m.studentId == _studentFilter,
            )
            .toList();
      }
    }
    final now = DateTime.now();
    switch (_dateFilter) {
      case _DateRange.all:
        break;
      case _DateRange.today:
        final start = DateTime(now.year, now.month, now.day);
        list = list.where((m) => !m.createdAt.isBefore(start)).toList();
        break;
      case _DateRange.week:
        final start = now.subtract(const Duration(days: 7));
        list = list.where((m) => !m.createdAt.isBefore(start)).toList();
        break;
      case _DateRange.month:
        final start = now.subtract(const Duration(days: 30));
        list = list.where((m) => !m.createdAt.isBefore(start)).toList();
        break;
    }
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  String _wordDisplay(MistakeModel m) {
    if (m.wordTextUnicode.isNotEmpty) return m.wordTextUnicode;
    // الآيات الست الاستثنائية (التقسيم غير موثوق فيها): نعرض رقم الكلمة
    // بدل كلمة يونيكود قد تكون بإزاحة موضع واحد.
    return 'الكلمة رقم ${m.wordPosition}';
  }

  /// الكلمة مع تلوين الجزء المخطئ فقط بالأحمر (الحرف أو تشكيله) إن
  /// كان محددًا؛ وإلا الكلمة كلها حمراء كما كانت.
  Widget _wordDisplayWidget(MistakeModel m) {
    const style = TextStyle(
      fontFamily: 'cairo',
      fontSize: 20,
      fontWeight: FontWeight.bold,
    );
    final word = m.wordTextUnicode;
    if (word.isEmpty || !mistakeColorsTextOnly(m, splitWordGraphemes(word))) {
      return Text(
        _wordDisplay(m),
        style: style.copyWith(color: AppTokens.redBright),
      );
    }
    return Text.rich(
      TextSpan(style: style, children: buildMistakeSpans(word, [m])),
    );
  }

  String _dateDisplay(DateTime d) => '${d.day}/${d.month}/${d.year}';

  String _studentName(MistakeModel m) {
    if (m.scope != MistakeScope.teacher) return '';
    final students = MushafMistakeService.getStudents();
    for (final s in students) {
      if (s.id == m.studentId) return s.name;
    }
    return 'طالب';
  }

  void _openInMushaf(MistakeModel m) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => QuranScreen(
          // QuranScreen.initialPage is a ZERO-based page index (the
          // PageController convention; last_quran_page stores the same),
          // while pageForAyah returns the 1-based page NUMBER. Passing
          // the number unadjusted opened the NEXT page (2026-12-14).
          initialPage: MushafPagination.pageForAyah(m.surah, m.ayah) - 1,
        ),
      ),
    );
  }

  void _playAyah(MistakeModel m) {
    _playerCubit.setVerse(
      surahNumber: m.surah,
      verseNumber: m.ayah,
      fontFamily: 'UthmanicHafs',
      verse:
          '${quran.getVerse(m.surah, m.ayah)} ${quran.getVerseEndSymbol(m.ayah)}',
    );
    _playerCubit.initVerse(autoPlay: true);
  }

  void _playWord(MistakeModel m) {
    // NOTE (audio agent): يُضاف في VersePlayerCubit — إن ظهر خطأ تحليل
    // هنا فهو متوقَّع ويُحل عند الدمج، ولا نضع بديلًا وهميًا.
    _playerCubit.playSingleWord(
      surah: m.surah,
      ayah: m.ayah,
      wordPosition: m.wordPosition,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return Theme(
        data: AppThemes.mushafThemeFromPrefs(),
        child: Scaffold(
          appBar: AppBar(title: const Text('أخطاء المصحف')),
          body: const Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final mistakes = _filteredMistakes;
    final students = MushafMistakeService.getStudents();
    // خيارات السور من كل الأخطاء (غير المفلترة) حتى لا تختفي سورة
    // من القائمة المنسدلة بمجرد اختيار سورة أخرى.
    final allSurahs =
        MushafMistakeService.getMistakesForEnabledScopes()
            .map((m) => m.surah)
            .toSet()
            .toList()
          ..sort();
    final topType = MushafMistakeService.mostFrequentType(mistakes);
    final topSurah = MushafMistakeService.surahWithMostMistakes(mistakes);
    final topSurahCount = topSurah == null
        ? 0
        : mistakes.where((m) => m.surah == topSurah).length;
    final topTypeCount = topType == null
        ? 0
        : mistakes.where((m) => m.mistakeType == topType).length;

    return Theme(
      data: AppThemes.mushafThemeFromPrefs(),
      child: Scaffold(
        appBar: AppBar(
          title: const Text(
            'أخطاء المصحف',
            style: TextStyle(fontFamily: 'cairo', fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              tooltip: 'مشاركة ملف الأخطاء',
              icon: const Icon(Icons.share_rounded),
              onPressed: () => shareMistakesFile(context),
            ),
            IconButton(
              tooltip: 'استيراد ملف أخطاء',
              icon: const Icon(Icons.file_download_rounded),
              onPressed: () => importMistakesFile(context),
            ),
            IconButton(
              tooltip: 'أوضاع المصحف الشخصي',
              icon: const Icon(Icons.tune_rounded),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const MushafModesScreen()),
                );
              },
            ),
          ],
        ),
        body: Column(
          children: [
            _buildStatsHeader(
              total: mistakes.length,
              topType: topType,
              topTypeCount: topTypeCount,
              topSurah: topSurah,
              topSurahCount: topSurahCount,
            ),
            _buildFilters(allSurahs, students),
            Expanded(
              child: mistakes.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'لا توجد أخطاء مطابقة للفلاتر.\nاضغط مطوّلًا على أي كلمة في المصحف ثم "علّم خطأ".',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontFamily: 'cairo', fontSize: 15),
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: mistakes.length,
                      itemBuilder: (context, index) {
                        return _buildRow(mistakes[index]);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatsHeader({
    required int total,
    required MistakeType? topType,
    required int topTypeCount,
    required int? topSurah,
    required int topSurahCount,
  }) {
    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _statItem('العدد الكلي', '$total'),
            _statItem(
              'أكثر نوع',
              topType == null ? '—' : '${topType.label} ($topTypeCount)',
            ),
            _statItem(
              'أكثر سورة',
              topSurah == null
                  ? '—'
                  : '${quran.getSurahNameArabic(topSurah)} ($topSurahCount)',
            ),
          ],
        ),
      ),
    );
  }

  Widget _statItem(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'cairo',
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontFamily: 'cairo', fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildFilters(List<int> surahs, List<MushafStudent> students) {
    final showStudentFilter = MushafMistakeService.isTeacherMode;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          _dropdown<int?>(
            label: 'السورة',
            value: _surahFilter,
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('كل السور', style: TextStyle(fontFamily: 'cairo')),
              ),
              for (final s in surahs)
                DropdownMenuItem<int?>(
                  value: s,
                  child: Text(
                    quran.getSurahNameArabic(s),
                    style: const TextStyle(fontFamily: 'cairo'),
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _surahFilter = v),
          ),
          const SizedBox(width: 8),
          _dropdown<MistakeType?>(
            label: 'النوع',
            value: _typeFilter,
            items: [
              const DropdownMenuItem<MistakeType?>(
                value: null,
                child: Text(
                  'كل الأنواع',
                  style: TextStyle(fontFamily: 'cairo'),
                ),
              ),
              for (final t in MistakeType.values)
                DropdownMenuItem<MistakeType?>(
                  value: t,
                  child: Text(
                    t.label,
                    style: const TextStyle(fontFamily: 'cairo'),
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _typeFilter = v),
          ),
          const SizedBox(width: 8),
          _dropdown<MistakeContext?>(
            label: 'السياق',
            value: _contextFilter,
            items: [
              const DropdownMenuItem<MistakeContext?>(
                value: null,
                child: Text(
                  'كل السياقات',
                  style: TextStyle(fontFamily: 'cairo'),
                ),
              ),
              for (final c in MistakeContext.values)
                DropdownMenuItem<MistakeContext?>(
                  value: c,
                  child: Text(
                    c.label,
                    style: const TextStyle(fontFamily: 'cairo'),
                  ),
                ),
            ],
            onChanged: (v) => setState(() => _contextFilter = v),
          ),
          const SizedBox(width: 8),
          _dropdown<_DateRange>(
            label: 'التاريخ',
            value: _dateFilter,
            items: const [
              DropdownMenuItem(
                value: _DateRange.all,
                child: Text(
                  'كل الأوقات',
                  style: TextStyle(fontFamily: 'cairo'),
                ),
              ),
              DropdownMenuItem(
                value: _DateRange.today,
                child: Text('اليوم', style: TextStyle(fontFamily: 'cairo')),
              ),
              DropdownMenuItem(
                value: _DateRange.week,
                child: Text(
                  'آخر 7 أيام',
                  style: TextStyle(fontFamily: 'cairo'),
                ),
              ),
              DropdownMenuItem(
                value: _DateRange.month,
                child: Text(
                  'آخر 30 يومًا',
                  style: TextStyle(fontFamily: 'cairo'),
                ),
              ),
            ],
            onChanged: (v) => setState(() => _dateFilter = v ?? _DateRange.all),
          ),
          if (showStudentFilter) ...[
            const SizedBox(width: 8),
            _dropdown<String>(
              label: 'الطالب',
              value: _studentFilter,
              items: [
                const DropdownMenuItem(
                  value: 'all',
                  child: Text(
                    'كل الطلاب',
                    style: TextStyle(fontFamily: 'cairo'),
                  ),
                ),
                const DropdownMenuItem(
                  value: 'general',
                  child: Text(
                    'عام (بدون طالب)',
                    style: TextStyle(fontFamily: 'cairo'),
                  ),
                ),
                for (final s in students)
                  DropdownMenuItem(
                    value: s.id,
                    child: Text(
                      s.name,
                      style: const TextStyle(fontFamily: 'cairo'),
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _studentFilter = v ?? 'all'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _dropdown<T>({
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontFamily: 'cairo', fontSize: 12)),
        GoldDropdownButton<T>(
          alignment: AlignmentDirectional.center,
          value: value,
          items: items,
          isDense: true,
          underline: Container(height: 1, color: AppColors.primaryGold),
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildRow(MistakeModel m) {
    final firstNoteLine = m.note
        .split('\n')
        .firstWhere((line) => line.trim().isNotEmpty, orElse: () => '');
    final showWordAudio = _playerCubit.currentReciterHasWordTimings;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: InkWell(
        onTap: () => _openInMushaf(m),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: _wordDisplayWidget(m)),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppTokens.redBright.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      m.mistakeType.label,
                      style: TextStyle(
                        fontFamily: 'cairo',
                        color: Theme.of(context).brightness == Brightness.dark
                            ? AppTokens.redAccent
                            : AppTokens.redDeep,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'سورة ${quran.getSurahNameArabic(m.surah)} • آية ${m.ayah}'
                '${m.scope == MistakeScope.teacher ? ' • الطالب: ${_studentName(m)}' : ''}'
                ' • ${m.context.label} • ${_dateDisplay(m.createdAt)}',
                style: const TextStyle(fontFamily: 'cairo', fontSize: 13),
              ),
              if (firstNoteLine.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  firstNoteLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'cairo', fontSize: 13),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _playAyah(m),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text(
                      'اسمع الآية',
                      style: TextStyle(fontFamily: 'cairo'),
                    ),
                  ),
                  if (showWordAudio) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _playWord(m),
                      icon: const Icon(Icons.volume_up_rounded, size: 18),
                      label: const Text(
                        'اسمع الكلمة',
                        style: TextStyle(fontFamily: 'cairo'),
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
