import 'dart:io';
import '../core/theme/app_tokens.dart';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

/// Picker for NON-adhan notification sounds (pre-prayer, iqama, ...).
///
/// Yousef 2026-12-20: these keep their original sounds — the adhan /
/// muezzin list belongs to the adhan only — and the user may add their
/// own sound file for non-adhan types. The custom file is copied into
/// app documents (so it survives the source being moved/deleted) and
/// stored as `custom:<fileName>` in [prefsKey] with the absolute path
/// in `<prefsKey>_custom_path`, which the native scheduler reads.
class NonAdhanSoundPickerScreen extends StatefulWidget {
  final String prefsKey;
  final String title;

  /// The type's original sound, shown first and used as fallback.
  final String originalSoundId;
  final String originalSoundName;

  const NonAdhanSoundPickerScreen({
    super.key,
    required this.prefsKey,
    required this.title,
    required this.originalSoundId,
    required this.originalSoundName,
  });

  @override
  State<NonAdhanSoundPickerScreen> createState() =>
      _NonAdhanSoundPickerScreenState();
}

class _NonAdhanSoundPickerScreenState extends State<NonAdhanSoundPickerScreen> {
  final AudioPlayer _player = AudioPlayer();
  String? _selected;
  String? _customName;
  bool _playingCustom = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _selected = prefs.getString(widget.prefsKey) ?? widget.originalSoundId;
      _customName = prefs.getString('${widget.prefsKey}_custom_name');
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _select(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(widget.prefsKey, id);
    if (!mounted) return;
    setState(() => _selected = id);
  }

  Future<void> _addCustomSound() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      allowMultiple: false,
    );
    final picked = result?.files.single;
    if (picked?.path == null) return;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/custom_sounds');
    await dir.create(recursive: true);
    final ext = picked!.extension ?? 'mp3';
    final dest = File('${dir.path}/${widget.prefsKey}.$ext');
    await File(picked.path!).copy(dest.path);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('${widget.prefsKey}_custom_path', dest.path);
    await prefs.setString('${widget.prefsKey}_custom_name', picked.name);
    await _select('custom:${dest.uri.pathSegments.last}');
    if (!mounted) return;
    setState(() => _customName = picked.name);
  }

  Future<void> _previewCustom() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString('${widget.prefsKey}_custom_path');
    if (path == null) return;
    if (_playingCustom) {
      await _player.stop();
      if (mounted) setState(() => _playingCustom = false);
      return;
    }
    setState(() => _playingCustom = true);
    _player.onPlayerComplete.first.then((_) {
      if (mounted) setState(() => _playingCustom = false);
    });
    await _player.play(DeviceFileSource(path));
  }

  Widget _optionCard({
    required bool selected,
    required VoidCallback onTap,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GoldCard(
        emphasized: selected,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(14), child: child),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final options = <(String, String)>[
      (widget.originalSoundId, '${widget.originalSoundName} (الأصلي)'),
      ('ibad_al_rahmann_tone', 'نغمة التطبيق'),
      ('saly_3ala_mo7amad', 'الصلاة على النبي ﷺ'),
      ('sabah', 'أذكار الصباح'),
      ('masaa', 'أذكار المساء'),
      ('default', 'نغمة النظام'),
    ];
    final seen = <String>{};
    options.retainWhere((o) => seen.add(o.$1));
    final customSelected = (_selected ?? '').startsWith('custom:');

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title,
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            color: context.goldText,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: context.goldText),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final (id, name) in options)
            _optionCard(
              selected: _selected == id,
              onTap: () => _select(id),
              child: Row(
                children: [
                  Icon(
                    _selected == id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: context.goldText,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      name,
                      style: const TextStyle(fontFamily: AppConsts.cairo),
                    ),
                  ),
                ],
              ),
            ),
          if (_customName != null)
            _optionCard(
              selected: customSelected,
              onTap: () async {
                final prefs = await SharedPreferences.getInstance();
                final path = prefs.getString('${widget.prefsKey}_custom_path');
                if (path != null) {
                  await _select('custom:${path.split('/').last}');
                }
              },
              child: Row(
                children: [
                  Icon(
                    customSelected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: context.goldText,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'صوتي: $_customName',
                      style: const TextStyle(fontFamily: AppConsts.cairo),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      _playingCustom ? Icons.stop : Icons.play_arrow,
                      color: context.goldText,
                    ),
                    onPressed: _previewCustom,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          MetallicButton(
            onPressed: _addCustomSound,
            child: const Text('إضافة صوت من عندي'),
          ),
        ],
      ),
    );
  }
}
