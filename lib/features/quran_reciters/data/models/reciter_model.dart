import 'package:ibad_al_rahmann/core/data/quran_audio_index.dart';
import 'package:ibad_al_rahmann/core/helpers/feature_resource_repository.dart';
import 'package:ibad_al_rahmann/core/helpers/remote_catalog_cache.dart';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ibad_al_rahmann/core/helpers/background_resource_download_service.dart';
import 'package:ibad_al_rahmann/services/app_logger.dart';

import 'package:archive/archive.dart';

enum ReciterHighlightSupport {
  wordByWord, // تظليل آيات وتظليل كلمة بكلمة
  verseOnly, // تظليل آيات فقط
  none, // سورة كاملة بدون تظليل
}

/// The audio modes exposed by the reciter selectors.
enum ReciterAudioMode { wordByWord, ayahByAyah, fullSurah }

class WordSegment {
  final int wordIndex;
  final int startMs;
  final int endMs;

  WordSegment({
    required this.wordIndex,
    required this.startMs,
    required this.endMs,
  });

  factory WordSegment.fromList(List<dynamic> list) {
    if (list.isEmpty) return WordSegment(wordIndex: 0, startMs: 0, endMs: 0);

    final wIndex = int.tryParse(list[0].toString()) ?? 0;
    int sMs = 0;
    int eMs = 0;

    if (list.length >= 4) {
      // Format: [wordIndex, letter, startMs, endMs]
      sMs = int.tryParse(list[2].toString()) ?? 0;
      eMs = int.tryParse(list[3].toString()) ?? 0;
    } else if (list.length >= 3) {
      // Format: [wordIndex, startMs, endMs]
      sMs = int.tryParse(list[1].toString()) ?? 0;
      eMs = int.tryParse(list[2].toString()) ?? 0;
    } else if (list.length == 2) {
      sMs = int.tryParse(list[0].toString()) ?? 0;
      eMs = int.tryParse(list[1].toString()) ?? 0;
    }

    return WordSegment(wordIndex: wIndex, startMs: sMs, endMs: eMs);
  }
}

class VerseTiming {
  final int surahNumber;
  final int verseNumber;
  final String? audioUrl;
  final int timestampFrom;
  final int timestampTo;
  final int durationMs;
  final List<WordSegment> segments;

  VerseTiming({
    required this.surahNumber,
    required this.verseNumber,
    this.audioUrl,
    required this.timestampFrom,
    required this.timestampTo,
    required this.durationMs,
    required this.segments,
  });

  factory VerseTiming.fromJson(String key, Map<String, dynamic> json) {
    final parts = key.split(':');
    final sNum = parts.isNotEmpty
        ? (int.tryParse(parts[0]) ??
              (json['surah_number'] as num?)?.toInt() ??
              1)
        : ((json['surah_number'] as num?)?.toInt() ?? 1);
    final vNum = parts.length > 1
        ? (int.tryParse(parts[1]) ??
              (json['ayah_number'] as num?)?.toInt() ??
              1)
        : ((json['ayah_number'] as num?)?.toInt() ?? 1);

    final rawSegs = json['segments'] as List<dynamic>? ?? [];
    final segsList = rawSegs
        .whereType<List<dynamic>>()
        .map((e) => WordSegment.fromList(e))
        .toList();

    int startFrom = (json['timestamp_from'] as num?)?.toInt() ?? 0;
    int endTo = (json['timestamp_to'] as num?)?.toInt() ?? 0;

    if (startFrom == 0 && segsList.isNotEmpty) {
      startFrom = segsList.first.startMs;
    }
    if (endTo == 0 && segsList.isNotEmpty) {
      endTo = segsList.last.endMs;
    }

    int dur =
        (json['duration_ms'] as num?)?.toInt() ??
        ((json['duration'] as num?)?.toDouble() != null
            ? ((json['duration'] as num).toDouble() * 1000).toInt()
            : 0);

    if (dur == 0 && endTo > startFrom) {
      dur = endTo - startFrom;
    }

    return VerseTiming(
      surahNumber: sNum,
      verseNumber: vNum,
      audioUrl: json['audio_url']?.toString(),
      timestampFrom: startFrom,
      timestampTo: endTo,
      durationMs: dur,
      segments: segsList,
    );
  }
}

class SurahAudioItem {
  final int surahNumber;
  final String audioUrl;
  final int durationSec;

  SurahAudioItem({
    required this.surahNumber,
    required this.audioUrl,
    required this.durationSec,
  });

  factory SurahAudioItem.fromJson(Map<String, dynamic> json) {
    return SurahAudioItem(
      surahNumber: (json['surah_number'] as num?)?.toInt() ?? 1,
      audioUrl: json['audio_url']?.toString() ?? '',
      durationSec: (json['duration'] as num?)?.toInt() ?? 0,
    );
  }
}

class ReciterAudioModel {
  final String id;
  final String name;
  final String? nameAr;
  final String style;
  final String folderName;
  final String everyAyahFolder;
  final bool hasSegments;
  final bool hasWordTimings;
  final bool localOnly;
  final bool hasSurahAudio;
  final String? zipFileName;
  final String? segmentsFileName;
  final String? segmentsSha256;
  final String category;

  ReciterAudioModel({
    required this.id,
    required this.name,
    this.nameAr,
    required this.style,
    required this.folderName,
    this.everyAyahFolder = '',
    this.hasSegments = true,
    this.hasWordTimings = false,
    this.localOnly = false,
    this.hasSurahAudio = true,
    this.zipFileName,
    this.segmentsFileName,
    this.segmentsSha256,
    this.category = 'مشاهير القراء',
  });

  factory ReciterAudioModel.fromJson(Map<String, dynamic> json) {
    return ReciterAudioModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      nameAr: json['name_ar']?.toString(),
      style: json['style']?.toString() ?? 'مرتل',
      folderName: json['folder_name']?.toString() ?? '',
      everyAyahFolder: json['every_ayah_folder']?.toString() ?? '',
      hasSegments: json['has_segments'] == true,
      hasWordTimings: json['has_word_timings'] == true,
      localOnly: json['local_only'] == true,
      hasSurahAudio: json['has_surah_audio'] != false,
      zipFileName: json['zip_file_name']?.toString(),
      segmentsFileName: json['segments_file_name']?.toString(),
      segmentsSha256: json['segments_sha256']?.toString(),
      category: json['category']?.toString() ?? 'مشاهير القراء',
    );
  }

  String get displayName {
    final localized = nameAr?.trim();
    return localized == null || localized.isEmpty ? name : localized;
  }

  ReciterHighlightSupport get highlightSupport {
    if (hasWordTimings) return ReciterHighlightSupport.wordByWord;
    if (hasSegments) return ReciterHighlightSupport.verseOnly;
    return ReciterHighlightSupport.none;
  }

  bool get supportsWordByWord =>
      highlightSupport == ReciterHighlightSupport.wordByWord;

  /// Per-ayah metadata or an EveryAyah source supports individual verses,
  /// even when this reciter has no synchronized word-highlighting data.
  bool get supportsAyahByAyah =>
      hasSegments ||
      hasWordTimings ||
      zipFileName != null ||
      everyAyahFolder.trim().isNotEmpty;

  /// A non-empty source folder identifies a complete-surah recording.
  bool get supportsFullSurah => hasSurahAudio && folderName.trim().isNotEmpty;

  bool supportsMode(ReciterAudioMode mode) => switch (mode) {
    ReciterAudioMode.wordByWord => supportsWordByWord,
    ReciterAudioMode.ayahByAyah => supportsAyahByAyah,
    ReciterAudioMode.fullSurah => supportsFullSurah,
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (nameAr != null) 'name_ar': nameAr,
    'style': style,
    'folder_name': folderName,
    'every_ayah_folder': everyAyahFolder,
    'has_segments': hasSegments,
    if (hasWordTimings) 'has_word_timings': true,
    if (localOnly) 'local_only': true,
    if (!hasSurahAudio) 'has_surah_audio': false,
    if (zipFileName != null) 'zip_file_name': zipFileName,
    if (segmentsFileName != null) 'segments_file_name': segmentsFileName,
    if (segmentsSha256 != null) 'segments_sha256': segmentsSha256,
    'category': category,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReciterAudioModel &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}

class ReciterAudioHelper {
  static const String _baseUrl =
      "https://raw.githubusercontent.com/yousofahmad/ibad-alrahman-features/source/import-qul-resources/";

  @visibleForTesting
  static String get audioCatalogBaseUrlForTesting => _baseUrl;

  static final List<ReciterAudioModel> defaultReciters = [
    // ─── Category A: ZIP + segments.json (Word-by-word support) ─────────────
    ReciterAudioModel(
      id: 'ahmad_alnufais',
      name: 'أحمد النفيس',
      style: 'مرتل',
      folderName: 'surah-recitation-ahmad-alnufais',
      // This recording is hosted by Tarteel, not EveryAyah.
      // Resolve its exact per-ayah URL from the bundled ZIP metadata.
      hasSegments: true,
      hasWordTimings: true,
      zipFileName: 'ayah-recitation-alnufais.json.zip',
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'mishari_alafasy',
      name: 'مشاري راشد العفاسي',
      style: 'مرتل',
      folderName: 'surah-recitation-mishari-rashid-al-afasy',
      everyAyahFolder: 'Alafasy_128kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName:
          'ayah-recitation-mishari-rashid-al-afasy-murattal-hafs-953.json.zip',
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'abdulbasit_murattal',
      name: 'عبد الباسط عبد الصمد',
      style: 'مرتل',
      folderName: 'surah-recitation-abdul-basit-abd-us-samad-murattal',
      everyAyahFolder: 'Abdul_Basit_Murattal_192kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName:
          'ayah-recitation-abdul-basit-abdul-samad-murattal-hafs-950.json.zip',
      segmentsFileName: 'segments.json',
      category: 'عمالقة القراء (مصر)',
    ),
    ReciterAudioModel(
      id: 'mahmoud_husary_murattal',
      name: 'محمود خليل الحصري',
      style: 'مرتل',
      folderName: 'surah-recitation-mahmoud-husary-murattal',
      everyAyahFolder: 'Husary_128kbps',
      hasSegments: true,
      hasWordTimings: true,
      // NOTE: the bundled ZIP named "...-murattal-hafs-955..." contains the
      // MUALLIM recording (its ayah URLs point at tarteel husaryMuallim and
      // its timings are the longer teacher takes). The ZIP named
      // "...-murattal-hafs-957..." contains the MURATTAL recording
      // (tarteel husary/...). The two files are swapped relative to their
      // names, so the murattal reciter must load the 957 file.
      zipFileName:
          'ayah-recitation-mahmoud-khalil-al-husary-murattal-hafs-957.json.zip',
      segmentsFileName: 'segments.json',
      category: 'عمالقة القراء (مصر)',
    ),
    ReciterAudioModel(
      id: 'mahmoud_husary_mujawwad',
      name: 'محمود خليل الحصري',
      style: 'مجود',
      folderName: 'surah-recitation-mahmoud-husary-mujawwad',
      everyAyahFolder: 'Husary_Mujawwad_64kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName:
          'ayah-recitation-mahmoud-khalil-al-husary-mujawwad-hafs-956.json.zip',
      segmentsFileName: 'segments.json',
      category: 'عمالقة القراء (مصر)',
    ),
    ReciterAudioModel(
      id: 'husary_muallim',
      name: 'محمود خليل الحصري',
      style: 'المصحف المعلم',
      folderName: 'surah-recitation-mahmoud-khaleel-al-husary-muallam',
      everyAyahFolder: 'Husary_Muallim_128kbps',
      hasSegments: true,
      hasWordTimings: true,
      // See the note on mahmoud_husary_murattal: the ZIP named
      // "...-murattal-hafs-955..." holds the MUALLIM recording, so the
      // muallim (teacher) reciter loads the 955 file.
      zipFileName:
          'ayah-recitation-mahmoud-khalil-al-husary-murattal-hafs-955.json.zip',
      segmentsFileName: 'segments.json',
      category: 'المصحف المعلم',
    ),
    ReciterAudioModel(
      id: 'sudais',
      name: 'عبد الرحمن السديس',
      style: 'مرتل',
      folderName: 'surah-recitation-abdul-rahman-al-sudais',
      everyAyahFolder: 'Abdurrahmaan_As-Sudais_192kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName: 'ayah-recitation-abdur-rahman-as-sudais-recitation.json.zip',
      segmentsFileName: 'segments.json',
      category: 'أئمة الحرمين الشريفين',
    ),
    ReciterAudioModel(
      id: 'shuraim',
      name: 'سعود الشريم',
      style: 'مرتل',
      folderName: 'surah-recitation-saud-al-shuraim',
      everyAyahFolder: 'Saood_ash-Shuraym_128kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName: 'ayah-recitation-saud-al-shuraim-murattal-hafs-960.json.zip',
      segmentsFileName: 'segments.json',
      category: 'أئمة الحرمين الشريفين',
    ),
    ReciterAudioModel(
      id: 'muaiqly',
      name: 'ماهر المعيقلي',
      style: 'مرتل',
      folderName: 'surah-recitation-maher-al-muaiqly',
      everyAyahFolder: 'Maher_AlMuaiqly_64kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName:
          'ayah-recitation-maher-al-mu-aiqly-murattal-hafs-948.json.zip',
      segmentsFileName: 'segments.json',
      category: 'أئمة الحرمين الشريفين',
    ),
    ReciterAudioModel(
      id: 'dosari',
      name: 'ياسر الدوسري',
      style: 'مرتل',
      folderName: 'surah-recitation-yasser-al-dosari',
      everyAyahFolder: 'Yasser_Ad-Dussary_128kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName:
          'ayah-recitation-yasser-al-dosari-murattal-hafs-961.json.zip',
      segmentsFileName: 'segments.json',
      category: 'أئمة الحرمين الشريفين',
    ),
    ReciterAudioModel(
      id: 'shatri',
      name: 'أبو بكر الشاطري',
      style: 'مرتل',
      folderName: 'surah-recitation-abu-bakr-al-shatri',
      everyAyahFolder: 'Abu_Bakr_Ash-Shaatree_128kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName:
          'ayah-recitation-abu-bakr-al-shatri-murattal-hafs-952.json.zip',
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'ghamdi',
      name: 'سعد الغامدي',
      style: 'مرتل',
      folderName: 'surah-recitation-saad-ghamadi',
      everyAyahFolder: 'Ghamadi_40kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName: 'ayah-recitation-saad-al-ghamdi-murattal-hafs-954.json.zip',
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'rifai',
      name: 'هاني الرفاعي',
      style: 'مرتل',
      folderName: 'surah-recitation-hani-ar-rifai',
      everyAyahFolder: 'Hani_Rifai_192kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName:
          'ayah-recitation-hani-ar-rifai-recitation-murattal-hafs-68.json.zip',
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'tunaiji',
      name: 'خليفة الطنيجي',
      style: 'مرتل',
      folderName: 'surah-recitation-khalifa-al-tunaiji',
      everyAyahFolder: 'khalefa_al_tunaiji_64kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName:
          'ayah-recitation-khalifa-al-tunaiji-murattal-hafs-958.json.zip',
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'tablawi',
      name: 'محمد محمود الطبلاوي',
      style: 'مرتل',
      folderName: 'surah-recitation-mohammad-al-tablawi',
      everyAyahFolder: 'Mohammad_al_Tablaway_128kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName:
          'ayah-recitation-mohamed-al-tablawi-recitation-murattal-hafs-73.json.zip',
      segmentsFileName: 'segments.json',
      category: 'عمالقة القراء (مصر)',
    ),
    ReciterAudioModel(
      id: 'minshawi_murattal2',
      name: 'محمد صديق المنشاوي',
      style: 'مرتل (مصحف ٢)',
      folderName: 'surah-recitation-muhammad-siddiq-al-minshawy-murattal',
      everyAyahFolder: 'Minshawy_Murattal_128kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName:
          'ayah-recitation-muhammad-siddiq-al-minshawi-murattal-hafs-959.json.zip',
      segmentsFileName: 'segments.json',
      category: 'عمالقة القراء (مصر)',
    ),
    // ─── Category C: ZIP + letter_segments.json ────────────────────────────
    ReciterAudioModel(
      id: 'abdulbasit_mujawwad',
      name: 'عبد الباسط عبد الصمد',
      style: 'مجود',
      folderName: 'surah-recitation-abdul-basit-abd-us-samad-mujawwad',
      everyAyahFolder: 'Abdul_Basit_Mujawwad_128kbps',
      hasSegments: true,
      hasWordTimings: true,
      zipFileName:
          'ayah-recitation-abdul-basit-abdul-samad-mujawwad-hafs-949.json.zip',
      segmentsFileName: 'letter_segments.json',
      category: 'عمالقة القراء (مصر)',
    ),
    // ─── Category B: segments.json (direct / EveryAyah timing) ──────────────
    ReciterAudioModel(
      id: 'minshawi_murattal',
      name: 'محمد صديق المنشاوي',
      style: 'مرتل',
      folderName: 'surah-recitation-muhammad-siddiq-al-minshawi',
      everyAyahFolder: 'Minshawy_Murattal_128kbps',
      hasSegments: true,
      hasWordTimings: true,
      segmentsFileName: 'segments.json',
      category: 'عمالقة القراء (مصر)',
    ),
    ReciterAudioModel(
      id: 'minshawi_with_kids',
      name: 'محمد صديق المنشاوي',
      style: 'المصحف المعلم وترديد أطفال',
      folderName: 'surah-recitation-muhammad-siddiq-al-minshawi-with-kids',
      everyAyahFolder: 'Minshawy_Teacher_128kbps',
      hasSegments: true,
      hasWordTimings: true,
      segmentsFileName: 'segments.json',
      category: 'المصحف المعلم',
    ),
    ReciterAudioModel(
      id: 'jibreel',
      name: 'محمد جبريل',
      style: 'مرتل',
      folderName: 'surah-recitation-muhammad-jibreel',
      everyAyahFolder: 'Muhammad_Jibreel_128kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'عمالقة القراء (مصر)',
    ),
    ReciterAudioModel(
      id: 'banna',
      name: 'محمود علي البنا',
      style: 'مرتل',
      folderName: 'surah-recitation-mahmood-ali-al-bana',
      everyAyahFolder: 'Mahmoud_Ali_Al_Banna_32kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'عمالقة القراء (مصر)',
    ),
    ReciterAudioModel(
      id: 'mustafa_ismail',
      name: 'مصطفى إسماعيل',
      style: 'مرتل',
      folderName: 'surah-recitation-mostafa-ismaeel',
      everyAyahFolder: 'Mustafa_Ismail_48kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'عمالقة القراء (مصر)',
    ),
    ReciterAudioModel(
      id: 'nauina',
      name: 'أحمد نعينع',
      style: 'مرتل',
      folderName: 'surah-recitation-ahmad-nauina',
      everyAyahFolder: 'Ahmed_Neana_128kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'عمالقة القراء (مصر)',
    ),
    ReciterAudioModel(
      id: 'jalil',
      name: 'خالد الجليل',
      style: 'مرتل',
      folderName: 'surah-recitation-khalid-al-jalil',
      // No per-ayah source on EveryAyah for this reciter (verified against
      // everyayah.com/data/recitations.js). Left empty on purpose so the
      // verse-player fallback fails fast with a clear error instead of
      // loading a URL that 404s. The paired-surah clip path is unaffected.
      everyAyahFolder: '',
      hasSegments: true,
      hasWordTimings: true,
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'qatami',
      name: 'ناصر القطامي',
      style: 'مرتل',
      folderName: 'surah-recitation-nasser-al-qatami',
      everyAyahFolder: 'Nasser_Alqatami_128kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'fares_abbad',
      name: 'فارس عباد',
      style: 'مرتل',
      folderName: 'surah-recitation-fares-abbad',
      everyAyahFolder: 'Fares_Abbad_64kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'salimi',
      name: 'منصور السالمي',
      style: 'مرتل',
      folderName: 'surah-recitation-mansour-al-salimi-1444h',
      // No per-ayah source on EveryAyah for this reciter (verified against
      // everyayah.com/data/recitations.js). Left empty on purpose so the
      // verse-player fallback fails fast with a clear error instead of
      // loading a URL that 404s. The paired-surah clip path is unaffected.
      everyAyahFolder: '',
      hasSegments: true,
      hasWordTimings: true,
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'basfar',
      name: 'عبد الله بصفر',
      style: 'مرتل',
      folderName: 'surah-recitation-abdullah-basfar',
      everyAyahFolder: 'Abdullah_Basfar_192kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'matroud',
      name: 'عبد الله مطرود',
      style: 'مرتل',
      folderName: 'surah-recitation-abdullah-matroud',
      everyAyahFolder: 'Abdullah_Matroud_128kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'sahl_yasin',
      name: 'سهل ياسين',
      style: 'مرتل',
      folderName: 'surah-recitation-sahl-yasin',
      everyAyahFolder: 'Sahl_Yassin_128kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'bukhatir',
      name: 'صلاح بوخاطر',
      style: 'مرتل',
      folderName: 'surah-recitation-salah-bukhatir',
      everyAyahFolder: 'Salaah_AbdulRahman_Bukhatir_128kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'juhani',
      name: 'عبد الله عواد الجهني',
      style: 'مرتل',
      folderName: 'surah-recitation-abdullah-awad-al-juhani',
      everyAyahFolder: 'Abdullaah_3awwaad_Al-Juhaynee_128kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'أئمة الحرمين الشريفين',
    ),
    ReciterAudioModel(
      id: 'ali_jaber',
      name: 'عبد الله علي جابر',
      style: 'مرتل',
      folderName: 'surah-recitation-abdullah-ali-jabir',
      everyAyahFolder: 'Ali_Jaber_64kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'أئمة الحرمين الشريفين',
    ),
    ReciterAudioModel(
      id: 'budair',
      name: 'صلاح البدير',
      style: 'مرتل',
      folderName: 'surah-recitation-salah-al-budair',
      everyAyahFolder: 'Salah_Al_Budair_128kbps',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'أئمة الحرمين الشريفين',
    ),
    ReciterAudioModel(
      id: 'baleela',
      name: 'بندر بليلة',
      style: 'مرتل',
      folderName: 'surah-recitation-bandar-baleela',
      // No per-ayah source on EveryAyah for this reciter (verified against
      // everyayah.com/data/recitations.js). Left empty on purpose so the
      // verse-player fallback fails fast with a clear error instead of
      // loading a URL that 404s. The paired-surah clip path is unaffected.
      everyAyahFolder: '',
      hasSegments: true,
      segmentsFileName: 'segments.json',
      category: 'أئمة الحرمين الشريفين',
    ),
    // ─── Category D: Verse-by-verse & surah audio ──────────────────────────
    ReciterAudioModel(
      id: 'kalbani',
      name: 'عادل الكلباني',
      style: 'مرتل',
      folderName: 'surah-recitation-adel-kalbani',
      // No per-ayah source on EveryAyah for this reciter (verified against
      // everyayah.com/data/recitations.js). Left empty on purpose: the verse
      // player then excludes this reciter from ayah-by-ayah mode instead of
      // loading a URL that 404s. Full-surah playback is unaffected.
      everyAyahFolder: '',
      hasSegments: false,
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'huthaify',
      name: 'علي عبد الرحمن الحذيفي',
      style: 'مرتل',
      folderName: 'surah-recitation-ali-abdur-rahman-al-huthaify',
      everyAyahFolder: 'Hudhaify_128kbps',
      hasSegments: false,
      category: 'أئمة الحرمين الشريفين',
    ),
    ReciterAudioModel(
      id: 'akhdar',
      name: 'إبراهيم الأخضر',
      style: 'مرتل',
      folderName: 'surah-recitation-ibrahim-al-akhdar',
      everyAyahFolder: 'Ibrahim_Akhdar_32kbps',
      hasSegments: false,
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'ayyoob',
      name: 'محمد أيوب',
      style: 'مرتل',
      folderName: 'surah-recitation-muhammad-ayyoob',
      everyAyahFolder: 'Muhammad_Ayyoub_128kbps',
      hasSegments: false,
      category: 'أئمة الحرمين الشريفين',
    ),
    ReciterAudioModel(
      id: 'wadee_yamani',
      name: 'وديع اليمني',
      style: 'مرتل',
      folderName: 'surah-recitation-wadee-hammadi-al-yamani',
      // No per-ayah source on EveryAyah for this reciter (verified against
      // everyayah.com/data/recitations.js). Left empty on purpose: the verse
      // player then excludes this reciter from ayah-by-ayah mode instead of
      // loading a URL that 404s. Full-surah playback is unaffected.
      everyAyahFolder: '',
      hasSegments: false,
      category: 'مشاهير القراء',
    ),
    ReciterAudioModel(
      id: 'noreen_siddiq',
      name: 'نورين محمد صديق',
      style: 'رواية الدوري عن أبي عمرو',
      folderName: 'surah-recitation-noreen-siddiq-ad-doori-an-abi-amr',
      // No per-ayah source on EveryAyah for this reciter (verified against
      // everyayah.com/data/recitations.js). Left empty on purpose: the verse
      // player then excludes this reciter from ayah-by-ayah mode instead of
      // loading a URL that 404s. Full-surah playback is unaffected.
      everyAyahFolder: '',
      hasSegments: false,
      category: 'قراءات وروايات',
    ),
  ];

  static final ValueNotifier<List<ReciterAudioModel>>
  availableRecitersNotifier = ValueNotifier<List<ReciterAudioModel>>(
    List<ReciterAudioModel>.unmodifiable(defaultReciters),
  );
  static Future<void>? _catalogRequest;
  static bool _cachedCatalogLoaded = false;
  static final Map<String, Map<int, SurahAudioItem>> _surahsCache = {};
  static final Map<String, Map<String, VerseTiming>> _segmentsCache = {};
  @visibleForTesting
  static Dio Function() dioFactory = () => Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );
  static const _localManifestPath = 'qul_local/app_config.local.json';
  static const _fallbackLocalManifestPath = 'app_config.json';

  static List<ReciterAudioModel> get _availableReciters =>
      availableRecitersNotifier.value;
  static set _availableReciters(List<ReciterAudioModel> reciters) {
    availableRecitersNotifier.value = List<ReciterAudioModel>.unmodifiable(
      reciters,
    );
  }

  static List<ReciterAudioModel> get availableReciters => _availableReciters;
  static Future<List<ReciterAudioModel>> getReciters() async =>
      _availableReciters;

  /// Applies the last successfully fetched catalog synchronously.
  ///
  /// Called after SharedPreferences initialization and before the first
  /// frame, so Mushaf/Nekhtem pickers show the full list immediately on
  /// relaunch, even offline. The bundled defaults remain the fallback when
  /// there is no usable cache.
  static void loadCachedReciters() {
    if (_cachedCatalogLoaded) return;
    _cachedCatalogLoaded = true;
    final cached = RemoteCatalogCache.cached(
      RemoteCatalogCache.appConfigCacheKey,
    );
    final catalog = _catalogFrom(
      cached is Map ? Map<String, dynamic>.from(cached) : null,
    );
    if (catalog.isNotEmpty) {
      _availableReciters = mergeReciters(defaultReciters, catalog);
    }
  }

  /// Startup entry point: cached list first, then one background refresh.
  static Future<void> initializeCatalog({Dio? client}) {
    loadCachedReciters();
    return fetchRemoteReciters(client: client);
  }

  @visibleForTesting
  static void resetCatalogForTesting() {
    _catalogRequest = null;
    _cachedCatalogLoaded = false;
    _availableReciters = defaultReciters;
  }

  static Future<Map<String, dynamic>?> _readLocalManifest() async {
    final local = FeatureResourceRepository.configured;
    if (!local.enabled) return null;
    return await local.readJson(_localManifestPath) ??
        await local.readJson(_fallbackLocalManifestPath);
  }

  static List<ReciterAudioModel> _catalogFrom(Map<String, dynamic>? data) {
    final raw = data?['audio_reciters'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => ReciterAudioModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  static List<ReciterAudioModel> _mergeLocalCatalog(
    Iterable<ReciterAudioModel> local,
  ) {
    final result = List<ReciterAudioModel>.from(defaultReciters);
    final knownIds = result.map((r) => r.id).toSet();
    for (final candidate in local) {
      if (knownIds.contains(candidate.id) ||
          !isValidSourceId(candidate.id) ||
          !(isValidFolderName(candidate.folderName) ||
              (candidate.localOnly &&
                  _isEnabledLocalFolder(candidate.folderName)))) {
        continue;
      }
      // The catalog is generated from validated source metadata.  Preserve
      // its explicit capabilities and direct URL metadata; reducing every
      // public extra to a no-segments shell silently disables real timings.
      result.add(candidate);
      knownIds.add(candidate.id);
    }
    return result;
  }

  static ReciterAudioModel getReciterById(String id) {
    return _availableReciters.firstWhere(
      (r) => r.id == id,
      orElse: () => defaultReciters.first,
    );
  }

  static final RegExp _safeSourceId = RegExp(r'^[a-z0-9]+(?:[_-][a-z0-9]+)*$');
  static final RegExp _safeFolderName = RegExp(
    r'^(?:surah-recitation-[a-z0-9]+(?:-[a-z0-9]+)*|qul_ayah_[a-f0-9]{12})$',
  );
  static final RegExp _safeTemporaryLocalFolder = RegExp(
    r'^(?:qul_ayah_[a-f0-9]{12}|surah-recitation-[a-z0-9]+(?:-[a-z0-9]+)*(?: \([1-9][0-9]*\))?)$',
  );

  static bool _isEnabledLocalFolder(String value) =>
      FeatureResourceRepository.configured.enabled &&
      _safeTemporaryLocalFolder.hasMatch(value);

  @visibleForTesting
  static bool isValidSourceId(String value) => _safeSourceId.hasMatch(value);

  @visibleForTesting
  static bool isValidFolderName(String value) =>
      _safeFolderName.hasMatch(value);

  /// Keep built-in recording capabilities authoritative. Remote config may
  /// add a validated source, and its explicit capabilities remain usable.
  @visibleForTesting
  static List<ReciterAudioModel> mergeReciters(
    Iterable<ReciterAudioModel> builtIns,
    Iterable<ReciterAudioModel> remote,
  ) {
    final result = List<ReciterAudioModel>.from(builtIns);
    final knownIds = result.map((reciter) => reciter.id).toSet();
    for (final candidate in remote) {
      if (knownIds.contains(candidate.id) ||
          !isValidSourceId(candidate.id) ||
          !isValidFolderName(candidate.folderName)) {
        continue;
      }
      // Imported QUL entries have stable structured source IDs. Generic
      // remote readers cannot acquire an unverified EveryAyah or timing
      // source just by declaring has_segments. Timing/audio matching is
      // additionally validated when the actual source is loaded.
      final importedQulSource = RegExp(
        r'^qul_(?:ayah_)?[a-f0-9]{12}$',
      ).hasMatch(candidate.id);
      result.add(
        importedQulSource
            ? candidate
            : ReciterAudioModel(
                id: candidate.id,
                name: candidate.name,
                nameAr: candidate.nameAr,
                style: candidate.style,
                folderName: candidate.folderName,
                hasSegments: false,
                everyAyahFolder: '',
              ),
      );
      knownIds.add(candidate.id);
    }
    return result;
  }

  static void _validateFolderName(String folderName) {
    if (!isValidFolderName(folderName) && !_isEnabledLocalFolder(folderName)) {
      throw ArgumentError.value(
        folderName,
        'folderName',
        'Invalid audio source folder',
      );
    }
  }

  static String getAyahAudioUrl(
    int surahNumber,
    int verseNumber,
    ReciterAudioModel reciter,
  ) {
    final folder = reciter.everyAyahFolder.trim();
    if (folder.isEmpty) {
      throw StateError('لا يوجد مصدر آيات موثق لهذا القارئ');
    }
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*$').hasMatch(folder)) {
      throw ArgumentError('Invalid EveryAyah source folder');
    }
    final s = surahNumber.toString().padLeft(3, '0');
    final v = verseNumber.toString().padLeft(3, '0');
    return 'https://everyayah.com/data/$folder/$s$v.mp3';
  }

  static Future<void> fetchRemoteReciters({Dio? client}) {
    loadCachedReciters();
    return _catalogRequest ??= _fetchRemoteReciters(client: client)
        .whenComplete(() {
          _catalogRequest = null;
        });
  }

  static Future<void> _fetchRemoteReciters({Dio? client}) async {
    final started = DateTime.now();
    AppLogger.logEvent('QuranAudio', 'reciters_fetch_started', {
      'source': 'app_config',
      'trigger': 'remote_catalog_load',
      'start': started.toIso8601String(),
    });

    final cachedCatalog = _catalogFrom(
      RemoteCatalogCache.cached(RemoteCatalogCache.appConfigCacheKey) is Map
          ? Map<String, dynamic>.from(
              RemoteCatalogCache.cached(RemoteCatalogCache.appConfigCacheKey)
                  as Map,
            )
          : null,
    );

    final localManifest = await _readLocalManifest();
    final localList = _catalogFrom(localManifest);
    if (localList.isNotEmpty) {
      _availableReciters = mergeReciters(
        _mergeLocalCatalog(localList),
        cachedCatalog,
      );
    }

    final data = await RemoteCatalogCache.refresh(
      url: RemoteCatalogCache.appConfigUrl,
      cacheKey: RemoteCatalogCache.appConfigCacheKey,
      client: client ?? dioFactory(),
    );
    final remoteCatalog = _catalogFrom(
      data is Map ? Map<String, dynamic>.from(data) : null,
    );
    final refreshed = remoteCatalog.isNotEmpty;
    if (refreshed) {
      // Rebuild from defaults + any local catalog instead of merging into a
      // possibly stale in-memory list, so removed remote entries do not
      // linger forever while built-in capabilities stay authoritative.
      final base = localList.isEmpty
          ? defaultReciters
          : _mergeLocalCatalog(localList);
      _availableReciters = mergeReciters(base, remoteCatalog);
    }

    AppLogger.logEvent('QuranAudio', 'reciters_fetch_finished', {
      'source': 'app_config',
      'trigger': 'remote_catalog_load',
      'start': started.toIso8601String(),
      'end': DateTime.now().toIso8601String(),
      'duration': DateTime.now().difference(started).inMilliseconds,
      'status': refreshed ? 'success' : 'cache_or_defaults',
      'reciters': _availableReciters.length,
    });
  }

  static Future<String> _getReciterDir(String folderName) async {
    _validateFolderName(folderName);
    final dir = await getApplicationDocumentsDirectory();
    final reciterDir = Directory('${dir.path}/quran_offline/$folderName');
    if (!await reciterDir.exists()) {
      await reciterDir.create(recursive: true);
    }
    return reciterDir.path;
  }

  static Future<Map<int, SurahAudioItem>> getSurahs(
    ReciterAudioModel reciter,
  ) async {
    if (_surahsCache.containsKey(reciter.folderName) &&
        _surahsCache[reciter.folderName]!.isNotEmpty) {
      return _surahsCache[reciter.folderName]!;
    }

    dynamic jsonData;
    var localSourceRead = false;
    if (FeatureResourceRepository.configured.enabled) {
      final bytes = await FeatureResourceRepository.configured.readBytes(
        'audio/reciters/${reciter.folderName}/surah.json',
      );
      if (bytes != null) {
        try {
          jsonData = json.decode(utf8.decode(bytes));
          localSourceRead = true;
        } catch (_) {}
      }
    }

    if (!localSourceRead &&
        QuranAudioIndex.surahData.containsKey(reciter.folderName)) {
      final data = QuranAudioIndex.surahData[reciter.folderName]!;
      final result = <int, SurahAudioItem>{};
      data.forEach((k, v) {
        final item = SurahAudioItem.fromJson(Map<String, dynamic>.from(v));
        result[item.surahNumber] = item;
      });
      _surahsCache[reciter.folderName] = result;
      return result;
    }

    final localDir = await _getReciterDir(reciter.folderName);
    final localFile = File('$localDir/surah.json');

    if (!localSourceRead && await localFile.exists()) {
      final str = await localFile.readAsString();
      jsonData = json.decode(str);
    } else if (!localSourceRead && !reciter.localOnly) {
      try {
        final dio = Dio();
        final urls = [
          '${_baseUrl}reciters/${reciter.folderName}/surah.json',
          '${_baseUrl}audio/reciters/${reciter.folderName}/surah.json',
        ];
        for (final url in urls) {
          try {
            final response = await dio.get(url);
            if (response.statusCode == 200) {
              jsonData = response.data is String
                  ? json.decode(response.data)
                  : response.data;
              await localFile.writeAsString(json.encode(jsonData));
              break;
            }
          } catch (_) {}
        }
      } catch (e) {
        debugPrint("Error fetching surah.json for ${reciter.name}: $e");
      }
    }

    final result = <int, SurahAudioItem>{};
    if (jsonData != null) {
      if (jsonData is Map) {
        for (final entry in jsonData.entries) {
          final v = entry.value;
          if (v is Map) {
            final item = SurahAudioItem.fromJson(Map<String, dynamic>.from(v));
            final url = item.audioUrl;
            if (url.isNotEmpty) {
              result[item.surahNumber] = SurahAudioItem(
                surahNumber: item.surahNumber,
                audioUrl: url,
                durationSec: item.durationSec,
              );
            }
          }
        }
      } else if (jsonData is List) {
        for (var v in jsonData) {
          if (v is Map) {
            final item = SurahAudioItem.fromJson(Map<String, dynamic>.from(v));
            final url = item.audioUrl;
            if (url.isNotEmpty) {
              result[item.surahNumber] = SurahAudioItem(
                surahNumber: item.surahNumber,
                audioUrl: url,
                durationSec: item.durationSec,
              );
            }
          }
        }
      }
    }

    _surahsCache[reciter.folderName] = result;
    if (reciter.localOnly && result.isEmpty) {
      throw StateError('المصدر المحلي غير متاح حالياً');
    }
    return result;
  }

  static Future<Map<String, VerseTiming>> getSegments(
    ReciterAudioModel reciter,
  ) async {
    // Category D: no timing data available
    if (!reciter.hasSegments &&
        reciter.zipFileName == null &&
        reciter.segmentsFileName == null) {
      return {};
    }

    if (_segmentsCache.containsKey(reciter.folderName) &&
        _segmentsCache[reciter.folderName]!.isNotEmpty) {
      return _segmentsCache[reciter.folderName]!;
    }

    final localDir = await _getReciterDir(reciter.folderName);
    final segmentsFile = File('$localDir/segments.json');
    final letterFile = File('$localDir/letter_segments.json');

    dynamic jsonData;
    if (FeatureResourceRepository.configured.enabled) {
      try {
        final zipBytes = reciter.zipFileName == null
            ? null
            : (await FeatureResourceRepository.configured.readBytes(
                    'audio/reciters/${reciter.folderName}/${reciter.zipFileName}',
                  ) ??
                  await FeatureResourceRepository.configured.readBytes(
                    'audio/reciters/${reciter.zipFileName}',
                  ));
        if (zipBytes != null &&
            zipBytes.length >= 2 &&
            zipBytes[0] == 0x50 &&
            zipBytes[1] == 0x4b) {
          final archive = ZipDecoder().decodeBytes(zipBytes);
          for (final file in archive) {
            if (file.isFile && file.name.endsWith('.json')) {
              jsonData = json.decode(utf8.decode(file.content as List<int>));
              break;
            }
          }
        }
        if (jsonData == null && reciter.segmentsFileName != null) {
          final bytes = await FeatureResourceRepository.configured.readBytes(
            'audio/reciters/${reciter.folderName}/${reciter.segmentsFileName}',
          );
          if (bytes != null) jsonData = json.decode(utf8.decode(bytes));
        }
      } catch (_) {}
    }

    // Check locally cached files first, unless the catalog hash says the
    // cached copy is outdated (then the remote fetch below replaces it).
    var localOutdated = false;
    if (reciter.segmentsSha256 != null && await segmentsFile.exists()) {
      final localSha = sha256
          .convert(await segmentsFile.readAsBytes())
          .toString();
      localOutdated = localSha != reciter.segmentsSha256;
      if (localOutdated) {
        AppLogger.logEvent('Reciter', 'resource_update_detected', {
          'reciter': reciter.id,
          'installed_sha256': localSha,
          'catalog_sha256': reciter.segmentsSha256,
        });
      }
    }
    if (jsonData == null && !localOutdated && await segmentsFile.exists()) {
      jsonData = json.decode(await segmentsFile.readAsString());
    } else if (jsonData == null && await letterFile.exists()) {
      jsonData = json.decode(await letterFile.readAsString());
    } else if (jsonData == null && !reciter.localOnly) {
      // 1. Check bundled app assets for instant offline word-by-word timing
      if (reciter.zipFileName != null && reciter.segmentsSha256 == null) {
        try {
          final assetData = await rootBundle.load(
            'assets/data/reciters_timing/${reciter.zipFileName}',
          );
          final bytes = assetData.buffer.asUint8List();
          if (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
            final archive = ZipDecoder().decodeBytes(bytes);
            for (final file in archive) {
              if (file.isFile && file.name.endsWith('.json')) {
                final content = utf8.decode(file.content as List<int>);
                jsonData = json.decode(content);
                await segmentsFile.writeAsString(content);
                break;
              }
            }
          }
        } catch (e) {
          debugPrint('getSegments rootBundle load error: $e');
        }
      }

      // 2. Direct fetch from remote if not in bundled assets
      if (jsonData == null) {
        try {
          final dio = Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 8),
            ),
          );

          // a. Reciter has a ZIP file — fetch & extract
          if (reciter.zipFileName != null && reciter.segmentsSha256 == null) {
            final zipUrl =
                '${_baseUrl}audio/reciters/${reciter.folderName}/${reciter.zipFileName}';
            final response = await dio.get<List<int>>(
              zipUrl,
              options: Options(responseType: ResponseType.bytes),
            );
            if (response.statusCode == 200 && response.data != null) {
              final bytes = response.data!;
              // Validate ZIP magic bytes (PK header: 0x50 0x4B)
              if (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
                final archive = ZipDecoder().decodeBytes(bytes);
                for (final file in archive) {
                  if (file.isFile && file.name.endsWith('.json')) {
                    final content = utf8.decode(file.content as List<int>);
                    jsonData = json.decode(content);
                    // Cache locally as segments.json regardless of original name
                    await segmentsFile.writeAsString(content);
                    break;
                  }
                }
              }
            }
          }

          // b. No ZIP (or ZIP failed) — fetch plain JSON directly
          if (jsonData == null && reciter.segmentsFileName != null) {
            final segUrl =
                '${_baseUrl}audio/reciters/${reciter.folderName}/${reciter.segmentsFileName}';
            final response = await dio.get<List<int>>(
              segUrl,
              options: Options(responseType: ResponseType.bytes),
            );
            if (response.statusCode == 200 && response.data != null) {
              final bytes = response.data!;
              if (reciter.segmentsSha256 == null ||
                  sha256.convert(bytes).toString() == reciter.segmentsSha256) {
                jsonData = json.decode(utf8.decode(bytes));
                final targetFile =
                    reciter.segmentsFileName == 'letter_segments.json'
                    ? letterFile
                    : segmentsFile;
                await targetFile.writeAsBytes(bytes, flush: true);
              }
            }
          }
        } catch (e) {
          debugPrint("Error fetching segments for ${reciter.name}: $e");
        }
      }
    }

    if (jsonData == null && await segmentsFile.exists()) {
      jsonData = json.decode(await segmentsFile.readAsString());
    }
    final result = <String, VerseTiming>{};
    if (jsonData is Map) {
      for (final entry in jsonData.entries) {
        final v = entry.value;
        if (v is Map) {
          final timing = VerseTiming.fromJson(
            entry.key.toString(),
            Map<String, dynamic>.from(v),
          );
          result['${timing.surahNumber}:${timing.verseNumber}'] = VerseTiming(
            surahNumber: timing.surahNumber,
            verseNumber: timing.verseNumber,
            audioUrl: timing.audioUrl,
            timestampFrom: timing.timestampFrom,
            timestampTo: timing.timestampTo,
            durationMs: timing.durationMs,
            segments: timing.segments,
          );
        }
      }
    }

    _segmentsCache[reciter.folderName] = result;
    return result;
  }

  static Future<String> getOfflineSurahPath(
    String folderName,
    int surahNumber,
  ) async {
    final localDir = await _getReciterDir(folderName);
    return '$localDir/${surahNumber.toString().padLeft(3, '0')}.mp3';
  }

  /// A downloaded file is only usable when it is a real MP3: a partial
  /// or HTML error-page download used to count as "downloaded" by
  /// existence alone and then crashed/closed playback (2026-12-20).
  static Future<bool> isValidMp3File(File file) async {
    try {
      final length = await file.length();
      if (length < 16384) return false;
      final raf = await file.open();
      try {
        // Skip an ID3v2 tag if present. The tag alone used to count as
        // "valid", so a truncated download with an intact tag passed,
        // then failed mid-playback in ExoPlayer (2026-12-23 audio
        // Mushaf restarts). Require real MPEG frames at the start, the
        // middle and the end of the file instead: a partial download
        // has no valid frame ending at EOF, and an HTML/error page has
        // no frames anywhere.
        var audioStart = 0;
        final head = await raf.read(10);
        if (head.length == 10 &&
            head[0] == 0x49 &&
            head[1] == 0x44 &&
            head[2] == 0x33) {
          final tagSize =
              ((head[6] & 0x7F) << 21) |
              ((head[7] & 0x7F) << 14) |
              ((head[8] & 0x7F) << 7) |
              (head[9] & 0x7F);
          audioStart = 10 + tagSize;
          if (audioStart >= length) return false;
        }
        if (!await _hasFrameRun(raf, audioStart, length, frames: 8)) {
          return false;
        }
        final middle = audioStart + (length - audioStart) ~/ 2;
        if (!await _hasFrameRun(raf, middle, length, frames: 4)) {
          return false;
        }
        return await _endsWithFrame(raf, audioStart, length);
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// MPEG audio frame length in bytes for a 4-byte header, or null
  /// when the header is not a sane Layer III frame.
  static int? _mp3FrameLength(List<int> h) {
    if (h.length < 4 || h[0] != 0xFF || (h[1] & 0xE0) != 0xE0) return null;
    final versionBits = (h[1] >> 3) & 0x03; // 3=MPEG1, 2=MPEG2, 0=MPEG2.5
    final layerBits = (h[1] >> 1) & 0x03; // 1=Layer III
    if (versionBits == 1 || layerBits != 1) return null;
    final bitrateIndex = (h[2] >> 4) & 0x0F;
    final sampleRateIndex = (h[2] >> 2) & 0x03;
    if (bitrateIndex == 0 || bitrateIndex == 0x0F || sampleRateIndex == 3) {
      return null;
    }
    const mpeg1Bitrates = [
      32,
      40,
      48,
      56,
      64,
      80,
      96,
      112,
      128,
      160,
      192,
      224,
      256,
      320,
    ];
    const mpeg2Bitrates = [
      8,
      16,
      24,
      32,
      40,
      48,
      56,
      64,
      80,
      96,
      112,
      128,
      144,
      160,
    ];
    final bitrateKbps = versionBits == 3
        ? mpeg1Bitrates[bitrateIndex - 1]
        : mpeg2Bitrates[bitrateIndex - 1];
    final sampleRate = switch ((versionBits, sampleRateIndex)) {
      (3, 0) => 44100,
      (3, 1) => 48000,
      (3, 2) => 32000,
      (2, 0) => 22050,
      (2, 1) => 24000,
      (2, 2) => 16000,
      (0, 0) => 11025,
      (0, 1) => 12000,
      _ => 8000,
    };
    final padding = (h[2] >> 1) & 0x01;
    final coefficient = versionBits == 3 ? 144 : 72;
    return coefficient * bitrateKbps * 1000 ~/ sampleRate + padding;
  }

  /// Finds a frame sync at or after [from] (searching a bounded
  /// window, since a mid-file offset lands inside a frame) and walks
  /// [frames] consecutive frames by their declared lengths.
  static Future<bool> _hasFrameRun(
    RandomAccessFile raf,
    int from,
    int length, {
    required int frames,
  }) async {
    const searchWindow = 8192;
    final windowEnd = from + searchWindow > length
        ? length
        : from + searchWindow;
    if (windowEnd - from < 4) return false;
    await raf.setPosition(from);
    final window = await raf.read(windowEnd - from);
    for (var i = 0; i + 4 <= window.length; i++) {
      final frameLength = _mp3FrameLength(window.sublist(i, i + 4));
      if (frameLength == null || frameLength < 24) continue;
      var position = from + i;
      var walked = 0;
      while (walked < frames) {
        if (position + 4 > length) break;
        await raf.setPosition(position);
        final header = await raf.read(4);
        final len = _mp3FrameLength(header);
        if (len == null || position + len > length) break;
        position += len;
        walked++;
      }
      if (walked >= frames) return true;
    }
    return false;
  }

  /// A complete download ends on a frame boundary (allowing a 128-byte
  /// ID3v1 tag after the audio). A truncated file's last frame runs
  /// past EOF, which is exactly what made ExoPlayer fail mid-playback.
  static Future<bool> _endsWithFrame(
    RandomAccessFile raf,
    int audioStart,
    int length,
  ) async {
    for (final tailTag in const [0, 128]) {
      final audioEnd = length - tailTag;
      if (audioEnd <= audioStart) continue;
      // The last frame starts at most one max-size frame before EOF.
      const maxFrame = 4096;
      final searchFrom = audioEnd - maxFrame > audioStart
          ? audioEnd - maxFrame
          : audioStart;
      await raf.setPosition(searchFrom);
      final window = await raf.read(audioEnd - searchFrom);
      for (var i = 0; i + 4 <= window.length; i++) {
        final frameLength = _mp3FrameLength(window.sublist(i, i + 4));
        if (frameLength != null && searchFrom + i + frameLength == audioEnd) {
          return true;
        }
      }
    }
    return false;
  }

  static Future<bool> isSurahDownloaded(
    String folderName,
    int surahNumber,
  ) async {
    final path = await getOfflineSurahPath(folderName, surahNumber);
    final file = File(path);
    if (!await file.exists()) return false;
    if (await isValidMp3File(file)) return true;
    AppLogger.logEvent('QuranAudio', 'downloaded_audio_invalid', {
      'surah': surahNumber,
      'bytes': await file.length().catchError((_) => -1),
      'action': 'deleted_fall_back_to_stream',
    });
    try {
      await file.delete();
    } catch (_) {}
    return false;
  }

  static Future<void> downloadSurah(
    String folderName,
    int surahNumber,
    String remoteUrl, {
    required void Function(double progress) onProgress,
    required void Function(bool success, String? error) onComplete,
  }) async {
    final started = DateTime.now().toUtc();
    final watch = Stopwatch()..start();
    final uri = Uri.tryParse(remoteUrl);
    final source = uri?.scheme == 'file' ? 'local_repository' : 'https_audio';
    var success = false;
    String? reason;
    int? status;
    AppLogger.logEvent('ReciterAudio', 'surah_download_started', {
      'source': source,
      'trigger': 'user_download',
      'surah': surahNumber,
      'actual_start': started.toIso8601String(),
      'retry_count': 0,
    });
    try {
      if (!isValidFolderName(folderName) ||
          surahNumber < 1 ||
          surahNumber > 114 ||
          uri == null) {
        throw const FormatException('invalid_audio_source');
      }
      final isLocal = uri.scheme == 'file';
      if (isLocal) {
        if (!await FeatureResourceRepository.configured.containsFileUri(uri)) {
          throw StateError('unverified_local_audio');
        }
      } else if (uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw const FormatException('unsupported_audio_source');
      }
      final filePath = await getOfflineSurahPath(folderName, surahNumber);
      final tempPath = '$filePath.tmp';
      if (isLocal) {
        await File.fromUri(uri).copy(tempPath);
        onProgress(1);
      } else {
        await BackgroundResourceDownloadService.instance.downloadToPath(
          id: 'reciter-audio:$folderName:$surahNumber',
          url: remoteUrl,
          destinationPath: tempPath,
          displayName: 'تلاوة السورة $surahNumber',
          onProgress: onProgress,
        );
      }
      final tempFile = File(tempPath);
      if (!await tempFile.exists() || !await isValidMp3File(tempFile)) {
        throw StateError('empty_audio_download');
      }
      await tempFile.rename(filePath);
      success = true;
    } catch (e) {
      reason = e is DioException ? e.type.name : e.runtimeType.toString();
      status = e is DioException ? e.response?.statusCode : null;
    }
    AppLogger.logEvent('ReciterAudio', 'surah_download_finished', {
      'source': source,
      'trigger': 'user_download',
      'surah': surahNumber,
      'actual_start': started.toIso8601String(),
      'actual_finish': DateTime.now().toUtc().toIso8601String(),
      'duration_ms': watch.elapsedMilliseconds,
      'outcome': success ? 'success' : 'failed',
      'reason': reason ?? 'completed',
      if (status != null) 'http_status': status,
      'retry_count': 0,
    });
    onComplete(
      success,
      success ? null : 'تعذر تنزيل الملف الصوتي، حاول مرة أخرى',
    );
  }

  static Future<void> deleteDownloadedSurah(
    String folderName,
    int surahNumber,
  ) async {
    try {
      final path = await getOfflineSurahPath(folderName, surahNumber);
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      debugPrint("Error deleting surah $surahNumber: $e");
    }
  }
}
