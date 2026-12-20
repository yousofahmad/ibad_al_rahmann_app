import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/helpers/app_formatters.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/services/prayer_service.dart';
import 'package:ibad_al_rahmann/screens/prayer_alarms_screen.dart';
import 'package:ibad_al_rahmann/core/constants/prayer_text_data.dart';
import 'dart:async';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

class PrayerDetailModal extends StatefulWidget {
  final ExtendedPrayer prayer;
  const PrayerDetailModal({super.key, required this.prayer});

  @override
  State<PrayerDetailModal> createState() => _PrayerDetailModalState();
}

class _PrayerDetailModalState extends State<PrayerDetailModal> {
  // Mode-only modal (decision #7): the alarms screen is the full editor
  // (time, sound, iqama). This modal only switches the adhan mode.
  String _adhanMode = 'sound'; // 'sound' | 'silent_notif' | 'none'

  @override
  void initState() {
    super.initState();
    _loadNotifStatus();
  }

  /// Returns the correct SharedPreferences key for this prayer's notification toggle
  String _getNotifKey() {
    final id = widget.prayer.id.toLowerCase();
    // Fard prayers use notif_prayer_<id>
    if (widget.prayer.prayer != null) {
      return 'notif_prayer_$id';
    }
    // Non-fard prayers use their specific keys
    switch (id) {
      case 'duha':
        return 'notif_duha';
      case 'sunrise':
        return 'notif_sunrise';
      case 'qiyam':
      case 'witr':
        return 'notif_qiyam';
      case 'first_third':
        return 'notif_first_third';
      case 'last_third':
        return 'notif_qiyam';
      case 'midnight':
        return 'notif_midnight';
      default:
        return 'notif_prayer_$id';
    }
  }

  /// Returns the default enabled state for this prayer's notification
  bool _getNotifDefault() {
    final id = widget.prayer.id.toLowerCase();
    // Fard prayers default to ON, non-fard default to OFF
    if (widget.prayer.prayer != null) return true;
    if (id == 'sunrise') return true;
    // Duha defaults to ON — same as the alarms screen (the scheduler key
    // duha_mode_notif defaults to 'sound'). The modal used to show OFF here
    // while the alarms screen showed ON.
    if (id == 'duha') return true;
    return false;
  }

  /// The adhan-mode key for this prayer. Qiyam and last_third share the
  /// 'Last_third' key — the one the scheduler reads and the alarms screen
  /// writes (decision #6: the two controls write the same keys).
  String _modeCapKey() {
    final id = widget.prayer.id.toLowerCase();
    if (id == 'qiyam' || id == 'last_third') return 'Last_third';
    return widget.prayer.id[0].toUpperCase() + widget.prayer.id.substring(1);
  }

  Future<void> _loadNotifStatus() async {
    final prefs = CacheHelper.prefs;
    final key = _modeCapKey();
    final legacyBool = prefs.getBool(_getNotifKey()) ?? _getNotifDefault();
    setState(() {
      _adhanMode =
          prefs.getString('adhan_mode_$key') ?? (legacyBool ? 'sound' : 'none');
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final containerColor = isDark ? const Color(0xFF000000) : Colors.white;
    final borderColor = isDark ? const Color(0xFFE9CE85).withValues(alpha: 0.3) : Colors.black12;
    final textColor = isDark ? Colors.white : Colors.black87;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      ),
      padding: const EdgeInsets.only(top: 24, left: 24, right: 24, bottom: 0),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFFE9CE85).withValues(alpha: 0.3) : Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.prayer.name,
                    style: const TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      color: Color(0xFFE9CE85),
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    PrayerService().formatTime(widget.prayer.time),
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      color: textColor,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Religious Text Card
              if (prayerDescriptions.containsKey(widget.prayer.id))
                Container(
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.only(bottom: 24),
                  decoration: BoxDecoration(
                    color: containerColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (Theme.of(context).brightness == Brightness.dark ? const Color(0xFFE9CE85) : const Color(0xFF7A5514)).withValues(alpha: 0.2),
                    ),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 5,
                              offset: const Offset(0, 2),
                            ),
                          ],
                  ),
                  child: Text(
                    prayerDescriptions[widget.prayer.id]!,
                    style: TextStyle(
                      fontFamily: AppConsts.expoArabic,
                      color: textColor,
                      fontSize: 14,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.justify,
                    // textDirection: TextDirection.rtl,
                  ),
                ),

              // Smart Timer Section
              _buildSmartTimer(isDark),
              const SizedBox(height: 16),

              if (widget.prayer.prayer != null ||
                  widget.prayer.id == 'duha' ||
                  widget.prayer.id == 'witr' ||
                  widget.prayer.id == 'sunrise' ||
                  widget.prayer.id == 'first_third' ||
                  widget.prayer.id == 'midnight' ||
                  widget.prayer.id == 'last_third') ...[
                // Adhan mode only (decision #7) — the alarms screen is the
                // full editor (time, sound, iqama).
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: containerColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: borderColor),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 5,
                              offset: const Offset(0, 2),
                            ),
                          ],
                  ),
                  child: Column(
                    children: [
                      // Adhan Mode 3-way
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.notifications_active,
                          color: Color(0xFFE9CE85),
                        ),
                        title: Text(
                          "تنبيه الأذان",
                          style: TextStyle(
                            fontFamily: AppConsts.expoArabic,
                            color: textColor,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          _adhanMode == 'sound'
                              ? 'صوت + إشعار'
                              : _adhanMode == 'silent_notif'
                              ? 'إشعار بدون صوت'
                              : 'مُعطَّل',
                          style: TextStyle(
                            fontFamily: AppConsts.cairo,
                            color: (Theme.of(context).brightness == Brightness.dark ? const Color(0xFFB8A888) : const Color(0xFF6B5B3E)),
                            fontSize: 12,
                          ),
                        ),
                        trailing: _buildModeSelector(_adhanMode, (v) async {
                          setState(() => _adhanMode = v);
                          final prefs = CacheHelper.prefs;
                          final capKey = _modeCapKey();
                          await prefs.setString('adhan_mode_$capKey', v);
                          await prefs.setBool(_getNotifKey(), v != 'none');
                          if (widget.prayer.id == 'last_third' ||
                              widget.prayer.id == 'qiyam') {
                            await prefs.setString('qiyam_mode_notif', v);
                            await prefs.setBool('notif_qiyam', v != 'none');
                          }
                          // Duha special case (same pattern as qiyam): the
                          // scheduler reads duha_mode_notif, not adhan_mode_Duha
                          // — without this the modal toggle did nothing.
                          // The generic line above already writes notif_duha.
                          if (widget.prayer.id == 'duha') {
                            await prefs.setString('duha_mode_notif', v);
                          }
                          PrayerService().scheduleNotificationsDebounced();
                        }),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Link to the full editor (decision #7).
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PrayerAlarmsScreen(),
                      ),
                    );
                  },
                  icon: const Icon(
                    Icons.tune,
                    color: Color(0xFFE9CE85),
                    size: 18,
                  ),
                  label: const Text(
                    "للضبط الكامل (الوقت والنغمة والإقامة) — من شاشة التنبيهات",
                    style: TextStyle(
                      fontFamily: AppConsts.cairo,
                      color: Color(0xFFE9CE85),
                      fontSize: 12,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 24),
              MetallicButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFE9CE85),
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: const Text(
                  "إغلاق",
                  style: TextStyle(
                    fontFamily: AppConsts.cairo,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSmartTimer(bool isDark) {
    return StreamBuilder(
      stream: Stream.periodic(const Duration(seconds: 1)),
      builder: (context, snapshot) {
        final now = DateTime.now();
        final prayerTime = widget.prayer.time;
        final isFuture = prayerTime.isAfter(now);
        final diff = isFuture
            ? prayerTime.difference(now)
            : now.difference(prayerTime);

        String twoDigits(int n) => n.toString().padLeft(2, "0");
        final timerStr =
            "${twoDigits(diff.inHours)}:${twoDigits(diff.inMinutes.remainder(60))}:${twoDigits(diff.inSeconds.remainder(60))}";

        return Container(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF000000) : Colors.grey[100],
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: isFuture
                  ? const Color(0xFFE9CE85)
                  : (isDark ? const Color(0xFFE9CE85).withValues(alpha: 0.3) : Colors.black12),
            ),
          ),
          child: Column(
            children: [
              if (isFuture) ...[
                Text(
                  widget.prayer.prayer != null
                      ? "متبقي على الأذان"
                      : "متبقي على الموعد",
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    color: (Theme.of(context).brightness == Brightness.dark ? const Color(0xFFB8A888) : const Color(0xFF6B5B3E)),
                    fontSize: 14,
                  ),
                ),
              ] else ...[
                Text(
                  widget.prayer.prayer != null
                      ? "مر على الأذان"
                      : "مر على الموعد",
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    color: (Theme.of(context).brightness == Brightness.dark ? const Color(0xFFB8A888) : const Color(0xFF6B5B3E)),
                    fontSize: 14,
                  ),
                ),
              ],
              const SizedBox(height: 5),
              Text(
                AppFormatters.toArabicDigits(timerStr),
                style: TextStyle(
                  fontFamily: AppConsts.expoArabic,
                  color: isFuture
                      ? const Color(0xFFE9CE85)
                      : (isDark ? Colors.white : Colors.black),
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Compact 3-icon mode selector: 🔔 sound | 🔕 silent | ✖ none
  Widget _buildModeSelector(String current, ValueChanged<String> onChanged) {
    final modes = [
      ('sound', Icons.volume_up, const Color(0xFFE9CE85)),
      ('silent_notif', Icons.notifications_outlined, Colors.blueGrey),
      ('none', Icons.block_outlined, Colors.red),
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: modes.map((m) {
        final selected = current == m.$1;
        return GestureDetector(
          onTap: () => onChanged(m.$1),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 30,
            height: 30,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: selected ? m.$3 : Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? m.$3 : Colors.grey.withAlpha(80),
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Icon(
              m.$2,
              size: 15,
              color: selected ? Colors.white : Colors.grey,
            ),
          ),
        );
      }).toList(),
    );
  }
}
