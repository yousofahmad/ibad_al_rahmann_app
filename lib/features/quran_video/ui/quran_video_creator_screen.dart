import 'dart:async';

import '../../../core/theme/app_tokens.dart';

import 'package:ibad_al_rahmann/core/widgets/metallic_switch.dart';

import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:gal/gal.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/features/quran_audio/data/surah_list.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/data/models/reciter_model.dart';
import 'package:ibad_al_rahmann/features/quran_video/models/quran_video_options.dart';
import 'package:ibad_al_rahmann/features/quran_video/services/quran_video_background_preview_service.dart';
import 'package:ibad_al_rahmann/features/quran_video/services/quran_video_export_service.dart';
import 'package:ibad_al_rahmann/features/quran_video/ui/quran_video_caption_preview.dart';
import 'package:path/path.dart' as p;
import 'package:quran/quran.dart' as quran;
import 'package:share_plus/share_plus.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';

class QuranVideoCreatorScreen extends StatefulWidget {
  const QuranVideoCreatorScreen({
    super.key,
    required this.initialReciter,
    this.initialSurah,
  });

  final ReciterAudioModel initialReciter;
  final int? initialSurah;

  @override
  State<QuranVideoCreatorScreen> createState() =>
      _QuranVideoCreatorScreenState();
}

class _QuranVideoCreatorScreenState extends State<QuranVideoCreatorScreen> {
  // Case 50: app-level singleton — leaving this screen never cancels.
  final QuranVideoExportService _exportService =
      QuranVideoExportService.instance;
  final QuranVideoBackgroundPreviewService _backgroundPreviewService =
      const QuranVideoBackgroundPreviewService();
  final TextEditingController _fromVerseController = TextEditingController(
    text: '1',
  );
  final TextEditingController _toVerseController = TextEditingController(
    text: '7',
  );

  late List<ReciterAudioModel> _reciters;
  late ReciterAudioModel _reciter;
  late int _surahNumber;
  QuranVideoBackgroundType _backgroundType = QuranVideoBackgroundType.image;
  QuranVideoExportOptions _options = const QuranVideoExportOptions();
  String? _backgroundPath;
  String? _videoPreviewPath;
  int _backgroundPreviewRequest = 0;
  bool _isPreparingBackgroundPreview = false;
  QuranVideoExportProgress? _progress;
  QuranVideoExportResult? _result;
  bool _isExporting = false;
  bool _isSaving = false;
  String? _livePreviewPath;
  bool _isRenderingLivePreview = false;

  /// The main preview is WYSIWYG: whenever anything visual changes, a
  /// real frame is rendered through the export pipeline (debounced)
  /// and replaces the instant widget approximation in the main area.
  Timer? _previewDebounce;
  String? _scheduledPreviewSignature;
  String? _renderedPreviewSignature;
  String? _queuedPreviewSignature;
  String? _failedPreviewSignature;

  void _onReciterCatalogChanged() {
    if (!mounted) return;
    setState(() {
      _reciters = List<ReciterAudioModel>.from(
        ReciterAudioHelper.availableReciters,
      );
      if (!_reciters.any((candidate) => candidate.id == _reciter.id)) {
        _reciters.add(_reciter);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    ReciterAudioHelper.loadCachedReciters();
    ReciterAudioHelper.availableRecitersNotifier.addListener(
      _onReciterCatalogChanged,
    );
    _reciters = List<ReciterAudioModel>.from(
      ReciterAudioHelper.availableReciters,
    );
    if (!_reciters.any(
      (candidate) => candidate.id == widget.initialReciter.id,
    )) {
      _reciters.add(widget.initialReciter);
    }
    _reciter = _reciters.firstWhere(
      (candidate) => candidate.id == widget.initialReciter.id,
      orElse: () => widget.initialReciter,
    );
    // Case 50: re-entering while an export runs (or after it finished
    // in the background) shows its live progress / result again.
    _isExporting = _exportService.isExporting;
    _progress = _exportService.progress.value;
    _result = _exportService.lastResult;
    _exportService.progress.addListener(_onExportProgressChanged);
    _surahNumber = (widget.initialSurah ?? 1).clamp(1, 114);
    _toVerseController.text = quran
        .getVerseCount(_surahNumber)
        .clamp(1, 7)
        .toString();
  }

  void _onExportProgressChanged() {
    if (!mounted) return;
    setState(() {
      _progress = _exportService.progress.value;
      _isExporting = _exportService.isExporting;
      _result = _exportService.lastResult ?? _result;
    });
  }

  @override
  void dispose() {
    _exportService.progress.removeListener(_onExportProgressChanged);
    _previewDebounce?.cancel();
    ReciterAudioHelper.availableRecitersNotifier.removeListener(
      _onReciterCatalogChanged,
    );
    _backgroundPreviewRequest++;
    // Case 50: no cancel on leave — export continues in the
    // background with a progress notification; only the explicit
    // cancel button stops it.
    _fromVerseController.dispose();
    _toVerseController.dispose();
    super.dispose();
  }

  int get _fromVerse => int.tryParse(_fromVerseController.text.trim()) ?? 0;
  int get _toVerse => int.tryParse(_toVerseController.text.trim()) ?? 0;
  int get _verseCount => quran.getVerseCount(_surahNumber);
  bool get _hasWordTiming => _reciter.supportsWordByWord;

  /// Everything that changes a rendered frame (resolution excluded:
  /// the preview frame renders at 720p, proportions identical).
  String? get _previewSignature {
    final verse = _safePreviewVerse();
    if (_backgroundPath == null || verse == null || _isExporting) return null;
    if (_backgroundType == QuranVideoBackgroundType.video &&
        _videoPreviewPath == null) {
      return null;
    }
    final o = _options;
    return [
      _backgroundPath,
      _backgroundType.name,
      verse,
      o.displayMode.name,
      o.aspectRatio.name,
      o.fontSize,
      o.textColor.toARGB32(),
      o.highlightColor.toARGB32(),
      o.position,
      o.showTextPanel,
      o.panelOpacity,
      o.panelColor.toARGB32(),
      o.panelFitToText,
      o.panelPadding,
      o.showHighlight,
      o.showBranding,
    ].join('|');
  }

  bool get _previewIsExact =>
      _livePreviewPath != null &&
      _renderedPreviewSignature != null &&
      _renderedPreviewSignature == _previewSignature;

  void _scheduleLivePreview() {
    final signature = _previewSignature;
    if (signature == null ||
        signature == _renderedPreviewSignature ||
        signature == _scheduledPreviewSignature ||
        signature == _failedPreviewSignature) {
      return;
    }
    _scheduledPreviewSignature = signature;
    _previewDebounce?.cancel();
    _previewDebounce = Timer(
      const Duration(milliseconds: 650),
      () => unawaited(_renderMainPreview(signature)),
    );
  }

  Future<void> _renderMainPreview(String signature) async {
    if (_isRenderingLivePreview) {
      _queuedPreviewSignature = signature;
      return;
    }
    final verse = _safePreviewVerse();
    if (_backgroundPath == null || verse == null) return;
    _isRenderingLivePreview = true;
    if (mounted) setState(() {});
    try {
      final framePath = await _exportService.renderPreviewFrame(
        backgroundPath: _backgroundPath!,
        backgroundType: _backgroundType,
        verseText: verse,
        options: _options.copyWith(resolution: QuranVideoResolution.hd720),
      );
      if (!mounted) return;
      setState(() {
        _livePreviewPath = framePath;
        _renderedPreviewSignature = signature;
        _failedPreviewSignature = null;
      });
    } catch (_) {
      // The widget approximation stays; a preview failure must never
      // block editing or exporting, and must not retry-loop for the
      // same signature (a later change gets a fresh attempt).
      _failedPreviewSignature = signature;
    } finally {
      _isRenderingLivePreview = false;
      if (mounted) setState(() {});
      final queued = _queuedPreviewSignature;
      _queuedPreviewSignature = null;
      if (queued != null && queued != _renderedPreviewSignature && mounted) {
        unawaited(_renderMainPreview(queued));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    _scheduleLivePreview();
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return PopScope<Object?>(
      // Case 50: leaving mid-export is allowed; it keeps running.
      canPop: true,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('منشئ فيديو القرآن'),
          centerTitle: true,
          leading: IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                children: [
                  _buildPreview(theme),
                  const SizedBox(height: 14),
                  _sectionCard(
                    theme,
                    icon: Icons.wallpaper_rounded,
                    title: 'الخلفية',
                    child: _buildBackgroundControls(theme),
                  ),
                  _sectionCard(
                    theme,
                    icon: Icons.menu_book_rounded,
                    title: 'التلاوة والآيات',
                    child: _buildQuranControls(theme),
                  ),
                  _sectionCard(
                    theme,
                    icon: Icons.text_fields_rounded,
                    title: 'شكل النص والخلفية والشعار',
                    child: _buildTextControls(theme),
                  ),
                  _sectionCard(
                    theme,
                    icon: Icons.high_quality_rounded,
                    title: 'إعدادات الفيديو',
                    child: _buildOutputControls(theme),
                  ),
                  if (_result != null) _buildResultCard(theme),
                  const SizedBox(height: 6),
                ],
              ),
            ),
            _buildExportFooter(theme, primary),
          ],
        ),
      ),
    );
  }

  Widget _sectionCard(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required Widget child,
  }) {
    return GoldCard(
      margin: const EdgeInsets.only(bottom: 12),
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, color: theme.colorScheme.primary, size: 21),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFamily: AppConsts.expoArabic,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }

  bool get _hasPreviewBackground =>
      _backgroundPath != null &&
      (_backgroundType != QuranVideoBackgroundType.video ||
          _videoPreviewPath != null);

  bool get _canExpandPreview =>
      _hasPreviewBackground &&
      !_isPreparingBackgroundPreview &&
      _safePreviewVerse() != null;

  String get _previewDescription {
    if (_isPreparingBackgroundPreview) {
      return 'جارٍ تجهيز معاينة أول إطار من مقطع الفيديو…';
    }
    if (_backgroundPath == null) {
      return 'اختر صورة أو مقطع فيديو لعرض الخلفية الفعلية قبل التصدير.';
    }
    if (!_hasPreviewBackground) return 'تعذر تجهيز معاينة الخلفية.';
    if (_safePreviewVerse() == null) {
      return 'راجع نطاق الآيات لعرض معاينة صحيحة.';
    }
    if (_previewIsExact) {
      return 'معاينة حية: إطار فعلي من التصدير للآية $_fromVerse — النص والخلفية والشعار كما ستظهر في الفيديو.';
    }
    return 'جارٍ تحديث المعاينة الحية للآية $_fromVerse من التصدير الفعلي…';
  }

  Widget _buildPreview(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPreviewFrame(theme),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                _previewDescription,
                style: theme.textTheme.bodySmall,
              ),
            ),
            TextButton.icon(
              onPressed: _canExpandPreview ? _showExpandedPreview : null,
              icon: const Icon(Icons.fullscreen_rounded, size: 19),
              label: const Text('تكبير المعاينة'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPreviewFrame(ThemeData theme, {bool showBadge = true}) {
    final previewVerse = _safePreviewVerse();
    final exact = _previewIsExact;
    return GoldCard(
      margin: EdgeInsets.zero,
      borderRadius: BorderRadius.circular(20),
      child: AspectRatio(
        aspectRatio: _options.aspectRatio.ratio,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final previewShortSide = math.min(
              constraints.maxWidth,
              constraints.maxHeight,
            );
            // Same unit as the export renderer (1080 reference), so the
            // instant widget approximation and the rendered frame agree
            // on font, margins, panel padding/radius and branding size.
            final unit = previewShortSide / 1080;
            final previewFont = _options.fontSize * unit;
            final alignmentY = (_options.position * 2 - 1).clamp(-0.9, 0.9);
            final panel = Container(
              padding: EdgeInsets.symmetric(
                horizontal: _options.panelPadding.clamp(0, 96) * unit,
                vertical: _options.panelPadding.clamp(0, 96) * unit * 0.75,
              ),
              decoration: _options.panelVisible
                  ? BoxDecoration(
                      color: _options.panelColor.withValues(
                        alpha: _options.panelOpacity.clamp(0, 1),
                      ),
                      borderRadius: BorderRadius.circular(36 * unit),
                    )
                  : null,
              child: QuranVideoCaptionPreview(
                verse: previewVerse ?? '',
                options: _options,
                fontSize: previewFont,
              ),
            );
            return Stack(
              fit: StackFit.expand,
              children: [
                if (exact)
                  Image.file(
                    File(_livePreviewPath!),
                    key: ValueKey(_livePreviewPath),
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stack) =>
                        _buildPreviewBackground(theme),
                  )
                else ...[
                  _buildPreviewBackground(theme),
                  if (_hasPreviewBackground &&
                      !_isPreparingBackgroundPreview &&
                      previewVerse != null) ...[
                    Align(
                      alignment: Alignment(0, alignmentY),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 42 * unit),
                        child: _options.panelFitToText
                            ? IntrinsicWidth(child: panel)
                            : SizedBox(width: double.infinity, child: panel),
                      ),
                    ),
                    if (_options.showBranding) _buildBrandingPreview(unit),
                  ] else if (_hasPreviewBackground &&
                      !_isPreparingBackgroundPreview)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'أدخل نطاق آيات صحيحًا لعرض النص الذي سيُصدَّر.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: AppTokens.white,
                          ),
                        ),
                      ),
                    ),
                ],
                if (_isPreparingBackgroundPreview)
                  const Center(
                    child: CircularProgressIndicator(color: AppTokens.white),
                  ),
                if (showBadge && _hasPreviewBackground && previewVerse != null)
                  PositionedDirectional(
                    top: 8,
                    start: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTokens.warmBlack.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: AppTokens.goldFrame.withValues(alpha: 0.8),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isRenderingLivePreview) ...[
                            const SizedBox(
                              width: 11,
                              height: 11,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.6,
                                color: AppTokens.goldLight,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Text(
                            exact
                                ? 'معاينة فعلية من التصدير'
                                : 'جارٍ تحديث المعاينة…',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: AppTokens.goldLight,
                              fontFamily: AppConsts.expoArabic,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Widget twin of the rendered branding pill (same proportions and
  /// colours as QuranVideoCaptionOverlayRenderer.renderBranding);
  /// shown only until the exact frame replaces the approximation.
  Widget _buildBrandingPreview(double unit) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.only(bottom: 44 * unit),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: 26 * unit,
              vertical: 14 * unit,
            ),
            decoration: BoxDecoration(
              color: AppTokens.warmBlack.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: AppTokens.goldFrame.withValues(alpha: 0.85),
                width: math.max(1, 2 * unit),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/images/logo.png',
                  width: 52 * unit,
                  height: 52 * unit,
                  fit: BoxFit.contain,
                ),
                SizedBox(width: 14 * unit),
                Text(
                  'صُنع بواسطة تطبيق عباد الرحمن',
                  style: TextStyle(
                    color: AppTokens.goldLight,
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 30 * unit,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPreviewBackground(ThemeData theme) {
    if (_backgroundPath != null &&
        _backgroundType == QuranVideoBackgroundType.image) {
      return Image.file(
        File(_backgroundPath!),
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) =>
            _emptyPreviewBackground('تعذر تحميل الصورة المختارة.', theme),
      );
    }
    if (_videoPreviewPath != null &&
        _backgroundType == QuranVideoBackgroundType.video) {
      return Image.file(
        File(_videoPreviewPath!),
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) =>
            _emptyPreviewBackground('تعذر تحميل إطار الفيديو.', theme),
      );
    }
    return _emptyPreviewBackground(
      _isPreparingBackgroundPreview
          ? 'جارٍ تجهيز معاينة الفيديو…'
          : 'اختر خلفية لعرض المعاينة الفعلية.',
      theme,
    );
  }

  Widget _emptyPreviewBackground(String message, ThemeData theme) {
    return ColoredBox(
      color: AppTokens.cFF111111,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppTokens.white.withValues(alpha: 0.7),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showExpandedPreview() async {
    if (!_canExpandPreview) return;
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    final previewWidth = math.min(
      size.width - 48,
      size.height * 0.65 * _options.aspectRatio.ratio,
    );
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'معاينة قبل التصدير',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق المعاينة',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: previewWidth,
                child: _buildPreviewFrame(theme, showBadge: false),
              ),
              const SizedBox(height: 8),
              Text(
                'الآية $_fromVerse من سورة ${quranSurahs[_surahNumber - 1]} · النص والألوان والموضع كما ستظهر في الفيديو.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _safePreviewVerse() {
    if (_fromVerse < 1 ||
        _fromVerse > _verseCount ||
        _toVerse < _fromVerse ||
        _toVerse > _verseCount) {
      return null;
    }
    try {
      return quran.getVerse(_surahNumber, _fromVerse);
    } catch (_) {
      return null;
    }
  }

  Widget _buildBackgroundControls(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MetallicSegmentedButton<QuranVideoBackgroundType>(
          segments: const [
            ButtonSegment(
              value: QuranVideoBackgroundType.image,
              icon: Icon(Icons.image_outlined),
              label: Text('صورة'),
            ),
            ButtonSegment(
              value: QuranVideoBackgroundType.video,
              icon: Icon(Icons.movie_outlined),
              label: Text('فيديو'),
            ),
          ],
          selected: {_backgroundType},
          onSelectionChanged: _isExporting
              ? null
              : (selection) {
                  _backgroundPreviewRequest++;
                  setState(() {
                    _backgroundType = selection.first;
                    _backgroundPath = null;
                    _livePreviewPath = null;
                    _renderedPreviewSignature = null;
                    _videoPreviewPath = null;
                    _isPreparingBackgroundPreview = false;
                    _result = null;
                  });
                },
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _isExporting ? null : _pickBackground,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(
            _backgroundPath == null
                ? (_backgroundType == QuranVideoBackgroundType.image
                      ? 'اختيار صورة'
                      : 'اختيار مقطع فيديو')
                : 'تغيير الخلفية',
          ),
        ),
        if (_backgroundPath != null) ...[
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(
                  p.basename(_backgroundPath!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                  textDirection: TextDirection.ltr,
                ),
              ),
              IconButton(
                tooltip: 'إزالة الخلفية',
                visualDensity: VisualDensity.compact,
                onPressed: _isExporting
                    ? null
                    : () {
                        _backgroundPreviewRequest++;
                        setState(() {
                          _backgroundPath = null;
                          _livePreviewPath = null;
                          _renderedPreviewSignature = null;
                          _videoPreviewPath = null;
                          _isPreparingBackgroundPreview = false;
                          _result = null;
                        });
                      },
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ],
        if (_backgroundType == QuranVideoBackgroundType.video)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'سيُستبدل صوت المقطع بصوت التلاوة، ولن يُدمج الصوتان.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildQuranControls(ThemeData theme) {
    final modes = <QuranVideoDisplayMode>[
      QuranVideoDisplayMode.ayahByAyah,
      if (_hasWordTiming) ...[
        QuranVideoDisplayMode.wordHighlight,
        QuranVideoDisplayMode.wordReveal,
      ],
    ];
    if (!modes.contains(_options.displayMode)) {
      _options = _options.copyWith(
        displayMode: QuranVideoDisplayMode.ayahByAyah,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<ReciterAudioModel>(
          alignment: AlignmentDirectional.center,
          initialValue: _reciter,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'القارئ',
            border: OutlineInputBorder(),
          ),
          items: _reciters
              .map(
                (reciter) => DropdownMenuItem(
                  value: reciter,
                  child: Text(
                    '${reciter.displayName} — ${reciter.style}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: _isExporting
              ? null
              : (value) {
                  if (value == null) return;
                  setState(() {
                    _reciter = value;
                    _result = null;
                    if (!value.supportsWordByWord) {
                      _options = _options.copyWith(
                        displayMode: QuranVideoDisplayMode.ayahByAyah,
                      );
                    }
                  });
                },
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<int>(
          alignment: AlignmentDirectional.center,
          initialValue: _surahNumber,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'السورة',
            border: OutlineInputBorder(),
          ),
          items: List<DropdownMenuItem<int>>.generate(
            quranSurahs.length,
            (index) => DropdownMenuItem(
              value: index + 1,
              child: Text('سورة ${quranSurahs[index]}'),
            ),
          ),
          onChanged: _isExporting
              ? null
              : (value) {
                  if (value == null) return;
                  setState(() {
                    _surahNumber = value;
                    _fromVerseController.text = '1';
                    _toVerseController.text = quran
                        .getVerseCount(value)
                        .clamp(1, 7)
                        .toString();
                    _result = null;
                  });
                },
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _fromVerseController,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                enabled: !_isExporting,
                decoration: const InputDecoration(
                  labelText: 'من الآية',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _result = null),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _toVerseController,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                enabled: !_isExporting,
                decoration: const InputDecoration(
                  labelText: 'إلى الآية',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _result = null),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<QuranVideoDisplayMode>(
          alignment: AlignmentDirectional.center,
          initialValue: _options.displayMode,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'طريقة ظهور الآيات',
            border: OutlineInputBorder(),
          ),
          items: modes
              .map(
                (mode) => DropdownMenuItem(
                  value: mode,
                  child: Text(_displayModeLabel(mode)),
                ),
              )
              .toList(),
          onChanged: _isExporting
              ? null
              : (value) {
                  if (value != null) {
                    setState(() {
                      _options = _options.copyWith(displayMode: value);
                      _result = null;
                    });
                  }
                },
        ),
        if (!_hasWordTiming)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'يتوفر التظليل كلمة بكلمة فقط للقراء الذين لديهم بيانات توقيت الكلمات؛ هذا القارئ يدعم العرض آية بآية.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.secondary,
              ),
            ),
          ),
      ],
    );
  }

  String _displayModeLabel(QuranVideoDisplayMode mode) => switch (mode) {
    QuranVideoDisplayMode.ayahByAyah => 'إظهار آية كاملة في كل مرة',
    QuranVideoDisplayMode.wordHighlight =>
      'الآية كاملة مع تظليل الكلمة المقروءة',
    QuranVideoDisplayMode.wordReveal => 'إظهار كلمة واحدة بالتتابع',
  };

  Widget _controlGroupTitle(ThemeData theme, String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          fontFamily: AppConsts.expoArabic,
          fontWeight: FontWeight.bold,
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }

  void _updateOptions(QuranVideoExportOptions options) {
    setState(() {
      _options = options;
      _result = null;
    });
  }

  Widget _buildTextControls(ThemeData theme) {
    final o = _options;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _controlGroupTitle(theme, 'النص'),
        Text('حجم الخط: ${o.fontSize}', style: theme.textTheme.bodyMedium),
        Slider(
          min: 28,
          max: 76,
          divisions: 24,
          value: o.fontSize.toDouble().clamp(28, 76),
          label: o.fontSize.toString(),
          onChanged: _isExporting
              ? null
              : (value) => _updateOptions(o.copyWith(fontSize: value.round())),
        ),
        Text(
          'موضع النص: ${(100 * o.position).round()}٪ من أعلى الإطار',
          style: theme.textTheme.bodyMedium,
        ),
        Slider(
          min: 0.22,
          max: 0.86,
          divisions: 32,
          value: o.position.clamp(0.22, 0.86),
          onChanged: _isExporting
              ? null
              : (value) => _updateOptions(o.copyWith(position: value)),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _isExporting
                  ? null
                  : () => _chooseColor(
                      title: 'لون النص',
                      initialColor: o.textColor,
                      onSelected: (color) =>
                          _options = _options.copyWith(textColor: color),
                    ),
              icon: _colorDot(o.textColor),
              label: const Text('لون النص'),
            ),
            OutlinedButton.icon(
              onPressed: _isExporting
                  ? null
                  : () => _chooseColor(
                      title: 'لون التظليل',
                      initialColor: o.highlightColor,
                      onSelected: (color) =>
                          _options = _options.copyWith(highlightColor: color),
                    ),
              icon: _colorDot(o.highlightColor),
              label: const Text('لون التظليل'),
            ),
          ],
        ),
        MetallicSwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('تظليل الآية أو الكلمة النشطة'),
          value: o.showHighlight,
          onChanged: _isExporting
              ? null
              : (value) => _updateOptions(o.copyWith(showHighlight: value)),
        ),
        const Divider(height: 20),
        _controlGroupTitle(theme, 'خلفية الآية'),
        MetallicSwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('خلفية خلف نص الآية'),
          value: o.showTextPanel,
          onChanged: _isExporting
              ? null
              : (value) => _updateOptions(o.copyWith(showTextPanel: value)),
        ),
        if (o.showTextPanel) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: _isExporting
                  ? null
                  : () => _chooseColor(
                      title: 'لون خلفية الآية',
                      initialColor: o.panelColor,
                      onSelected: (color) =>
                          _options = _options.copyWith(panelColor: color),
                    ),
              icon: _colorDot(o.panelColor),
              label: const Text('لون الخلفية'),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'شفافية الخلفية: ${(100 * o.panelOpacity).round()}٪',
            style: theme.textTheme.bodyMedium,
          ),
          Slider(
            min: 0,
            max: 1,
            divisions: 20,
            value: o.panelOpacity.clamp(0, 1),
            label: '${(100 * o.panelOpacity).round()}٪',
            onChanged: _isExporting
                ? null
                : (value) => _updateOptions(o.copyWith(panelOpacity: value)),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('بدون خلفية', style: theme.textTheme.bodySmall),
              Text('خفيفة جدًا', style: theme.textTheme.bodySmall),
              Text('كاملة', style: theme.textTheme.bodySmall),
            ],
          ),
          MetallicSwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('عرض الخلفية على قدّ النص'),
            subtitle: const Text('بدونها تمتد الخلفية بعرض الإطار كله'),
            value: o.panelFitToText,
            onChanged: _isExporting
                ? null
                : (value) => _updateOptions(o.copyWith(panelFitToText: value)),
          ),
          Text(
            'الحشوة حول النص: ${o.panelPadding.round()}',
            style: theme.textTheme.bodyMedium,
          ),
          Slider(
            min: 0,
            max: 72,
            divisions: 18,
            value: o.panelPadding.clamp(0, 72),
            label: o.panelPadding.round().toString(),
            onChanged: _isExporting
                ? null
                : (value) => _updateOptions(o.copyWith(panelPadding: value)),
          ),
        ],
        const Divider(height: 20),
        _controlGroupTitle(theme, 'الشعار'),
        MetallicSwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('الشعار و«صُنع بواسطة تطبيق عباد الرحمن»'),
          subtitle: const Text('يظهر أسفل الفيديو في المعاينة والتصدير'),
          value: o.showBranding,
          onChanged: _isExporting
              ? null
              : (value) => _updateOptions(o.copyWith(showBranding: value)),
        ),
      ],
    );
  }

  Widget _colorDot(Color color) => Container(
    width: 20,
    height: 20,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: AppTokens.black.withValues(alpha: 0.26)),
    ),
  );

  Future<void> _chooseColor({
    required String title,
    required Color initialColor,
    required ValueChanged<Color> onSelected,
  }) async {
    var selectedColor = initialColor;
    final color = await showDialog<Color>(
      context: context,
      builder: (dialogContext) => GoldAlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: selectedColor,
            onColorChanged: (value) => selectedColor = value,
            enableAlpha: false,
            labelTypes: const [],
            pickerAreaHeightPercent: 0.72,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('إلغاء'),
          ),
          MetallicButton(
            onPressed: () => Navigator.of(dialogContext).pop(selectedColor),
            child: const Text('اختيار'),
          ),
        ],
      ),
    );
    if (color == null || !mounted) return;
    setState(() {
      onSelected(color);
      _result = null;
    });
  }

  Widget _buildOutputControls(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<QuranVideoAspectRatio>(
          alignment: AlignmentDirectional.center,
          initialValue: _options.aspectRatio,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'أبعاد الفيديو',
            border: OutlineInputBorder(),
          ),
          items: QuranVideoAspectRatio.values
              .map(
                (ratio) =>
                    DropdownMenuItem(value: ratio, child: Text(ratio.label)),
              )
              .toList(),
          onChanged: _isExporting
              ? null
              : (value) {
                  if (value != null) {
                    setState(() {
                      _options = _options.copyWith(aspectRatio: value);
                      _result = null;
                    });
                  }
                },
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<QuranVideoResolution>(
          alignment: AlignmentDirectional.center,
          initialValue: _options.resolution,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'الدقة والضغط',
            border: OutlineInputBorder(),
          ),
          items: QuranVideoResolution.values
              .map(
                (resolution) => DropdownMenuItem(
                  value: resolution,
                  child: Text(resolution.label),
                ),
              )
              .toList(),
          onChanged: _isExporting
              ? null
              : (value) {
                  if (value != null) {
                    setState(() {
                      _options = _options.copyWith(resolution: value);
                      _result = null;
                    });
                  }
                },
        ),
        const SizedBox(height: 8),
        Text(
          'تصدير MP4 بترميز H.264 مُسرّع، صوت AAC للتلاوة فقط، وتحجيم يحافظ على إطار الخلفية. 1080p افتراضيًا بجودة متوازنة لتقليل الحجم.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildExportFooter(ThemeData theme, Color primary) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_progress != null && _isExporting) ...[
              LinearProgressIndicator(value: _progress!.fraction),
              const SizedBox(height: 7),
              Text(
                _progress!.message,
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
            ],
            SizedBox(
              width: double.infinity,
              child: MetallicButton.icon(
                onPressed: _isExporting
                    ? _cancelExport
                    : _isPreparingBackgroundPreview
                    ? null
                    : _startExport,
                icon: _isPreparingBackgroundPreview
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        _isExporting
                            ? Icons.cancel_outlined
                            : Icons.movie_creation_outlined,
                      ),
                label: Text(
                  _isExporting
                      ? 'إلغاء التصدير'
                      : _isPreparingBackgroundPreview
                      ? 'جارٍ تجهيز المعاينة…'
                      : 'إنشاء الفيديو',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: _isExporting
                      ? theme.colorScheme.error
                      : primary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard(ThemeData theme) {
    final result = _result!;
    final sizeMb = result.fileSizeBytes / (1024 * 1024);
    return _sectionCard(
      theme,
      icon: Icons.check_circle_outline_rounded,
      title: 'الفيديو جاهز',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${_formatDuration(result.durationMs)} · ${sizeMb.toStringAsFixed(1)} MB · MP4',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _showResultDialog,
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('إظهار نافذة الحفظ والمشاركة'),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isSaving ? null : _saveToGallery,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_rounded),
                  label: const Text('حفظ في المعرض'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _shareVideo,
                  icon: const Icon(Icons.share_rounded),
                  label: const Text('مشاركة'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Share/save window after export. Barrier tap and system back do
  /// NOT dismiss it; only the explicit close buttons do, and saving
  /// or sharing leaves it open so the user can do both.
  Future<void> _showResultDialog() async {
    final result = _result;
    if (result == null || !mounted) return;
    final sizeMb = result.fileSizeBytes / (1024 * 1024);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope<Object?>(
        canPop: false,
        child: StatefulBuilder(
          builder: (context, setDialogState) {
            final theme = Theme.of(context);
            return GoldAlertDialog(
              title: Row(
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('الفيديو جاهز')),
                  IconButton(
                    tooltip: 'إغلاق',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_livePreviewPath != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.file(
                        File(_livePreviewPath!),
                        height: 240,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stack) =>
                            const SizedBox.shrink(),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Text(
                    '${_formatDuration(result.durationMs)} · ${sizeMb.toStringAsFixed(1)} MB · MP4',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'احفظه في المعرض أو شاركه؛ النافذة تبقى مفتوحة حتى تغلقها بنفسك.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('إغلاق'),
                ),
                OutlinedButton.icon(
                  onPressed: _isSaving
                      ? null
                      : () async {
                          setDialogState(() {});
                          await _saveToGallery();
                          if (dialogContext.mounted) setDialogState(() {});
                        },
                  icon: _isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_rounded),
                  label: const Text('حفظ في المعرض'),
                ),
                MetallicButton.icon(
                  onPressed: () async {
                    await _shareVideo();
                    if (dialogContext.mounted) setDialogState(() {});
                  },
                  icon: const Icon(Icons.share_rounded),
                  label: const Text('مشاركة'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _pickBackground() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: _backgroundType == QuranVideoBackgroundType.image
            ? FileType.image
            : FileType.video,
        allowMultiple: false,
        withData: false,
      );
      if (result == null || result.files.isEmpty) {
        AppLogger.logEvent('QuranVideo', 'background_pick_finished', {
          'outcome': 'cancelled',
        });
        return;
      }
      final path = result.files.single.path;
      if (path == null || !await File(path).exists()) {
        AppLogger.logEvent('QuranVideo', 'background_pick_failed', {
          'reason': 'picked_file_unavailable',
        });
        _showMessage(
          'تعذر الوصول إلى الملف المختار. اختر ملفًا محفوظًا على الجهاز.',
        );
        return;
      }
      // Work on an app-cache copy behind .nomedia: using the picked
      // path directly made the background image reappear in the
      // gallery on every pick/export cycle.
      final cachedPath = await _backgroundPreviewService.cachePickedBackground(
        path,
      );
      if (!mounted) return;
      final selectedType = _backgroundType;
      final previewRequest = ++_backgroundPreviewRequest;
      setState(() {
        _backgroundPath = cachedPath;
        _livePreviewPath = null;
        _videoPreviewPath = null;
        _isPreparingBackgroundPreview =
            selectedType == QuranVideoBackgroundType.video;
        _result = null;
      });
      if (selectedType == QuranVideoBackgroundType.video) {
        try {
          final thumbnailPath = await _backgroundPreviewService
              .createVideoThumbnail(cachedPath);
          if (!mounted || previewRequest != _backgroundPreviewRequest) return;
          setState(() {
            _videoPreviewPath = thumbnailPath;
            _isPreparingBackgroundPreview = false;
          });
        } catch (e, stack) {
          AppLogger.logFailure(
            'QuranVideo',
            'background_thumbnail_failed',
            e,
            stack,
          );
          if (!mounted || previewRequest != _backgroundPreviewRequest) return;
          setState(() {
            _backgroundPath = null;
            _videoPreviewPath = null;
            _isPreparingBackgroundPreview = false;
          });
          _showMessage(
            'تعذر تجهيز معاينة لهذا المقطع. اختر فيديو آخر قبل التصدير.',
          );
        }
      }
    } catch (e, stack) {
      AppLogger.logFailure('QuranVideo', 'background_pick_failed', e, stack);
      _showMessage(
        'لم أتمكن من فتح ملف الخلفية. حاول اختيار صورة أو فيديو آخر.',
      );
    }
  }

  Future<void> _startExport() async {
    final fromVerse = _fromVerse;
    final toVerse = _toVerse;
    if (_backgroundPath == null) {
      _showMessage('اختر صورة أو فيديو للخلفية أولًا.');
      return;
    }
    if (_isPreparingBackgroundPreview ||
        (_backgroundType == QuranVideoBackgroundType.video &&
            _videoPreviewPath == null)) {
      _showMessage('انتظر ظهور معاينة الخلفية قبل تصدير الفيديو.');
      return;
    }
    if (fromVerse < 1 || toVerse < fromVerse || toVerse > _verseCount) {
      _showMessage('أدخل نطاق آيات صحيحًا من 1 إلى $_verseCount.');
      return;
    }
    if (_options.displayMode != QuranVideoDisplayMode.ayahByAyah &&
        !_reciter.supportsWordByWord) {
      _showMessage('التظليل كلمة بكلمة غير متاح لهذا القارئ.');
      return;
    }
    // The main preview already shows a real export frame; if a change
    // is still debouncing, render it now so what is on screen during
    // the encode is exactly what is being encoded. Best effort only.
    _previewDebounce?.cancel();
    final signature = _previewSignature;
    if (signature != null && signature != _renderedPreviewSignature) {
      await _renderMainPreview(signature);
      if (!mounted) return;
    }
    setState(() {
      _isExporting = true;
      _progress = const QuranVideoExportProgress(
        fraction: 0.02,
        message: 'جارٍ بدء التصدير…',
      );
      _result = null;
    });
    try {
      final result = await _exportService.export(
        reciter: _reciter,
        surahNumber: _surahNumber,
        fromVerse: fromVerse,
        toVerse: toVerse,
        backgroundPath: _backgroundPath!,
        backgroundType: _backgroundType,
        options: _options,
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress);
        },
      );
      if (!mounted) return;
      setState(() => _result = result);
      // Persistent share/save window: stays until the user closes it
      // explicitly (saving/sharing does not dismiss it).
      await _showResultDialog();
    } on QuranVideoExportException catch (error) {
      AppLogger.logEvent('QuranVideo', 'export_ui_failed', {
        'reason': 'export_exception',
      });
      if (mounted) _showMessage(error.message);
    } catch (e, stack) {
      AppLogger.logFailure('QuranVideo', 'export_ui_failed', e, stack);
      if (mounted) _showMessage('حدث خطأ أثناء التصدير. حاول مرة أخرى.');
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _cancelExport() async {
    await _exportService.cancel();
    if (mounted) _showMessage('جارٍ إيقاف التصدير…');
  }

  Future<void> _saveToGallery() async {
    final result = _result;
    if (result == null) return;
    setState(() => _isSaving = true);
    try {
      var hasAccess = await Gal.hasAccess(toAlbum: true);
      if (!hasAccess) hasAccess = await Gal.requestAccess(toAlbum: true);
      if (!hasAccess) {
        AppLogger.logEvent('QuranVideo', 'export_save_finished', {
          'outcome': 'permission_denied',
        });
        _showMessage(
          'لم تُمنح صلاحية حفظ الفيديو في المعرض. يمكنك مشاركته بدلًا من ذلك.',
        );
        return;
      }
      await Gal.putVideo(result.path, album: 'عباد الرحمن');
      AppLogger.logEvent('QuranVideo', 'export_save_finished', {
        'outcome': 'success',
      });
      _showMessage('تم حفظ الفيديو في المعرض.');
    } catch (e, stack) {
      AppLogger.logFailure('QuranVideo', 'export_save_failed', e, stack);
      _showMessage(
        'تعذر حفظ الفيديو في المعرض؛ جرّب مشاركته أو تحقق من الإذن.',
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _shareVideo() async {
    final result = _result;
    if (result == null) return;
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(result.path)],
          text: 'فيديو تلاوة قرآنية من تطبيق عباد الرحمن',
        ),
      );
      AppLogger.logEvent('QuranVideo', 'export_share_finished', {
        'outcome': 'success',
      });
    } catch (e, stack) {
      AppLogger.logFailure('QuranVideo', 'export_share_failed', e, stack);
      _showMessage('تعذرت مشاركة الفيديو.');
    }
  }

  String _formatDuration(int milliseconds) {
    final duration = Duration(milliseconds: milliseconds);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  void _showMessage(String message) {
    if (!mounted) return;
    GoldToast.show(
      context,
      message,
      variant: message.contains('تعذر') || message.contains('فشل')
          ? GoldPopupVariant.error
          : GoldPopupVariant.success,
    );
  }
}
