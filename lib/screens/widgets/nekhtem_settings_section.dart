import 'package:flutter/material.dart';
import '../../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:quran/quran.dart' as quran;

import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/helpers/tafsir_helper.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/data/models/selected_verse_model.dart';
import 'package:ibad_al_rahmann/features/quran/data/repo/quran_repo.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/audio/reciter_dropdown.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/menus/verse_details_bottom_sheet.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/services/quran_audio_download_service.dart';
import 'package:ibad_al_rahmann/screens/nekhtem_help_screen.dart';
import 'package:ibad_al_rahmann/screens/widgets/overlay_permission_tile.dart';
import 'package:ibad_al_rahmann/services/nekhtem_stats_service.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_dropdown_button.dart';

/// Nekhtem settings section (2026-12-11 redesign).
///
/// The «الحفظ والتسميع» screen was deleted by Yousef's decision:
/// Nekhtem is the ayah overlay only, and everything that used to live
/// on that screen — overlay enable + time window, position pickers,
/// reciter + downloads (bulk download shows its size and asks for
/// confirmation first), reading stats, tafsir book, after-ayah
/// behaviour — lives here in Settings instead. Nothing was dropped.
class NekhtemSettingsSection extends StatefulWidget {
  const NekhtemSettingsSection({super.key});

  @override
  State<NekhtemSettingsSection> createState() => _NekhtemSettingsSectionState();
}

enum _AfterAyah { stop, repeat, next }

class _NekhtemSettingsSectionState extends State<NekhtemSettingsSection> {
  final NekhtemStatsService _statsService = NekhtemStatsService();
  late final VersePlayerCubit _cubit;

  int _surah = 1;
  int _ayah = 1;
  NekhtemStats? _stats;
  bool _loading = true;
  bool _overlayEnabled = false;
  bool _windowEnabled = false;
  int _windowStartMin = 7 * 60;
  int _windowEndMin = 23 * 60;
  String _tafsirBookName = '';
  int _downloadedSurahs = 0;

  bool _bulkDownloading = false;
  bool _bulkCancelled = false;
  int _bulkDone = 0;
  int _bulkTotal = 0;
  bool _estimatingSize = false;

  /// The id the audio download service keys files by: the reciter
  /// model's folder name (the service resolves URLs by `folderName`).
  String get _reciterDownloadId =>
      _cubit.currentReciterModel?.folderName.isNotEmpty == true
      ? _cubit.currentReciterModel!.folderName
      : (_cubit.reciter ?? 'ar.alafasy');

  @override
  void initState() {
    super.initState();
    _cubit = VersePlayerCubit();
    TafsirHelper.loadCachedBooks();
    TafsirHelper.availableBooksRevision.addListener(_onTafsirCatalogChanged);
    _load();
  }

  void _onTafsirCatalogChanged() {
    if (!mounted) return;
    setState(() => _tafsirBookName = _currentTafsirBookName());
  }

  @override
  void dispose() {
    TafsirHelper.availableBooksRevision.removeListener(_onTafsirCatalogChanged);
    _bulkCancelled = true;
    _cubit.close();
    super.dispose();
  }

  Future<void> _load() async {
    final (surah, ayah) = await _statsService.getCurrentPosition();
    final stats = await _statsService.getStats();
    final overlayEnabled = await _statsService.isOverlayEnabled();
    final window = await _statsService.getOverlayWindow();
    int downloaded = 0;
    try {
      downloaded = await QuranAudioDownloadService().downloadedSurahCount(
        _reciterDownloadId,
      );
    } catch (_) {
      downloaded = 0;
    }
    if (!mounted) return;
    setState(() {
      _surah = surah;
      _ayah = ayah;
      _stats = stats;
      _overlayEnabled = overlayEnabled;
      _windowEnabled = window.enabled;
      _windowStartMin = window.startMin;
      _windowEndMin = window.endMin;
      _tafsirBookName = _currentTafsirBookName();
      _downloadedSurahs = downloaded;
      _loading = false;
    });
  }

  String _currentTafsirBookName() {
    final id = TafsirHelper.getSelectedBookId();
    for (final book in TafsirHelper.availableBooks) {
      if (book.id == id) return book.displayName;
    }
    return TafsirHelper.defaultBooks.first.displayName;
  }

  Future<void> _changePosition(int surah, int ayah) async {
    await _statsService.savePosition(surah: surah, ayah: ayah);
    if (!mounted) return;
    setState(() {
      _surah = surah;
      _ayah = ayah;
    });
  }

  String _formatMinutes(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    final period = h < 12 ? 'صباحاً' : 'مساءً';
    final hour12 = h % 12 == 0 ? 12 : h % 12;
    return '$hour12:${m.toString().padLeft(2, '0')} $period';
  }

  Future<void> _pickWindowTime({required bool isStart}) async {
    final current = isStart ? _windowStartMin : _windowEndMin;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked == null || !mounted) return;
    final minutes = picked.hour * 60 + picked.minute;
    setState(() {
      if (isStart) {
        _windowStartMin = minutes;
      } else {
        _windowEndMin = minutes;
      }
    });
    await _statsService.setOverlayWindow(
      enabled: _windowEnabled,
      startMin: _windowStartMin,
      endMin: _windowEndMin,
    );
  }

  /// Bulk download: show the (estimated) size and ask for confirmation
  /// BEFORE starting — Yousef's decision; a whole reciter is hundreds
  /// of MB and must never start silently.
  Future<void> _confirmBulkDownload() async {
    if (_bulkDownloading || _estimatingSize) return;
    setState(() => _estimatingSize = true);
    ({int remaining, int? estimatedBytes}) estimate;
    try {
      estimate = await QuranAudioDownloadService().estimateWholeReciterDownload(
        _reciterDownloadId,
      );
    } catch (_) {
      estimate = (remaining: 114 - _downloadedSurahs, estimatedBytes: null);
    }
    if (!mounted) return;
    setState(() => _estimatingSize = false);
    if (estimate.remaining <= 0) {
      GoldToast.show(context, 'القارئ منزّل كاملاً بالفعل');
      return;
    }
    final sizeText = estimate.estimatedBytes == null
        ? 'الحجم غير معروف بدقة (تعذّر تقديره)'
        : 'الحجم التقريبي: ${_formatBytes(estimate.estimatedBytes!)}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => GoldAlertDialog(
        title: const Text('تحميل القارئ كاملاً'),
        content: Text(
          'سيتم تحميل ${estimate.remaining} سورة متبقية لهذا القارئ.\n'
          '$sizeText\n\n'
          'قد يستهلك ذلك من باقة الإنترنت ومساحة الهاتف. يمكنك إيقاف '
          'التحميل في أي وقت، والسور المنزّلة لن تُحمَّل من جديد.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          MetallicButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(
              foregroundColor: MetallicGold.onGold,
            ),
            child: const Text('بدء التحميل'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _downloadBulk();
  }

  String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} جيجابايت';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} ميجابايت';
  }

  Future<void> _downloadBulk() async {
    if (_bulkDownloading) return;
    setState(() {
      _bulkDownloading = true;
      _bulkCancelled = false;
      _bulkDone = 0;
      _bulkTotal = 114;
    });
    var errored = false;
    try {
      await QuranAudioDownloadService().downloadWholeReciter(
        reciterId: _reciterDownloadId,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _bulkDone = done;
            _bulkTotal = total;
          });
        },
        isCancelled: () async => _bulkCancelled,
      );
    } catch (_) {
      errored = true;
    }
    if (!mounted) return;
    final downloaded = await QuranAudioDownloadService().downloadedSurahCount(
      _reciterDownloadId,
    );
    if (!mounted) return;
    setState(() {
      _bulkDownloading = false;
      _downloadedSurahs = downloaded;
    });
    GoldToast.show(
      context,
      errored
          ? 'تعذّر بدء التحميل — قد يكون هناك تحميل آخر جارٍ'
          : _bulkCancelled
          ? 'تم إيقاف التحميل — $_downloadedSurahs من 114 سورة منزّلة'
          : 'اكتمل تحميل القارئ — $_downloadedSurahs من 114 سورة منزّلة',
      variant: GoldPopupVariant.error,
    );
  }

  void _openTafsir() {
    final verse = VerseModel(
      surahNumber: _surah,
      verseNumber: _ayah,
      verse: quran.getVerse(_surah, _ayah),
      fontFamily: 'UthmanicHafs',
    );
    // The tafsir sheet shows the selected/downloaded book and lets the
    // user switch between downloaded books (and download more).
    final quranCubit = QuranCubit(QuranRepo(tablet: true));
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => MultiBlocProvider(
        providers: [
          BlocProvider.value(value: _cubit),
          BlocProvider.value(value: quranCubit),
        ],
        child: VerseDetailsBottomSheet(currentVerse: verse),
      ),
    ).whenComplete(() async {
      quranCubit.close();
      // The book may have changed inside the sheet: refresh the name
      // and the overlay's tafsir text for the current position.
      if (!mounted) return;
      setState(() => _tafsirBookName = _currentTafsirBookName());
      await _statsService.savePosition(surah: _surah, ayah: _ayah);
    });
  }

  _AfterAyah get _afterAyah {
    if (_cubit.isLooping) return _AfterAyah.repeat;
    if (_cubit.autoPlayNext) return _AfterAyah.next;
    return _AfterAyah.stop;
  }

  void _setAfterAyah(_AfterAyah value) {
    // stop (default) = play once and stop, like original Nekhtem.
    // repeat / next happen ONLY when the user explicitly picks them.
    if (value == _AfterAyah.repeat) {
      if (!_cubit.isLooping) _cubit.toggleLoop();
      if (_cubit.autoPlayNext) _cubit.toggleAutoPlayNext();
    } else if (value == _AfterAyah.next) {
      if (_cubit.isLooping) _cubit.toggleLoop();
      if (!_cubit.autoPlayNext) _cubit.toggleAutoPlayNext();
    } else {
      if (_cubit.isLooping) _cubit.toggleLoop();
      if (_cubit.autoPlayNext) _cubit.toggleAutoPlayNext();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildOverlayCard(),
        SizedBox(height: 12.h),
        _buildPickersCard(),
        SizedBox(height: 12.h),
        _buildReciterCard(),
        SizedBox(height: 12.h),
        _buildStatsSection(),
        SizedBox(height: 12.h),
        _buildBehaviourCard(),
      ],
    );
  }

  Widget _sectionTitle(String title, IconData icon) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Row(
        children: [
          Icon(icon, color: context.goldText, size: 20.sp),
          SizedBox(width: 6.w),
          Text(
            title,
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: 17.sp,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _goldCard({required Widget child}) {
    return GoldCard(
      padding: EdgeInsets.all(16.w),
      borderRadius: BorderRadius.circular(20.r),
      child: child,
    );
  }

  Widget _buildOverlayCard() {
    return _goldCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionTitle('آية عند فتح القفل', Icons.lock_open_rounded),
          MetallicSwitchListTile(
            tileColor: AppTokens.transparent,
            title: const Text('إظهار آية عند فتح القفل'),
            subtitle: const Text(
              'مستطيل في منتصف الشاشة فيه آية من وردك — لا يوقظ الشاشة '
              'أبداً، واللمس خارجه يعدي للتطبيقات اللي تحته. '
              '(اختياري، مغلقة افتراضياً)',
            ),
            value: _overlayEnabled,
            onChanged: (value) async {
              await _statsService.setOverlayEnabled(value);
              if (!mounted) return;
              setState(() => _overlayEnabled = value);
            },
          ),
          const OverlayPermissionTile(),
          MetallicSwitchListTile(
            tileColor: AppTokens.transparent,
            title: const Text('نافذة زمنية'),
            subtitle: Text(
              _windowEnabled
                  ? 'الآية تظهر فقط من ${_formatMinutes(_windowStartMin)} '
                        'إلى ${_formatMinutes(_windowEndMin)}'
                  : 'مغلقة: الآية تظهر في أي وقت. فعّلها لتحديد ساعات معينة.',
            ),
            value: _windowEnabled,
            onChanged: (value) async {
              setState(() => _windowEnabled = value);
              await _statsService.setOverlayWindow(
                enabled: value,
                startMin: _windowStartMin,
                endMin: _windowEndMin,
              );
            },
          ),
          if (_windowEnabled)
            Row(
              children: [
                Expanded(
                  child: MetallicOutlinedButton.icon(
                    onPressed: () => _pickWindowTime(isStart: true),
                    icon: const Icon(Icons.schedule_rounded),
                    label: Text('من ${_formatMinutes(_windowStartMin)}'),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: MetallicOutlinedButton.icon(
                    onPressed: () => _pickWindowTime(isStart: false),
                    icon: const Icon(Icons.schedule_rounded),
                    label: Text('إلى ${_formatMinutes(_windowEndMin)}'),
                  ),
                ),
              ],
            ),
          SizedBox(height: 8.h),
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const NekhtemHelpScreen()),
            ),
            icon: const Icon(Icons.help_outline_rounded),
            label: const Text('مساعدة وأسئلة شائعة عن آية عند فتح القفل'),
          ),
        ],
      ),
    );
  }

  Widget _buildPickersCard() {
    final ayahCount = quran.getVerseCount(_surah);
    return _goldCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionTitle('موضع الآية الحالية', Icons.menu_book_rounded),
          Text(
            'الآية اللي هتظهر لك عند فتح القفل: سورة '
            '${quran.getSurahNameArabic(_surah)} — الآية $_ayah',
            style: TextStyle(
              fontSize: 13.sp,
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldCream
                  : AppTokens.goldOnLight),
            ),
          ),
          SizedBox(height: 10.h),
          GoldCard(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
            borderRadius: BorderRadius.circular(12.r),
            child: GoldDropdownButton<int>(
              alignment: AlignmentDirectional.center,
              value: _surah,
              decoration: const InputDecoration(
                labelText: 'السورة',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
              items: List.generate(114, (i) => i + 1)
                  .map(
                    (n) => DropdownMenuItem(
                      value: n,
                      child: Text(
                        '${quran.getSurahNameArabic(n)} ($n)',
                        textDirection: TextDirection.rtl,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value == null) return;
                _changePosition(value, 1);
              },
            ),
          ),
          SizedBox(height: 10.h),
          GoldCard(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
            borderRadius: BorderRadius.circular(12.r),
            child: GoldDropdownButton<int>(
              alignment: AlignmentDirectional.center,
              value: _ayah,
              decoration: const InputDecoration(
                labelText: 'الآية',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
              items: List.generate(ayahCount, (i) => i + 1)
                  .map(
                    (n) => DropdownMenuItem(value: n, child: Text('الآية $n')),
                  )
                  .toList(),
              onChanged: (value) {
                if (value == null) return;
                _changePosition(_surah, value);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReciterCard() {
    final downloadService = QuranAudioDownloadService();
    return _goldCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionTitle('القارئ والتحميل', Icons.record_voice_over_rounded),
          GoldCard(
            borderRadius: BorderRadius.circular(16.r),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
              decoration: BoxDecoration(
                gradient: AppColors.goldGradient,
                borderRadius: BorderRadius.circular(16.r),
              ),
              child: ReciterDropdown(cubit: _cubit),
            ),
          ),
          SizedBox(height: 10.h),
          AnimatedBuilder(
            animation: downloadService,
            builder: (context, child) {
              final state = downloadService.getState(
                _reciterDownloadId,
                _surah,
              );
              final progress = downloadService.getProgress(
                _reciterDownloadId,
                _surah,
              );
              if (state == AudioDownloadState.downloaded) {
                return MetallicOutlinedButton.icon(
                  onPressed: () =>
                      downloadService.deleteSurah(_reciterDownloadId, _surah),
                  icon: const Icon(Icons.check_circle_rounded),
                  label: Text(
                    'سورة ${quran.getSurahNameArabic(_surah)} منزّلة — حذف؟',
                  ),
                );
              }
              if (state == AudioDownloadState.downloading) {
                return Column(
                  children: [
                    LinearProgressIndicator(
                      value: progress > 0 ? progress : null,
                      color: context.goldText,
                    ),
                    SizedBox(height: 6.h),
                    const Text('جارٍ تحميل السورة…'),
                  ],
                );
              }
              return MetallicOutlinedButton.icon(
                onPressed: () =>
                    downloadService.downloadSurah(_reciterDownloadId, _surah),
                icon: const Icon(Icons.download_rounded),
                label: Text('تحميل سورة ${quran.getSurahNameArabic(_surah)}'),
              );
            },
          ),
          SizedBox(height: 10.h),
          if (_bulkDownloading) ...[
            LinearProgressIndicator(
              value: _bulkTotal > 0 ? _bulkDone / _bulkTotal : null,
              color: context.goldText,
            ),
            SizedBox(height: 6.h),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('جارٍ تحميل القارئ كاملاً… $_bulkDone/$_bulkTotal'),
                TextButton(
                  onPressed: () => setState(() => _bulkCancelled = true),
                  child: const Text('إلغاء'),
                ),
              ],
            ),
            SizedBox(height: 6.h),
          ],
          MetallicButton.icon(
            onPressed: (_bulkDownloading || _estimatingSize)
                ? null
                : _confirmBulkDownload,
            icon: _estimatingSize
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: MetallicGold.onGold,
                    ),
                  )
                : const Icon(Icons.download_for_offline_rounded),
            label: Text(
              _estimatingSize
                  ? 'جارٍ حساب حجم التحميل…'
                  : 'تحميل القارئ كاملاً',
            ),
            style: ElevatedButton.styleFrom(
              foregroundColor: MetallicGold.onGold,
            ),
          ),
          SizedBox(height: 6.h),
          Text(
            '$_downloadedSurahs/114 سورة منزّلة لهذا القارئ',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.sp,
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldCream
                  : AppTokens.goldOnLight),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsSection() {
    final stats = _stats;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle('إحصائيات القراءة', Icons.insights_rounded),
        if (stats == null)
          const Center(child: CircularProgressIndicator())
        else ...[
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10.w,
            mainAxisSpacing: 10.h,
            childAspectRatio: 2.2,
            children: [
              _statCard('اليوم', stats.todayAyahs, 'آية'),
              _statCard('هذا الأسبوع', stats.weekAyahs, 'آية'),
              _statCard('هذا الشهر', stats.monthAyahs, 'آية'),
              _statCard('منذ البداية', stats.totalAyahs, 'آية'),
            ],
          ),
          SizedBox(height: 10.h),
          _goldCard(
            child: Row(
              children: [
                Icon(Icons.text_fields_rounded, color: context.goldText),
                SizedBox(width: 10.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'عدد الحروف المقروءة',
                        style: TextStyle(
                          fontFamily: AppConsts.expoArabic,
                          fontSize: 15.sp,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'اليوم: ${stats.todayLetters} حرف • منذ البداية: ${stats.totalLetters} حرف',
                        style: TextStyle(fontSize: 13.sp),
                      ),
                      Text(
                        'تُحسب الحروف العربية فقط (أ ب ت … ي)، من غير تشكيل أو مسافات.',
                        style: TextStyle(
                          fontSize: 12.sp,
                          color:
                              (Theme.of(context).brightness == Brightness.dark
                              ? AppTokens.goldCream
                              : AppTokens.goldOnLight),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 10.h),
          _goldCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'تقدّم الختمة',
                      style: TextStyle(
                        fontFamily: AppConsts.expoArabic,
                        fontSize: 15.sp,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${stats.khatmaCurrent} من 6,236 آية',
                      style: TextStyle(
                        fontSize: 14.sp,
                        color: context.goldText,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8.h),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8.r),
                  child: LinearProgressIndicator(
                    value: stats.khatmaCurrent / stats.khatmaTotal,
                    minHeight: 12.h,
                    backgroundColor: AppColors.primaryGold.withValues(
                      alpha: 0.2,
                    ),
                    color: AppColors.primaryGold,
                  ),
                ),
                SizedBox(height: 6.h),
                Text(
                  '${stats.khatmaPercent.toStringAsFixed(1)}%${stats.completedKhatmas > 0 ? ' • ختمات مكتملة: ${stats.completedKhatmas}' : ''}',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.sp),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _statCard(String label, int value, String unit) {
    return _goldCard(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$value',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: 24.sp,
              fontWeight: FontWeight.bold,
              color: context.goldText,
            ),
          ),
          Text(
            '$label • $unit',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.sp),
          ),
        ],
      ),
    );
  }

  Widget _buildBehaviourCard() {
    return _goldCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionTitle('التفسير والتشغيل', Icons.settings_rounded),
          ListTile(
            tileColor: AppTokens.transparent,
            leading: const Icon(Icons.help_outline_rounded),
            title: const Text('التفسير في النافذة'),
            subtitle: Text(
              'مخفي، ويظهر عند الضغط على علامة الاستفهام — الكتاب الحالي: $_tafsirBookName',
            ),
          ),
          MetallicOutlinedButton.icon(
            onPressed: _openTafsir,
            icon: const Icon(Icons.menu_book_rounded),
            label: const Text('تفسير الآية الحالية والتبديل بين الكتب'),
          ),
          SizedBox(height: 12.h),
          Text(
            'بعد انتهاء الآية:',
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: 15.sp,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 6.h),
          MetallicSegmentedButton<_AfterAyah>(
            segments: const [
              ButtonSegment(
                value: _AfterAyah.stop,
                icon: Icon(Icons.stop_rounded),
                label: Text('إيقاف'),
              ),
              ButtonSegment(
                value: _AfterAyah.repeat,
                icon: Icon(Icons.repeat_rounded),
                label: Text('تكرار'),
              ),
              ButtonSegment(
                value: _AfterAyah.next,
                icon: Icon(Icons.skip_next_rounded),
                label: Text('التالية'),
              ),
            ],
            selected: {_afterAyah},
            onSelectionChanged: (selected) => _setAfterAyah(selected.first),
          ),
          SizedBox(height: 6.h),
          Text(
            'الافتراضي: التشغيل مرة واحدة ويقف. التكرار أو الانتقال '
            'للتالية لا يحدثان إلا لو اخترتهما بنفسك هنا.',
            style: TextStyle(
              fontSize: 12,
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldCream
                  : AppTokens.goldOnLight),
            ),
          ),
          SizedBox(height: 8.h),
          Text(
            'الرواية: حفص عن عاصم (المصحف الحالي). روايات أخرى تعني مصحفاً آخر كاملاً — ليست إعداداً بسيطاً.',
            style: TextStyle(
              fontSize: 12,
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldCream
                  : AppTokens.goldOnLight),
            ),
          ),
        ],
      ),
    );
  }
}
