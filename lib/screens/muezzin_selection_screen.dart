import 'dart:io';
import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/helpers/background_resource_download_service.dart';
import 'package:ibad_al_rahmann/widgets/app_skeleton.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/services/muezzin_catalog_service.dart';

class MuezzinSelectionScreen extends StatefulWidget {
  final String? prefsKey; // If null, sets Global Default
  final String? title;

  const MuezzinSelectionScreen({super.key, this.prefsKey, this.title});

  @override
  State<MuezzinSelectionScreen> createState() => _MuezzinSelectionScreenState();
}

class _MuezzinSelectionScreenState extends State<MuezzinSelectionScreen> {
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _selectedMuezzinId;
  String? _playingMuezzinId;
  String? _loadingMuezzinId; // For buffering state
  final Map<String, double> _downloadProgress =
      {}; // ID -> Progress (0.0 - 1.0)
  Set<String> _downloadedIds = {}; // Local cached IDs

  late List<Map<String, dynamic>> _filteredData;
  String? _localPath;

  // Sounds that are already built into the app's res/raw folder.
  // full_adhan_makkah/madina and takbeer_makkah/madina were listed
  // here but are NOT in res/raw, and their download URLs 404
  // (verified 2026-12-18): selecting them silently fell back to a
  // generic tone. They are unavailable (below) until real files exist.
  final Set<String> _builtInIds = {
    'nafis',
    'eid_takbeerat',
    'iqama',
    'sabah',
    'masaa',
    'saly_3ala_mo7amad',
  };

  // No built-in file and no downloadable file: hide from the catalog
  // and block selection honestly instead of pretending they work.
  static const Set<String> _unavailableIds = {
    'full_adhan_makkah',
    'full_adhan_madina',
    'takbeer_makkah',
    'takbeer_madina',
  };

  List<Map<String, dynamic>> _withoutUnavailable(
    List<Map<String, dynamic>> categories,
  ) {
    return [
      for (final cat in categories)
        {
          ...cat,
          'muezzins': [
            for (final m in (cat['muezzins'] as List? ?? []))
              if (!_unavailableIds.contains((m as Map)['id'])) m,
          ],
        },
    ].where((cat) => (cat['muezzins'] as List).isNotEmpty).toList();
  }

  static const String _baseUrl =
      'https://raw.githubusercontent.com/yousofahmad/ibad-alrahman-features/main/';

  // --- THE DATA (Strictly as requested) ---
  List<Map<String, dynamic>> muezzinData = [
    {
      "category": "أذان افتراضي (الشيخ أحمد النفيس)",
      "muezzins": [
        {"name": "أحمد النفيس (الرئيسي)", "id": "nafis"},
      ],
    },
    // 1. Famous Reciters (Egypt & Gulf)
    {
      "category": "قراء ومشاهير (مصر والخليج)",
      "muezzins": [
        {"name": "مشاري راشد العفاسي (1)", "id": "mishary"},
        {"name": "مشاري راشد العفاسي (2)", "id": "mishary_2"},
        {"name": "عبد الباسط عبد الصمد (1)", "id": "abdulbasit"},
        {"name": "عبد الباسط عبد الصمد (2)", "id": "abdulbasit_2"},
        {"name": "عبد الباسط (العشاء)", "id": "abdulbasit_isha"},
        {"name": "عبد الباسط (القاهرة)", "id": "abdulbasit_cairo"},
        {"name": "محمد رفعت", "id": "rifat"},
        {"name": "محمود علي البنا", "id": "banna"},
        {"name": "مصطفى اسماعيل", "id": "mustafa_ismail"},
        {"name": "أبو العينين شعيشع", "id": "shaisha"},
        {"name": "محمود خليل الحصري", "id": "hussary"},
        {"name": "محمد صديق المنشاوي (1)", "id": "minshawi"},
        {"name": "محمد صديق المنشاوي (2)", "id": "minshawi_2"},
        {"name": "أحمد نعينع (القاهرة)", "id": "naina_cairo"},
        {"name": "السيد متولي العال", "id": "metwalli"},
        {"name": "أحمد نواف", "id": "nawaf"},
      ],
    },
    // 2. Haram Makki (Makkah)
    {
      "category": "مؤذني الحرم المكي",
      "muezzins": [
        {"name": "علي أحمد ملا (شيخ المؤذنين)", "id": "mulla"},
        {"name": "محمد رمل", "id": "raml"},
        {"name": "أذان مكة (16)", "id": "makkah_16"},
        {"name": "أذان مكة (19)", "id": "makkah_19"},
        {"name": "أذان مكة (20)", "id": "makkah_20"},
        {"name": "أذان مكة (قديم 1)", "id": "makkah_3"},
        {"name": "أذان مكة (قديم 2)", "id": "makkah_4"},
        {"name": "مهدي البيشي", "id": "bishi"},
        {"name": "عبد الرزاق صالح", "id": "saleh"},
      ],
    },
    // 3. Haram Madani (Madinah)
    {
      "category": "مؤذني الحرم المدني",
      "muezzins": [
        {"name": "أذان المدينة (18)", "id": "madinah_18"},
        {"name": "أذان المدينة (رئيسي)", "id": "madinah"},
        {"name": "أذان المدينة (2)", "id": "madinah_2"},
        {"name": "عبد المجيد السريحي", "id": "surayhi"}, // If file exists
      ],
    },
    // 4. International (Al-Aqsa & World)
    {
      "category": "المسجد الأقصى والعالم",
      "muezzins": [
        {"name": "أذان القدس", "id": "quds"},
        {"name": "ناجي قزاز (الأقصى 1)", "id": "aqsa_qazzaz"},
        {"name": "ناجي قزاز (الأقصى 2)", "id": "aqsa_qazzaz_2"},
        {"name": "تركيا (1)", "id": "turkey_1"},
        {"name": "تركيا (2)", "id": "turkey_2"},
        {"name": "حسين ايرك (تركيا)", "id": "duman"},
        {"name": "سوريا", "id": "syria"},
        {"name": "الجزائر", "id": "algeria"},
        {"name": "تونس", "id": "tunisia"},
        {"name": "الكويت", "id": "kuwait_3"},
        {"name": "دبي", "id": "dubai"},
        {"name": "مسقط (عمان)", "id": "oman"},
        {"name": "الهند", "id": "india"},
        {"name": "باكستان", "id": "pakistan"},
        {"name": "إندونيسيا", "id": "indonesia"},
        {"name": "ماليزيا", "id": "malaysia"},
        {"name": "بروني (1)", "id": "brunei_1"},
        {"name": "جزر المالديف", "id": "maldives"},
      ],
    },
    // 5. Fajr & Takbeerat
    {
      "category": "أذان الفجر وتكبيرات",
      "muezzins": [
        {"name": "تكبيرات العيد", "id": "takbeer_eid"},
        {"name": "أذان الفجر (مكة)", "id": "fajr_makkah"},
        {"name": "أذان الفجر (المدينة)", "id": "fajr_madinah"},
        {"name": "أذان الفجر (مصر)", "id": "fajr_egypt"},
        {"name": "أذان الفجر (القدس)", "id": "fajr_quds"},
        {"name": "أذان الفجر (الكويت)", "id": "fajr_kuwait_1"},
        {"name": "أذان الفجر (مشاري 1)", "id": "fajr_mishary_1"},
        {"name": "أذان الفجر (مشاري 2)", "id": "fajr_mishary_2"},
        {
          "name": "أذان الفجر (عبد الباسط)",
          "id": "fajr_abdulbasit",
        }, // If renamed from generic
      ],
    },
    // 6. Others (Generic)
    {
      "category": "مؤذني جامع الراجحي ومنوعات",
      "muezzins": [
        {"name": "جامع الراجحي (1)", "id": "rajhi"},
        {"name": "جامع الراجحي (2)", "id": "rajhi_2"},
        {"name": "حمزة الحلبية", "id": "halabiya"},
        {"name": "أحمد العمادي (قطر)", "id": "emadi"},
        {"name": "زهير طارش", "id": "taresh"},
        {"name": "عجمان", "id": "ajman"},
        {"name": "جورجيا", "id": "georgia"},
      ],
    },
  ];

  void _onCatalogChanged() {
    final remote = MuezzinCatalogService.categoriesNotifier.value;
    if (!mounted || remote.isEmpty) return;
    setState(() {
      muezzinData = _withoutUnavailable(
        List<Map<String, dynamic>>.from(remote),
      );
      _filteredData = List.from(muezzinData);
    });
    _checkDownloads();
  }

  @override
  void initState() {
    super.initState();
    MuezzinCatalogService.loadCachedCatalog();
    final cached = MuezzinCatalogService.categoriesNotifier.value;
    if (cached.isNotEmpty) {
      muezzinData = _withoutUnavailable(
        List<Map<String, dynamic>>.from(cached),
      );
    }
    _filteredData = List.from(muezzinData);
    MuezzinCatalogService.categoriesNotifier.addListener(_onCatalogChanged);
    _initValues();
    _fetchRemoteData();
  }

  Future<void> _fetchRemoteData() async {
    await MuezzinCatalogService.fetchCatalog();
    _onCatalogChanged();
  }

  Future<void> _initValues() async {
    final dir = await getApplicationSupportDirectory();
    final adhanDir = Directory("${dir.path}/adhans");
    if (!await adhanDir.exists()) {
      await adhanDir.create(recursive: true);
    }
    setState(() => _localPath = adhanDir.path);

    await _checkDownloads();
    await _loadSelection();
  }

  Future<void> _checkDownloads() async {
    if (_localPath == null) return;
    final Set<String> downloaded = {};

    // Check all muezzins
    for (var cat in muezzinData) {
      for (var m in (cat['muezzins'] as List)) {
        final id = m['id'];
        final file = File("$_localPath/$id.mp3");
        if (await file.exists()) {
          downloaded.add(id);
        }
      }
    }

    if (mounted) {
      setState(() => _downloadedIds = downloaded);
    }
  }

  Future<void> _loadSelection() async {
    final prefs = CacheHelper.prefs;
    setState(() {
      if (widget.prefsKey != null) {
        // Load specific prayer sound
        _selectedMuezzinId = prefs.getString(widget.prefsKey!);
      } else {
        // Load global default
        _selectedMuezzinId = prefs.getString('adhan_muezzin_id') ?? 'nafis';
      }
    });
  }

  Future<void> _saveSelection(String id) async {
    if (_unavailableIds.contains(id)) {
      if (mounted) {
        GoldToast.show(
          context,
          "هذا الصوت غير متاح حاليًا",
          variant: GoldPopupVariant.info,
        );
      }
      return;
    }
    // ── Rule 2: Selection Guard ──
    // Built-in sounds are always available
    if (!_builtInIds.contains(id)) {
      final file = File("$_localPath/$id.mp3");
      if (!file.existsSync()) {
        // File not downloaded — block selection
        if (mounted) {
          GoldToast.show(
            context,
            "برجاء تحميل الملف الصوتي أولاً",
            variant: GoldPopupVariant.info,
          );
        }
        return;
      }
    }

    final prefs = CacheHelper.prefs;

    if (widget.prefsKey != null) {
      await prefs.setString(widget.prefsKey!, id);
    } else {
      await prefs.setString('adhan_muezzin_id', id);
      // Write BOTH casings: native reads adhan_sound_<Name>
      // (capitalised), older Dart display code reads lowercase.
      // Writing only lowercase made the global pick invisible to
      // the native scheduler (rule 43).
      final prayers = ['Fajr', 'Dhuhr', 'Asr', 'Maghrib', 'Isha'];
      for (var p in prayers) {
        await prefs.setString('adhan_sound_$p', id);
        await prefs.setString('adhan_sound_${p.toLowerCase()}', id);
      }
    }

    setState(() => _selectedMuezzinId = id);

    if (mounted) {
      GoldToast.show(
        context,
        _builtInIds.contains(id)
            ? "تم اختيار المؤذن"
            : "تم اختيار المؤذن (ملف محلي)",
      );
    }
  }

  Future<void> _downloadFile(String id) async {
    if (_localPath == null ||
        _downloadProgress.containsKey(id) ||
        _builtInIds.contains(id)) {
      return;
    }

    setState(() => _downloadProgress[id] = 0.0);

    try {
      // Look into audio/adhan/ folder
      final url = "${_baseUrl}audio/adhan/${id.trim()}.mp3";
      final savePath = "$_localPath/$id.mp3";

      await BackgroundResourceDownloadService.instance.downloadToPath(
        id: 'muezzin-selection:$id',
        url: url,
        destinationPath: savePath,
        displayName: 'أذان $id',
        onProgress: (progress) {
          if (mounted) setState(() => _downloadProgress[id] = progress);
        },
      );

      if (mounted) {
        setState(() {
          _downloadProgress.remove(id);
          _downloadedIds.add(id);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _downloadProgress.remove(id));
        GoldToast.show(
          context,
          "فشل التحميل: تأكد من الإنترنت",
          variant: GoldPopupVariant.error,
        );
      }
    }
  }

  Future<void> _playPreview(String id) async {
    if (_playingMuezzinId == id) {
      await _audioPlayer.stop();
      setState(() {
        _playingMuezzinId = null;
        _loadingMuezzinId = null;
      });
      return;
    }

    await _audioPlayer.stop();

    setState(() {
      _playingMuezzinId = null;
      _loadingMuezzinId = id;
    });

    try {
      // ── Rule 3: Playback Guard ──
      if (id == 'nafis') {
        // Nafis has a Flutter asset copy for preview
        await _audioPlayer.play(AssetSource('audio/nafis.mp3'));
      } else if (_builtInIds.contains(id)) {
        // Other built-ins: play from native res/raw/
        const packageName = 'app.ibad_al_rahmann';
        final uri = 'android.resource://$packageName/raw/$id';
        await _audioPlayer.play(UrlSource(uri));
      } else if (_localPath != null &&
          File("$_localPath/$id.mp3").existsSync()) {
        // Downloaded: play local file
        await _audioPlayer.play(DeviceFileSource("$_localPath/$id.mp3"));
      } else {
        // Not local: attempt streaming from URL (audio/adhan/ subfolder)
        try {
          final url = "${_baseUrl}audio/adhan/${id.trim()}.mp3";
          await _audioPlayer.play(UrlSource(url));
        } catch (streamError) {
          // Streaming failed (no internet)
          if (mounted) {
            setState(() => _loadingMuezzinId = null);
            GoldToast.show(context, "تأكد من اتصالك بالإنترنت لسماع المؤذن");
          }
          return;
        }
      }

      if (mounted) {
        setState(() {
          _loadingMuezzinId = null;
          _playingMuezzinId = id;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadingMuezzinId = null);
        GoldToast.show(context, "تأكد من اتصالك بالإنترنت لسماع المؤذن");
      }
    }
  }

  void _filter(String query) {
    setState(() {
      if (query.isEmpty) {
        _filteredData = List.from(muezzinData);
      } else {
        _filteredData = muezzinData
            .map((category) {
              final players = (category['muezzins'] as List).where((m) {
                return (m['name'] as String).contains(query);
              }).toList();
              if (players.isEmpty) return null;
              return {"category": category['category'], "muezzins": players};
            })
            .whereType<Map<String, dynamic>>()
            .toList();
      }
    });
  }

  @override
  void dispose() {
    MuezzinCatalogService.categoriesNotifier.removeListener(_onCatalogChanged);
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const primaryColor = Color(0xFFE9CE85);

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF000000)
          : const Color(0xFFF5F5F5),
      appBar: AppBar(
        title: Text(
          widget.title ?? "اختيار المؤذن",
          style: const TextStyle(
            color: primaryColor,
            fontFamily: AppConsts.expoArabic,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: isDark
            ? const Color(0xFF000000)
            : const Color(0xFFF5F5F5),
        iconTheme: const IconThemeData(color: primaryColor),
        centerTitle: true,
        elevation: 0,
      ),
      body: Column(
        children: [
          // Search Bar
          Padding(
            padding: EdgeInsets.all(16.w),
            child: TextField(
              style: TextStyle(
                color: isDark ? Colors.white : Colors.black,
                fontFamily: AppConsts.cairo,
              ),
              decoration: InputDecoration(
                hintText: "بحث عن مؤذن...",
                hintStyle: TextStyle(
                  color: isDark ? Colors.grey : Colors.grey[600],
                  fontFamily: AppConsts.cairo,
                ),
                prefixIcon: const Icon(Icons.search, color: primaryColor),
                filled: true,
                fillColor: isDark ? const Color(0xFF000000) : Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.r),
                  borderSide: BorderSide.none,
                ),
                contentPadding: EdgeInsets.symmetric(horizontal: 16.w),
              ),
              onChanged: _filter,
            ),
          ),

          // List
          Expanded(
            child: _localPath == null
                ? ListView.builder(
                    padding: EdgeInsets.all(16.w),
                    itemCount: 8,
                    itemBuilder: (_, __) => AppSkeleton.card(height: 80.h),
                  )
                : CustomScrollView(
                    slivers: _filteredData.map((category) {
                      return SliverMainAxisGroup(
                        slivers: [
                          SliverPersistentHeader(
                            pinned: true,
                            delegate: _SectionHeaderDelegate(
                              category['category'],
                            ),
                          ),
                          SliverList(
                            delegate: SliverChildBuilderDelegate((
                              context,
                              index,
                            ) {
                              final muezzin = category['muezzins'][index];
                              final id = muezzin['id'];
                              final isSelected = _selectedMuezzinId == id;
                              final isPlaying = _playingMuezzinId == id;
                              final isLoading = _loadingMuezzinId == id;
                              final isBuiltIn = _builtInIds.contains(id);
                              final isDownloaded =
                                  isBuiltIn || _downloadedIds.contains(id);
                              final downloadProg = isBuiltIn
                                  ? null
                                  : _downloadProgress[id];

                              return Container(
                                margin: EdgeInsets.symmetric(
                                  horizontal: 16.w,
                                  vertical: 4.h,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF000000)
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(8.r),
                                  border: isSelected
                                      ? Border.all(
                                          color: primaryColor,
                                          width: 1.w,
                                        )
                                      : null,
                                  boxShadow: isDark
                                      ? null
                                      : [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.05,
                                            ),
                                            blurRadius: 2.r,
                                            offset: Offset(0, 1.h),
                                          ),
                                        ],
                                ),
                                child: ListTile(
                                  onTap: () => _saveSelection(id),
                                  leading: GestureDetector(
                                    onTap: () => _playPreview(id),
                                    child: CircleAvatar(
                                      backgroundColor: primaryColor.withValues(
                                        alpha: 0.15,
                                      ),
                                      child: isLoading
                                          ? SizedBox(
                                              width: 20.w,
                                              height: 20.h,
                                              child:
                                                  const CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    color: primaryColor,
                                                  ),
                                            )
                                          : Icon(
                                              isPlaying
                                                  ? Icons.stop
                                                  : Icons.play_arrow,
                                              color: primaryColor,
                                            ),
                                    ),
                                  ),
                                  title: Text(
                                    muezzin['name'],
                                    style: TextStyle(
                                      color: isDark
                                          ? Colors.white
                                          : Colors.black87,
                                      fontFamily: AppConsts.expoArabic,
                                      fontSize: 16.sp,
                                    ),
                                  ),
                                  subtitle: isDownloaded
                                      ? Text(
                                          isBuiltIn
                                              ? "تشغيل مباشر"
                                              : "موجود على الجهاز",
                                          style: TextStyle(
                                            color: isBuiltIn
                                                ? primaryColor
                                                : Colors.green,
                                            fontSize: 10.sp,
                                          ),
                                        )
                                      : null,
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      // ── Rule 4: Download/Status Icon ──
                                      if (downloadProg != null)
                                        SizedBox(
                                          width: 24.w,
                                          height: 24.h,
                                          child: CircularProgressIndicator(
                                            value: downloadProg,
                                            color: primaryColor,
                                            strokeWidth: 3.w,
                                          ),
                                        )
                                      else if (!isDownloaded)
                                        IconButton(
                                          icon: Icon(
                                            Icons.cloud_download_outlined,
                                            color: (Theme.of(context).brightness == Brightness.dark ? const Color(0xFFB8A888) : const Color(0xFF6B5B3E)),
                                          ),
                                          onPressed: () => _downloadFile(id),
                                        ),

                                      // No check icon for downloaded — selection mark handles it
                                      SizedBox(width: 8.w),

                                      // ── Rule 4: Selection Check (only if file verified) ──
                                      if (isSelected && isDownloaded)
                                        const Icon(
                                          Icons.check_circle,
                                          color: primaryColor,
                                        )
                                      else
                                        Icon(
                                          Icons.radio_button_unchecked,
                                          color: isDark
                                              ? Colors.grey
                                              : Colors.grey[400],
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            }, childCount: (category['muezzins'] as List).length),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeaderDelegate extends SliverPersistentHeaderDelegate {
  final String title;

  _SectionHeaderDelegate(this.title);

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const primaryColor = Color(0xFFE9CE85);
    return Container(
      color: isDark
          ? const Color(0xFF000000)
          : const Color(0xFFF5F5F5), // Background to cover
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 10.h),
      alignment: Alignment.centerRight,
      child: Text(
        title,
        style: TextStyle(
          color: primaryColor,
          fontFamily: AppConsts.expoArabic,
          fontSize: 18.sp,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  @override
  double get maxExtent => 50.h;

  @override
  double get minExtent => 50.h;

  @override
  bool shouldRebuild(covariant _SectionHeaderDelegate oldDelegate) {
    return oldDelegate.title != title;
  }
}
