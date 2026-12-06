import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:quran/quran.dart' as quran;

import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/quran/quran_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/bloc/verse_player/verse_player_cubit.dart';
import 'package:ibad_al_rahmann/features/quran/data/models/selected_verse_model.dart';
import 'package:ibad_al_rahmann/features/quran/data/repo/quran_repo.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/audio/reciter_dropdown.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/audio/verse_player.dart';
import 'package:ibad_al_rahmann/features/quran/ui/widgets/menus/verse_details_bottom_sheet.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/services/quran_audio_download_service.dart';
import 'package:ibad_al_rahmann/screens/nekhtem_help_screen.dart';
import 'package:ibad_al_rahmann/screens/widgets/overlay_permission_tile.dart';
import 'package:ibad_al_rahmann/services/nekhtem_stats_service.dart';

/// "الحفظ والتسميع" — the Nekhtem-style Wird section.
///
/// Gold theme ([AppColors.primaryGold]), [Navigator.push] navigation
/// (no GoRouter in this app). Structure:
/// * top "ابدأ من…" card with the last saved position + a big gold play
///   button (plays from that position via the existing verse player);
/// * surah + ayah pickers, reciter picker ([ReciterDropdown]), a
///   per-surah download button and a "تحميل القارئ كاملاً" bulk button;
/// * stats: today / week / month / since-start ayah counts, a letters
///   card and the khatma progress bar (X / 6,236);
/// * a manual "قرأت ✓" button — the ONLY thing that counts an ayah as
///   read (not display, not audio playback, not scrolling);
/// * settings: ayah-overlay opt-in (default off), the
///   SYSTEM_ALERT_WINDOW permission tile, tafsir display, autoplay-next
///   and after-ayah behaviour (stop / repeat / next — all three already
///   supported by [VersePlayerCubit]: loop mode + auto-play-next).
///
/// NOTE (integration): [OverlayPermissionTile] is created by the overlay
/// agent and [QuranAudioDownloadService.downloadWholeReciter] /
/// [QuranAudioDownloadService.downloadedSurahCount] by the audio agent —
/// they do not exist yet in this worktree, so `flutter analyze` flags
/// them until those pieces land. They are used here exactly per the
/// cross-agent contract and are NOT stubbed.
class NekhtemScreen extends StatefulWidget {
  const NekhtemScreen({
    super.key,
    this.initialSurah,
    this.initialAyah,
    this.autoPlay = false,
  });

  /// Open at this ayah instead of the saved position (used by the
  /// `nekhtem_play:` queued payload from the native ayah overlay).
  final int? initialSurah;
  final int? initialAyah;

  /// Play [initialSurah]:[initialAyah] as soon as the screen loads
  /// (used by the `nekhtem_play:` queued payload).
  final bool autoPlay;

  @override
  State<NekhtemScreen> createState() => _NekhtemScreenState();
}

enum _AfterAyah { stop, repeat, next }

class _NekhtemScreenState extends State<NekhtemScreen> {
  final NekhtemStatsService _statsService = NekhtemStatsService();
  late final VersePlayerCubit _cubit;

  int _surah = 1;
  int _ayah = 1;
  NekhtemStats? _stats;
  bool _loading = true;
  bool _overlayEnabled = false;
  bool _showTafsir = false;
  int _downloadedSurahs = 0;

  bool _bulkDownloading = false;
  bool _bulkCancelled = false;
  int _bulkDone = 0;
  int _bulkTotal = 0;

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
    _load();
  }

  @override
  void dispose() {
    _bulkCancelled = true;
    _cubit.close();
    super.dispose();
  }

  Future<void> _load() async {
    int surah;
    int ayah;
    if (widget.initialSurah != null && widget.initialAyah != null) {
      surah = widget.initialSurah!;
      ayah = widget.initialAyah!;
      // Clamp defensively: a stale queued payload must not crash the screen.
      if (surah < 1 || surah > 114) surah = 1;
      final maxAyah = quran.getVerseCount(surah);
      if (ayah < 1 || ayah > maxAyah) ayah = 1;
      await _statsService.savePosition(surah: surah, ayah: ayah);
    } else {
      (surah, ayah) = await _statsService.getCurrentPosition();
    }
    final stats = await _statsService.getStats();
    final overlayEnabled = await _statsService.isOverlayEnabled();
    final showTafsir = await _statsService.isShowTafsir();
    int downloaded = 0;
    try {
      downloaded = await QuranAudioDownloadService()
          .downloadedSurahCount(_reciterDownloadId);
    } catch (_) {
      // Storage unreadable (e.g. no offline dir yet): show 0, not a crash.
      downloaded = 0;
    }
    if (!mounted) return;
    setState(() {
      _surah = surah;
      _ayah = ayah;
      _stats = stats;
      _overlayEnabled = overlayEnabled;
      _showTafsir = showTafsir;
      _downloadedSurahs = downloaded;
      _loading = false;
    });
    if (widget.autoPlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _playFromPosition();
      });
    }
  }

  Future<void> _refreshStats() async {
    final stats = await _statsService.getStats();
    if (!mounted) return;
    setState(() => _stats = stats);
  }

  Future<void> _changePosition(int surah, int ayah) async {
    await _statsService.savePosition(surah: surah, ayah: ayah);
    setState(() {
      _surah = surah;
      _ayah = ayah;
    });
  }

  void _playFromPosition() {
    _cubit.setVerse(
      surahNumber: _surah,
      verseNumber: _ayah,
      fontFamily: 'UthmanicHafs',
      verse: quran.getVerse(_surah, _ayah),
    );
    _cubit.showPlayer();
    _cubit.initVerse(autoPlay: true);
  }

  Future<void> _onReadPressed() async {
    final surah = _surah;
    final ayah = _ayah;
    await _statsService.markAyahRead(surah: surah, ayah: ayah);
    // markAyahRead advances the saved position to the next ayah.
    final (nextSurah, nextAyah) = await _statsService.getCurrentPosition();
    if (!mounted) return;
    setState(() {
      _surah = nextSurah;
      _ayah = nextAyah;
    });
    await _refreshStats();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'تم تسجيل سورة ${quran.getSurahNameArabic(surah)}، آية $ayah كمقروءة ✓',
        ),
        backgroundColor: AppColors.primaryGold,
        duration: const Duration(seconds: 2),
      ),
    );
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
      // E.g. a bulk download started from elsewhere is already running.
      errored = true;
    }
    if (!mounted) return;
    final downloaded = await QuranAudioDownloadService()
        .downloadedSurahCount(_reciterDownloadId);
    if (!mounted) return;
    setState(() {
      _bulkDownloading = false;
      _downloadedSurahs = downloaded;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          errored
              ? 'تعذّر بدء التحميل — قد يكون هناك تحميل آخر جارٍ'
              : _bulkCancelled
              ? 'تم إيقاف التحميل — $_downloadedSurahs من 114 سورة منزّلة'
              : 'اكتمل تحميل القارئ — $_downloadedSurahs من 114 سورة منزّلة',
        ),
        backgroundColor: AppColors.primaryGold,
      ),
    );
  }

  void _openTafsir() {
    final verse = VerseModel(
      surahNumber: _surah,
      verseNumber: _ayah,
      verse: quran.getVerse(_surah, _ayah),
      fontFamily: 'UthmanicHafs',
    );
    // The existing tafsir sheet also reads QuranCubit (paper colour),
    // so it is provided here exactly as QuranScreen builds it.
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
    ).whenComplete(quranCubit.close);
  }

  _AfterAyah get _afterAyah {
    if (_cubit.isLooping) return _AfterAyah.repeat;
    if (_cubit.autoPlayNext) return _AfterAyah.next;
    return _AfterAyah.stop;
  }

  void _setAfterAyah(_AfterAyah value) {
    // stop  = neither loop nor auto-play-next.
    // repeat = player LoopMode.one (cubit's toggleLoop).
    // next  = auto-play-next (cubit's toggleAutoPlayNext).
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
    return BlocProvider.value(
      value: _cubit,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('الحفظ والتسميع'),
          centerTitle: true,
          actions: [
            IconButton(
              icon: const Icon(Icons.help_outline_rounded),
              tooltip: 'مساعدة',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const NekhtemHelpScreen(),
                ),
              ),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: EdgeInsets.all(16.w),
                children: [
                  _buildResumeCard(),
                  SizedBox(height: 12.h),
                  const VersePlayer(),
                  SizedBox(height: 12.h),
                  _buildPickersCard(),
                  SizedBox(height: 12.h),
                  _buildReciterCard(),
                  SizedBox(height: 12.h),
                  _buildStatsSection(),
                  SizedBox(height: 12.h),
                  _buildReadButton(),
                  SizedBox(height: 12.h),
                  _buildSettingsSection(),
                ],
              ),
      ),
    );
  }

  Widget _sectionTitle(String title, IconData icon) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Row(
        children: [
          Icon(icon, color: AppColors.primaryGold, size: 20.sp),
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
    return Container(
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(
          color: AppColors.primaryGold.withValues(alpha: 0.5),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(20),
            blurRadius: 10.r,
            offset: Offset(0, 4.h),
          ),
        ],
      ),
      child: child,
    );
  }

  /// Top card: "ابدأ من…" — last saved position + big gold play button.
  Widget _buildResumeCard() {
    final ayahText = quran.getVerse(_surah, _ayah);
    return _goldCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'ابدأ من…',
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: 15.sp,
              color: AppColors.primaryGold,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 6.h),
          Text(
            'سورة ${quran.getSurahNameArabic(_surah)} — الآية $_ayah',
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: 19.sp,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 10.h),
          Container(
            padding: EdgeInsets.all(12.w),
            decoration: BoxDecoration(
              color: AppColors.primaryGold.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12.r),
            ),
            child: Text(
              ayahText,
              textAlign: TextAlign.center,
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: AppConsts.amiri,
                fontSize: 22.sp,
                height: 1.9,
              ),
            ),
          ),
          SizedBox(height: 12.h),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: AppColors.goldGradient,
              borderRadius: BorderRadius.circular(16.r),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primaryGold.withValues(alpha: 0.4),
                  blurRadius: 12.r,
                  offset: Offset(0, 4.h),
                ),
              ],
            ),
            child: ElevatedButton.icon(
              onPressed: _playFromPosition,
              icon: const Icon(Icons.play_arrow_rounded, color: Colors.white),
              label: Text(
                'ابدأ من سورة ${quran.getSurahNameArabic(_surah)} آية $_ayah',
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  fontSize: 16.sp,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                padding: EdgeInsets.symmetric(vertical: 14.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16.r),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Surah + ayah pickers (quran package data — the same source the
  /// Mushaf pickers use).
  Widget _buildPickersCard() {
    final ayahCount = quran.getVerseCount(_surah);
    return _goldCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionTitle('اختر موضع البداية', Icons.menu_book_rounded),
          DropdownButtonFormField<int>(
            initialValue: _surah,
            decoration: const InputDecoration(labelText: 'السورة'),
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
          SizedBox(height: 10.h),
          DropdownButtonFormField<int>(
            initialValue: _ayah,
            decoration: const InputDecoration(labelText: 'الآية'),
            items: List.generate(ayahCount, (i) => i + 1)
                .map(
                  (n) => DropdownMenuItem(
                    value: n,
                    child: Text('الآية $n'),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value == null) return;
              _changePosition(_surah, value);
            },
          ),
        ],
      ),
    );
  }

  /// Reciter picker + per-surah download + bulk whole-reciter download.
  Widget _buildReciterCard() {
    final downloadService = QuranAudioDownloadService();
    return _goldCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionTitle('القارئ والتحميل', Icons.record_voice_over_rounded),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
            decoration: BoxDecoration(
              gradient: AppColors.goldGradient,
              borderRadius: BorderRadius.circular(16.r),
            ),
            child: ReciterDropdown(cubit: _cubit),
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
                return OutlinedButton.icon(
                  onPressed: () => downloadService.deleteSurah(
                    _reciterDownloadId,
                    _surah,
                  ),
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
                      color: AppColors.primaryGold,
                    ),
                    SizedBox(height: 6.h),
                    const Text('جارٍ تحميل السورة…'),
                  ],
                );
              }
              return OutlinedButton.icon(
                onPressed: () => downloadService.downloadSurah(
                  _reciterDownloadId,
                  _surah,
                ),
                icon: const Icon(Icons.download_rounded),
                label: Text(
                  'تحميل سورة ${quran.getSurahNameArabic(_surah)}',
                ),
              );
            },
          ),
          SizedBox(height: 10.h),
          if (_bulkDownloading) ...[
            LinearProgressIndicator(
              value: _bulkTotal > 0 ? _bulkDone / _bulkTotal : null,
              color: AppColors.primaryGold,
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
          ElevatedButton.icon(
            onPressed: _bulkDownloading ? null : _downloadBulk,
            icon: const Icon(Icons.download_for_offline_rounded),
            label: const Text('تحميل القارئ كاملاً'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGold,
              foregroundColor: Colors.white,
            ),
          ),
          SizedBox(height: 6.h),
          Text(
            '$_downloadedSurahs/114 سورة منزّلة لهذا القارئ',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.sp, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  /// Stats: 4 cards + letters card + khatma progress bar.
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
                const Icon(
                  Icons.text_fields_rounded,
                  color: AppColors.primaryGold,
                ),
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
                        style: TextStyle(fontSize: 12.sp, color: Colors.grey),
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
                        color: AppColors.primaryGold,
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
                    backgroundColor:
                        AppColors.primaryGold.withValues(alpha: 0.2),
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
        children: [
          Text(
            '$value',
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: 24.sp,
              fontWeight: FontWeight.bold,
              color: AppColors.primaryGold,
            ),
          ),
          Text(
            '$label • $unit',
            style: TextStyle(fontSize: 13.sp),
          ),
        ],
      ),
    );
  }

  /// The manual "قرأت ✓" button — the only thing that counts an ayah.
  Widget _buildReadButton() {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: AppColors.goldGradient,
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryGold.withValues(alpha: 0.4),
            blurRadius: 12.r,
            offset: Offset(0, 4.h),
          ),
        ],
      ),
      child: ElevatedButton.icon(
        onPressed: _onReadPressed,
        icon: const Icon(Icons.check_rounded, color: Colors.white, size: 28),
        label: Text(
          'قرأت ✓',
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontSize: 20.sp,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          padding: EdgeInsets.symmetric(vertical: 16.h),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16.r),
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsSection() {
    return _goldCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionTitle('الإعدادات', Icons.settings_rounded),
          SwitchListTile(
            title: const Text('إظهار آية عند فتح الهاتف'),
            subtitle: const Text(
              'آية تظهر لك كل مرة تفتح فيها هاتفك — مستطيل في منتصف الشاشة، لا يوقظ الشاشة أبداً. (اختياري، مغلقة افتراضياً)',
            ),
            value: _overlayEnabled,
            activeThumbColor: AppColors.primaryGold,
            onChanged: (value) async {
              await _statsService.setOverlayEnabled(value);
              setState(() => _overlayEnabled = value);
            },
          ),
          // SYSTEM_ALERT_WINDOW permission state (overlay agent's widget).
          const OverlayPermissionTile(),
          SwitchListTile(
            title: const Text('إظهار التفسير'),
            subtitle: const Text('عرض تفسير الآية الحالية من كتب التفسير'),
            value: _showTafsir,
            activeThumbColor: AppColors.primaryGold,
            onChanged: (value) async {
              await _statsService.setShowTafsir(value);
              setState(() => _showTafsir = value);
            },
          ),
          if (_showTafsir)
            OutlinedButton.icon(
              onPressed: _openTafsir,
              icon: const Icon(Icons.menu_book_rounded),
              label: const Text('عرض تفسير الآية الحالية'),
            ),
          SwitchListTile(
            title: const Text('تشغيل الآية التالية تلقائياً'),
            subtitle: const Text('بعد انتهاء الآية، ينتقل للآية التالية'),
            value: _cubit.autoPlayNext,
            activeThumbColor: AppColors.primaryGold,
            onChanged: (_) {
              _cubit.toggleAutoPlayNext();
              setState(() {});
            },
          ),
          SizedBox(height: 8.h),
          Text(
            'بعد انتهاء الآية:',
            style: TextStyle(
              fontFamily: AppConsts.expoArabic,
              fontSize: 15.sp,
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 6.h),
          SegmentedButton<_AfterAyah>(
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
          SizedBox(height: 8.h),
          const Text(
            'الرواية: حفص عن عاصم (المصحف الحالي). روايات أخرى تعني مصحفاً آخر كاملاً — ليست إعداداً بسيطاً.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
