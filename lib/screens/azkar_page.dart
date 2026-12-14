import 'dart:convert';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ibad_al_rahmann/core/design/app_tokens.dart';
import 'package:ibad_al_rahmann/core/design/widgets/app_components.dart';
import 'package:ibad_al_rahmann/core/helpers/azkar_font_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/int_extensions.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:share_plus/share_plus.dart';
import '../services/daily_tracker_service.dart';
import '../services/notification_service.dart';
import '../services/prayer_service.dart';

class ZekrData {
  final String text;
  final int count;
  final String category;
  final String source;
  final String sound;
  // Raddid #4: virtue (فضل) + meaning (معنى), shown in the (i) info
  // sheet (not under the dhikr text — keeps the card roomy for the azkar).
  // Raddid #8: print-edition number of the supplication (Hisn al-Muslim).
  // All three are optional: absent in JSON (e.g. prayer.json, intro/closing
  // cards) means the UI simply hides the corresponding block.
  final String? virtue;
  final String? meaning;
  final int? number;
  ZekrData({
    required this.text,
    required this.count,
    required this.category,
    required this.source,
    required this.sound,
    this.virtue,
    this.meaning,
    this.number,
  });
  factory ZekrData.fromJson(Map<String, dynamic> json) {
    return ZekrData(
      text: json['zekr'] ?? "",
      count: int.tryParse(json['count'].toString()) ?? 1,
      category: json['description'] ?? "",
      source: json['source'] ?? "",
      sound: json['sound'] ?? "",
      virtue: json['virtue'] as String?,
      meaning: json['meaning'] as String?,
      number: json['number'] is int
          ? json['number'] as int
          : int.tryParse(json['number']?.toString() ?? ''),
    );
  }
}

/// Azkar reader — Stage 2c worked example (proposal §9.2).
///
/// Presentation only: content, JSON, counting, streak, progress,
/// audio and vibration logic are unchanged. The full-bleed photo
/// background is dropped for a calm surface header (scrim contrast
/// over the category image cannot be verified, and the reading
/// surface must not depend on the photo); [image] stays in the API
/// so every existing route keeps working unchanged.
class AzkarPage extends StatefulWidget {
  final String title;
  final String jsonFile;
  final String image;
  const AzkarPage({
    super.key,
    required this.title,
    required this.jsonFile,
    required this.image,
  });
  @override
  State<AzkarPage> createState() => _AzkarPageState();
}

class _AzkarPageState extends State<AzkarPage> {
  final PageController _pageController = PageController();
  final AudioPlayer _player = AudioPlayer();

  List<ZekrData> _azkarList = [];
  bool _isLoading = true;
  bool _loadError = false;
  int _currentIndex = 0;
  int _currentCount = 0;
  bool _isPlaying = false;
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  double _playbackSpeed = 1.0;
  double _fontSize = AppText.readingDefaultSize; // حجم الخط الافتراضي
  bool _vibrationEnabled = true;
  int _streakCount = 0;
  List<int> _currentCounts = [];

  static const String _fontSizePrefsKey = 'azkar_font_size';

  @override
  void initState() {
    super.initState();
    _loadProgressAndData();
    _loadSettings();
    _setupAudioListeners();
    _player.setReleaseMode(ReleaseMode.stop);
  }

  /// Returns a session-scoped key that resets based on prayer times.
  /// Morning Azkar resets at Maghrib. Evening Azkar resets at Fajr.
  Future<String> _getSessionKey(String base) async {
    final now = DateTime.now();
    DateTime cycleDate = DateTime(now.year, now.month, now.day);

    try {
      final prayerService = PrayerService();
      final prayers = await prayerService.getExtendedPrayers(date: now);

      if (widget.jsonFile.contains('morning')) {
        final maghrib = prayers.firstWhere((p) => p.id == 'maghrib').time;
        // If it's past Maghrib, we are technically preparing for tomorrow's morning cycle
        if (now.isAfter(maghrib)) {
          cycleDate = now.add(const Duration(days: 1));
        }
      } else if (widget.jsonFile.contains('evening')) {
        final fajr = prayers.firstWhere((p) => p.id == 'fajr').time;
        // If it's before Fajr (very early morning), we are still in yesterday's evening cycle
        if (now.isBefore(fajr)) {
          cycleDate = now.subtract(const Duration(days: 1));
        }
        // Note: After Fajr, the key becomes "today", resetting it for today's coming evening.
      }
    } catch (e) {
      debugPrint(
        "AzkarPage: Prayer-based key failed, falling back to date: $e",
      );
    }

    final dateStr = DateFormat('yyyy-MM-dd').format(cycleDate);
    return '${base}_${widget.jsonFile}_$dateStr';
  }

  Future<void> _loadProgressAndData() async {
    final prefs = CacheHelper.prefs;
    final keyIndex = await _getSessionKey('azkar_progress');
    final savedIndex = prefs.getInt(keyIndex) ?? 0;

    await _loadData();

    if (mounted && _azkarList.isNotEmpty) {
      final keyCounts = await _getSessionKey('azkar_counts');
      final savedCountsStr = prefs.getString(keyCounts);
      if (savedCountsStr != null) {
        try {
          List<dynamic> decoded = json.decode(savedCountsStr);
          _currentCounts = decoded.map((e) => e as int).toList();
        } catch (_) {}
      }
      if (_currentCounts.length != _azkarList.length) {
        _currentCounts = List.filled(_azkarList.length, 0);
      }

      setState(() {
        _currentIndex = savedIndex < _azkarList.length ? savedIndex : 0;
        _currentCount = _currentCounts[_currentIndex];
      });
      // Jump to saved page after build
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_pageController.hasClients) {
          _pageController.jumpToPage(_currentIndex);
        }
      });
    }
  }

  Future<void> _saveProgress(int index) async {
    final prefs = CacheHelper.prefs;
    final keyIndex = await _getSessionKey('azkar_progress');
    final keyCounts = await _getSessionKey('azkar_counts');
    await prefs.setInt(keyIndex, index);

    if (_currentCounts.isNotEmpty && _currentIndex < _currentCounts.length) {
      _currentCounts[_currentIndex] = _currentCount;
      await prefs.setString(keyCounts, json.encode(_currentCounts));
    }
  }

  Future<void> _loadSettings() async {
    final prefs = CacheHelper.prefs;
    setState(() {
      _vibrationEnabled = prefs.getBool('vibrate_azkar') ?? true;
      // Font size persists like the font family does (proposal §9.2).
      _fontSize =
          (prefs.getDouble(_fontSizePrefsKey) ?? AppText.readingDefaultSize)
              .clamp(AppText.readingMinSize, AppText.readingMaxSize);
    });
    // Load Streak
    String key = _getCategoryKey();
    if (key.isNotEmpty) {
      await DailyTrackerService.markAsStarted(key);
      final streak = await DailyTrackerService.getStreak(key);
      if (mounted) setState(() => _streakCount = streak);
    }
  }

  void _changeFontSize(double delta) {
    final next = (_fontSize + delta).clamp(
      AppText.readingMinSize,
      AppText.readingMaxSize,
    );
    if (next == _fontSize) return;
    setState(() => _fontSize = next);
    CacheHelper.prefs.setDouble(_fontSizePrefsKey, next);
  }

  void _setupAudioListeners() {
    _player.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() {
          _isPlaying = state == PlayerState.playing;
        });
      }
    });

    _player.onPositionChanged.listen((newPosition) {
      if (mounted) {
        setState(() {
          _position = newPosition;
        });
      }
    });

    _player.onDurationChanged.listen((newDuration) {
      if (mounted) {
        setState(() {
          _duration = newDuration;
        });
      }
    });

    _player.onPlayerComplete.listen((event) {
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _position = Duration.zero;
        });
      }
    });
  }

  @override
  void dispose() {
    _player.dispose();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      debugPrint("AzkarPage: Loading assets/data/${widget.jsonFile}");
      final String response = await rootBundle.loadString(
        'assets/data/${widget.jsonFile}',
      );
      debugPrint("AzkarPage: Loaded ${response.length} chars");
      final List<dynamic> data = json.decode(response);
      debugPrint("AzkarPage: Parsed ${data.length} items");
      if (!mounted) return;
      setState(() {
        _azkarList = data.map((item) => ZekrData.fromJson(item)).toList();
        _isLoading = false;
        _loadError = false;
      });
    } catch (e, s) {
      debugPrint("AzkarPage: ERROR loading ${widget.jsonFile}: $e");
      debugPrint("AzkarPage: STACK: $s");
      if (!mounted) return;
      // A load failure is an error state with retry, not "empty".
      setState(() {
        _isLoading = false;
        _loadError = true;
      });
    }
  }

  Future<void> _retryLoad() async {
    setState(() {
      _isLoading = true;
      _loadError = false;
    });
    await _loadProgressAndData();
  }

  void _toggleAudio() async {
    if (_azkarList.isEmpty) return;
    String soundFile = _azkarList[_currentIndex].sound;
    if (soundFile.isEmpty) return;

    if (_isPlaying) {
      await _player.pause();
    } else {
      await _player.setPlaybackRate(_playbackSpeed);
      await _player.play(AssetSource('audio/$soundFile'));
    }
  }

  Future<void> _seekAudio(int seconds) async {
    if (_duration == Duration.zero) return;

    Duration newPosition = _position + Duration(seconds: seconds);
    if (newPosition < Duration.zero) newPosition = Duration.zero;
    if (newPosition > _duration) newPosition = _duration;

    await _player.seek(newPosition);
  }

  void _changeSpeed() {
    setState(() {
      _playbackSpeed = (_playbackSpeed == 1.0)
          ? 1.5
          : (_playbackSpeed == 1.5 ? 2.0 : 1.0);
      _player.setPlaybackRate(_playbackSpeed);
    });
  }

  /// Raddid #4: (i) info sheet for one dhikr — virtue (الفضل) + meaning
  /// (المعنى) when present, then the hadith source (تخريج الحديث).
  /// Virtue/meaning live here only, not under the dhikr text, so the card
  /// keeps its full space for the azkar.
  void _showZekrInfoDialog(ZekrData data) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: AppRadii.sheetTopRadius),
      builder: (context) => _ZekrInfoSheet(data: data),
    );
  }

  void _onCounterTap() {
    setState(() {
      if (_currentCount < _azkarList[_currentIndex].count) {
        _currentCount++;
        _currentCounts[_currentIndex] = _currentCount;
        // تحديث إجمالي تكرار هذا الذكر عبر التاريخ
        final itemTotalKey =
            'azkar_item_total_${widget.jsonFile}_$_currentIndex';
        final currentItemTotal = CacheHelper.prefs.getInt(itemTotalKey) ?? 0;
        CacheHelper.prefs.setInt(itemTotalKey, currentItemTotal + 1);

        // فحص شرط الـ 50% للستريك
        final key = _getCategoryKey();
        if (key.isNotEmpty) {
          final sumCurrent = _currentCounts.fold(0, (a, b) => a + b);
          final sumRequired = _azkarList.fold(0, (a, b) => a + b.count);
          DailyTrackerService.checkAndRecordAzkarStreak(
            key,
            sumCurrent,
            sumRequired,
          ).then((newStreak) {
            if (mounted) {
              setState(() => _streakCount = newStreak);
            }
          });
        }
      }

      _saveProgress(_currentIndex);

      if (_vibrationEnabled) {
        NotificationService.vibrate(duration: 70);
      }

      if (_currentCount == _azkarList[_currentIndex].count &&
          _currentIndex < _azkarList.length - 1) {
        if (_vibrationEnabled) {
          NotificationService.vibrate(duration: 500);
        }
        final reducedMotion = MediaQuery.disableAnimationsOf(context);
        Future.delayed(reducedMotion ? Duration.zero : AppDurations.ui, () {
          if (!mounted || !_pageController.hasClients) return;
          _pageController.nextPage(
            duration: reducedMotion ? Duration.zero : AppDurations.ui,
            curve: Curves.easeOutCubic,
          );
        });
      } else if (_currentCount == _azkarList[_currentIndex].count &&
          _currentIndex == _azkarList.length - 1) {
        if (_vibrationEnabled) {
          NotificationService.vibrate(duration: 500);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (_azkarList.isNotEmpty && _currentIndex >= _azkarList.length) {
      _currentIndex = 0;
    }

    final hasSound =
        !_isLoading &&
        _azkarList.isNotEmpty &&
        _azkarList[_currentIndex].sound.isNotEmpty;

    return Scaffold(
      appBar: AppTopBar(
        title: widget.title,
        actions: [
          _StreakPill(count: _streakCount),
          IconButton(
            icon: const Icon(Icons.text_increase),
            tooltip: 'تكبير الخط (الحالي ${_fontSize.round()})',
            onPressed: _fontSize >= AppText.readingMaxSize
                ? null
                : () => _changeFontSize(AppText.readingStep),
          ),
          IconButton(
            icon: const Icon(Icons.text_decrease),
            tooltip: 'تصغير الخط (الحالي ${_fontSize.round()})',
            onPressed: _fontSize <= AppText.readingMinSize
                ? null
                : () => _changeFontSize(-AppText.readingStep),
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoading
            ? const _AzkarLoadingSkeleton()
            : _loadError
            ? AppErrorState(
                title: 'تعذّر تحميل الأذكار',
                message:
                    'حدثت مشكلة أثناء قراءة الأذكار. حاول مرة أخرى، '
                    'أو ارجع وافتح الصفحة من جديد.',
                onRetry: _retryLoad,
                onBack: () => Navigator.pop(context),
              )
            : _azkarList.isEmpty
            ? AppEmptyState(
                icon: Icons.menu_book_outlined,
                title: 'لا توجد أذكار متاحة',
                message: 'لا توجد أذكار في هذا القسم حاليًا.',
                actionLabel: 'رجوع',
                onAction: () => Navigator.pop(context),
              )
            : Column(
                children: [
                  _AzkarProgressHeader(
                    current: _currentIndex + 1,
                    total: _azkarList.length,
                    repeat: _azkarList[_currentIndex].count,
                  ),
                  Expanded(
                    child: PageView.builder(
                      controller: _pageController,
                      itemCount: _azkarList.length,
                      onPageChanged: (index) {
                        _player.stop();
                        _saveProgress(index);
                        setState(() {
                          _currentIndex = index;
                          _currentCount = _currentCounts[index];
                          _isPlaying = false;
                          _position = Duration.zero;
                          _duration = Duration.zero;
                        });
                      },
                      itemBuilder: (context, index) => _ReadingCard(
                        data: _azkarList[index],
                        fontSize: _fontSize,
                        isComplete:
                            index < _currentCounts.length &&
                            _currentCounts[index] >= _azkarList[index].count,
                        onInfo: () => _showZekrInfoDialog(_azkarList[index]),
                      ),
                    ),
                  ),
                  _buildCounterArea(scheme),
                  if (hasSound)
                    _AzkarAudioBar(
                      isPlaying: _isPlaying,
                      position: _position,
                      duration: _duration,
                      playbackSpeed: _playbackSpeed,
                      onToggle: _toggleAudio,
                      onSeekBy: _seekAudio,
                      onSeekTo: (seconds) =>
                          _player.seek(Duration(seconds: seconds)),
                      onChangeSpeed: _changeSpeed,
                    )
                  else
                    const SizedBox(height: AppSpacing.page),
                ],
              ),
      ),
    );
  }

  Widget _buildCounterArea(ColorScheme scheme) {
    final isLastItemMaxed =
        _currentIndex == _azkarList.length - 1 &&
        _currentCount == _azkarList[_currentIndex].count;
    var isCompletedAll = false;
    if (isLastItemMaxed) {
      isCompletedAll = _currentCounts.asMap().entries.every(
        (e) => e.value >= _azkarList[e.key].count,
      );
    }

    if (isCompletedAll) {
      return Padding(
        padding: const EdgeInsetsDirectional.only(bottom: AppSpacing.page),
        child: FilledButton.tonalIcon(
          onPressed: _finishAzkarSession,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, AppSizes.touchTarget),
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppSpacing.section,
            ),
            shape: RoundedRectangleBorder(borderRadius: AppRadii.stadium),
            textStyle: AppText.labelLarge(scheme.onPrimaryContainer),
          ),
          icon: const Icon(Icons.check, size: AppSizes.iconSmall),
          label: const Text('العودة للصفحة الرئيسية'),
        ),
      );
    }
    if (isLastItemMaxed) {
      return Padding(
        padding: const EdgeInsetsDirectional.only(bottom: AppSpacing.page),
        child: OutlinedButton.icon(
          onPressed: () {
            final incompleteIdx = _currentCounts
                .asMap()
                .entries
                .firstWhere((e) => e.value < _azkarList[e.key].count)
                .key;
            _pageController.animateToPage(
              incompleteIdx,
              duration: AppDurations.motion(context),
              curve: Curves.easeOutCubic,
            );
          },
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, AppSizes.touchTarget),
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppSpacing.section,
            ),
            shape: RoundedRectangleBorder(borderRadius: AppRadii.stadium),
            side: BorderSide(color: scheme.outline),
            textStyle: AppText.labelLarge(scheme.primary),
          ),
          // arrow_back has matchTextDirection: points back in RTL.
          icon: const Icon(Icons.arrow_back, size: AppSizes.iconSmall),
          label: const Text('إكمال الأذكار المتبقية'),
        ),
      );
    }

    final total = _azkarList[_currentIndex].count;
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: AppSpacing.page),
      child: _AzkarCounter(
        remaining: total - _currentCount,
        total: total,
        onTap: _onCounterTap,
      ),
    );
  }

  Future<void> _finishAzkarSession() async {
    String key = _getCategoryKey();

    if (key.isNotEmpty) {
      await DailyTrackerService.markAsDone(key);
      final countKey = 'count_${widget.jsonFile.replaceAll('.json', '')}';
      final currentDoneCount = CacheHelper.prefs.getInt(countKey) ?? 0;
      await CacheHelper.prefs.setInt(countKey, currentDoneCount + 1);

      final newStreak = await DailyTrackerService.getStreak(key);
      if (mounted) {
        setState(() => _streakCount = newStreak);
      }
    }

    // Suggest leaving or show completion
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تقبل الله! تم تسجيل الإنجاز')),
      );
      // Check mounted again before navigation
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) Navigator.pop(context);
      });
    }
  }

  String _getCategoryKey() {
    if (widget.title.contains('الصباح')) return 'morning_azkar';
    if (widget.title.contains('المساء')) return 'evening_azkar';
    if (widget.title.contains('الصلاة')) return 'prayer_azkar';
    return '';
  }
}

/// Progress bar + text label, so position is never colour/length only.
class _AzkarProgressHeader extends StatelessWidget {
  const _AzkarProgressHeader({
    required this.current,
    required this.total,
    required this.repeat,
  });

  final int current;
  final int total;
  final int repeat;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.page,
        AppSpacing.sm,
        AppSpacing.page,
        0,
      ),
      child: Column(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(end: total == 0 ? 0 : current / total),
            duration: AppDurations.motion(context),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) => LinearProgressIndicator(
              value: value,
              minHeight: AppSpacing.xs,
              color: scheme.primary,
              backgroundColor: scheme.surfaceContainerHigh,
              borderRadius: AppRadii.chipRadius,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                'الذكر $current من $total',
                style: AppText.bodySmall(scheme.onSurfaceVariant),
              ),
              Text(
                'التكرار $repeat',
                style: AppText.bodySmall(scheme.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StreakPill extends StatelessWidget {
  const _StreakPill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'سلسلة الأيام $count',
      child: ExcludeSemantics(
        child: Container(
          margin: const EdgeInsetsDirectional.symmetric(
            horizontal: AppSpacing.xs,
          ),
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: AppRadii.stadium,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.local_fire_department,
                size: AppSizes.iconSmall,
                color: scheme.onPrimaryContainer,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '$count',
                style: AppText.labelLarge(scheme.onPrimaryContainer),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-height reading card: optional header band, dhikr text (user
/// font, centred when short / start-aligned when long, internal
/// scroll only when it exceeds the card), divider, footer actions.
class _ReadingCard extends StatelessWidget {
  const _ReadingCard({
    required this.data,
    required this.fontSize,
    required this.isComplete,
    required this.onInfo,
  });

  final ZekrData data;
  final double fontSize;
  final bool isComplete;
  final VoidCallback onInfo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Header slot: the JSON 'description' category when present, otherwise
    // the print-edition dhikr number (Raddid #8) in Arabic numerals.
    final headerText = data.category.isNotEmpty
        ? data.category
        : (data.number != null ? 'الذكر رقم ${data.number!.toArabicNums}' : '');
    final hasInfo =
        data.source.isNotEmpty || data.virtue != null || data.meaning != null;

    return Container(
      margin: const EdgeInsetsDirectional.symmetric(
        horizontal: AppSpacing.page,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: AppRadii.cardRadius,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: ClipRRect(
        borderRadius: AppRadii.cardRadius,
        child: Column(
          children: [
            if (headerText.isNotEmpty)
              Container(
                width: double.infinity,
                color: scheme.primaryContainer,
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: AppSpacing.page,
                  vertical: AppSpacing.sm,
                ),
                child: Text(
                  headerText,
                  textAlign: TextAlign.center,
                  style: AppText.titleSmall(scheme.onPrimaryContainer),
                ),
              ),
            Expanded(
              child: _DhikrText(text: data.text, fontSize: fontSize),
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.copy),
                        iconSize: AppSizes.icon,
                        color: scheme.primary,
                        tooltip: 'نسخ الذكر',
                        constraints: const BoxConstraints.tightFor(
                          width: AppSizes.touchTarget,
                          height: AppSizes.touchTarget,
                        ),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: data.text));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('تم النسخ'),
                              duration: Duration(milliseconds: 500),
                            ),
                          );
                        },
                      ),
                      // Raddid #4: (i) opens the info sheet (virtue +
                      // meaning + source). Shown when any of them exists,
                      // so the sheet is never empty.
                      if (hasInfo)
                        IconButton(
                          icon: const Icon(Icons.info_outline),
                          iconSize: AppSizes.icon,
                          color: scheme.primary,
                          tooltip: 'معلومات الذكر',
                          constraints: const BoxConstraints.tightFor(
                            width: AppSizes.touchTarget,
                            height: AppSizes.touchTarget,
                          ),
                          onPressed: onInfo,
                        ),
                    ],
                  ),
                  _RepeatChip(count: data.count, isComplete: isComplete),
                  IconButton(
                    icon: const Icon(Icons.share),
                    iconSize: AppSizes.icon,
                    color: scheme.primary,
                    tooltip: 'مشاركة الذكر',
                    constraints: const BoxConstraints.tightFor(
                      width: AppSizes.touchTarget,
                      height: AppSizes.touchTarget,
                    ),
                    onPressed: () =>
                        SharePlus.instance.share(ShareParams(text: data.text)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DhikrText extends StatelessWidget {
  const _DhikrText({required this.text, required this.fontSize});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(
      // Raddid #3: dhikr text follows the font chosen in settings
      // (Amiri before this setting existed).
      fontFamily: AzkarFontHelper.currentFamily(),
      fontSize: fontSize,
      height: AppText.readingHeight,
      color: scheme.onSurface,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final textWidth = constraints.maxWidth - AppSpacing.readingCard * 2;
        // Short adhkar read centred; long ones start-aligned so both
        // edges are not ragged. Measured, not guessed by length.
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: textWidth);
        final isShort = painter.computeLineMetrics().length <= 3;
        return SingleChildScrollView(
          padding: const EdgeInsetsDirectional.all(AppSpacing.readingCard),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight - AppSpacing.readingCard * 2,
            ),
            child: Align(
              alignment: isShort
                  ? AlignmentDirectional.center
                  : AlignmentDirectional.topStart,
              child: Text(
                text,
                textAlign: isShort ? TextAlign.center : TextAlign.start,
                style: style,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RepeatChip extends StatelessWidget {
  const _RepeatChip({required this.count, required this.isComplete});

  final int count;
  final bool isComplete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: isComplete ? 'التكرار $count، اكتمل' : 'التكرار $count',
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: AppRadii.chipRadius,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isComplete) ...[
                Icon(Icons.check, size: 16, color: scheme.onPrimaryContainer),
                const SizedBox(width: AppSpacing.xs),
              ],
              Flexible(
                child: Text(
                  'التكرار: $count',
                  style: AppText.labelLarge(scheme.onPrimaryContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The signature counter: 96dp, primary fill, onPrimary remaining
/// count, progress ring, button semantics, ripple, press scale.
class _AzkarCounter extends StatefulWidget {
  const _AzkarCounter({
    required this.remaining,
    required this.total,
    required this.onTap,
  });

  final int remaining;
  final int total;
  final VoidCallback onTap;

  @override
  State<_AzkarCounter> createState() => _AzkarCounterState();
}

class _AzkarCounterState extends State<_AzkarCounter> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = widget.total - widget.remaining;
    final numberStyle = widget.remaining > 99
        ? AppText.headlineSmall(scheme.onPrimary)
        : AppText.displaySmall(scheme.onPrimary);
    return Semantics(
      button: true,
      label: 'عدّاد الذكر، تبقّى ${widget.remaining} من ${widget.total}',
      child: ExcludeSemantics(
        child: AnimatedScale(
          scale: _pressed ? 0.97 : 1,
          duration: AppDurations.motion(context, AppDurations.press),
          curve: Curves.easeOutCubic,
          child: SizedBox(
            width: AppSizes.counter,
            height: AppSizes.counter,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: AppSizes.counter,
                  height: AppSizes.counter,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(
                      end: widget.total == 0 ? 0 : done / widget.total,
                    ),
                    duration: AppDurations.motion(context),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, child) =>
                        CircularProgressIndicator(
                          value: value,
                          strokeWidth: 6,
                          color: scheme.primary,
                          backgroundColor: scheme.primaryContainer,
                        ),
                  ),
                ),
                Material(
                  color: scheme.primary,
                  shape: const CircleBorder(),
                  elevation: 4,
                  shadowColor: scheme.shadow.withValues(alpha: 0.25),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: widget.onTap,
                    onTapDown: (_) => setState(() => _pressed = true),
                    onTapUp: (_) => setState(() => _pressed = false),
                    onTapCancel: () => setState(() => _pressed = false),
                    child: SizedBox(
                      width: AppSizes.counter - 16,
                      height: AppSizes.counter - 16,
                      child: Center(
                        child: Text('${widget.remaining}', style: numberStyle),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AzkarAudioBar extends StatelessWidget {
  const _AzkarAudioBar({
    required this.isPlaying,
    required this.position,
    required this.duration,
    required this.playbackSpeed,
    required this.onToggle,
    required this.onSeekBy,
    required this.onSeekTo,
    required this.onChangeSpeed,
  });

  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final double playbackSpeed;
  final VoidCallback onToggle;
  final ValueChanged<int> onSeekBy;
  final ValueChanged<int> onSeekTo;
  final VoidCallback onChangeSpeed;

  static String _formatTime(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(duration.inMinutes.remainder(60));
    final seconds = twoDigits(duration.inSeconds.remainder(60));
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxSeconds = duration.inSeconds.toDouble() > 0
        ? duration.inSeconds.toDouble()
        : 1.0;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: AppRadii.sheetTopRadius,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.page,
          AppSpacing.page,
          AppSpacing.page,
          AppSpacing.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  'الاستماع للذكر',
                  style: AppText.titleSmall(scheme.onSurface),
                ),
                const Spacer(),
                Tooltip(
                  message: 'سرعة التشغيل',
                  child: OutlinedButton(
                    onPressed: onChangeSpeed,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(64, AppSizes.touchTarget),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppRadii.chipRadius,
                      ),
                      side: BorderSide(color: scheme.outline),
                      textStyle: AppText.labelLarge(scheme.primary),
                    ),
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text('${playbackSpeed}x'),
                    ),
                  ),
                ),
              ],
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: scheme.primary,
                inactiveTrackColor: scheme.surfaceContainerHigh,
                thumbColor: scheme.primary,
                overlayColor: scheme.primary.withValues(alpha: 0.12),
              ),
              child: Slider(
                min: 0,
                max: maxSeconds,
                value: position.inSeconds.toDouble().clamp(0, maxSeconds),
                semanticFormatterCallback: (value) =>
                    _formatTime(Duration(seconds: value.toInt())),
                onChanged: (value) => onSeekTo(value.toInt()),
              ),
            ),
            Row(
              children: [
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    _formatTime(position),
                    style: AppText.bodySmall(scheme.onSurfaceVariant),
                  ),
                ),
                Expanded(
                  // Media controls are not mirrored in RTL.
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.replay_10),
                          iconSize: AppSizes.icon,
                          color: scheme.onSurface,
                          tooltip: 'رجوع 10 ثوانٍ',
                          constraints: const BoxConstraints.tightFor(
                            width: AppSizes.touchTarget,
                            height: AppSizes.touchTarget,
                          ),
                          onPressed: () => onSeekBy(-10),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        IconButton.filledTonal(
                          icon: Icon(
                            isPlaying ? Icons.pause : Icons.play_arrow,
                          ),
                          iconSize: 28,
                          tooltip: isPlaying ? 'إيقاف مؤقت' : 'تشغيل',
                          constraints: const BoxConstraints.tightFor(
                            width: AppSizes.playButton,
                            height: AppSizes.playButton,
                          ),
                          style: IconButton.styleFrom(
                            backgroundColor: scheme.primaryContainer,
                            foregroundColor: scheme.onPrimaryContainer,
                          ),
                          onPressed: onToggle,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        IconButton(
                          icon: const Icon(Icons.forward_10),
                          iconSize: AppSizes.icon,
                          color: scheme.onSurface,
                          tooltip: 'تقديم 10 ثوانٍ',
                          constraints: const BoxConstraints.tightFor(
                            width: AppSizes.touchTarget,
                            height: AppSizes.touchTarget,
                          ),
                          onPressed: () => onSeekBy(10),
                        ),
                      ],
                    ),
                  ),
                ),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    _formatTime(duration),
                    style: AppText.bodySmall(scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Themed info sheet: الفضل / المعنى / تخريج الحديث, start-aligned.
class _ZekrInfoSheet extends StatelessWidget {
  const _ZekrInfoSheet({required this.data});

  final ZekrData data;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sections = <Widget>[
      if (data.virtue != null) _InfoSection(title: 'الفضل', text: data.virtue!),
      if (data.meaning != null)
        _InfoSection(title: 'المعنى', text: data.meaning!),
      if (data.source.isNotEmpty)
        _InfoSection(
          title: 'تخريج الحديث',
          text: data.source,
          // Raddid #3: hadith-source text follows the chosen azkar
          // font, at body size rather than full dhikr size.
          fontFamily: AzkarFontHelper.currentFamily(),
        ),
    ];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: AppSpacing.page,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_stories_rounded,
                    color: scheme.primary,
                    size: AppSizes.icon,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'معلومات الذكر',
                    style: AppText.titleLarge(scheme.onSurface),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.page),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: AppSpacing.page,
                ),
                child: sections.isEmpty
                    ? Text(
                        'لا توجد معلومات إضافية عن هذا الذكر.',
                        style: AppText.bodyLarge(scheme.onSurface),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < sections.length; i++) ...[
                            if (i > 0)
                              const SizedBox(height: AppSpacing.section),
                            sections[i],
                          ],
                        ],
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.all(AppSpacing.page),
              child: FilledButton.tonal(
                onPressed: () => Navigator.pop(context),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, AppSizes.touchTarget),
                  shape: RoundedRectangleBorder(borderRadius: AppRadii.stadium),
                  textStyle: AppText.labelLarge(scheme.onPrimaryContainer),
                ),
                child: const Text('إغلاق'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoSection extends StatelessWidget {
  const _InfoSection({
    required this.title,
    required this.text,
    this.fontFamily,
  });

  final String title;
  final String text;
  final String? fontFamily;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          textAlign: TextAlign.start,
          style: AppText.titleSmall(scheme.primary),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          text,
          textAlign: TextAlign.start,
          style: AppText.bodyLarge(
            scheme.onSurface,
          ).copyWith(fontFamily: fontFamily, height: 1.7),
        ),
      ],
    );
  }
}

/// Skeleton reading-card on surface (static, so reduced motion is
/// honoured by construction), announced to screen readers.
class _AzkarLoadingSkeleton extends StatelessWidget {
  const _AzkarLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'جارٍ تحميل الأذكار',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsetsDirectional.all(AppSpacing.page),
          child: Column(
            children: [
              Container(
                height: AppSpacing.xs,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: AppRadii.chipRadius,
                ),
              ),
              const SizedBox(height: AppSpacing.section),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: AppRadii.cardRadius,
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.page),
              Container(
                width: AppSizes.counter,
                height: AppSizes.counter,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
