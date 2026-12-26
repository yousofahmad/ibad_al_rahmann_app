import 'dart:async';
import '../../core/theme/app_tokens.dart';

import 'package:flutter/material.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/services/overlay_permission_service.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

/// Settings tile for the shared overlay permission (SYSTEM_ALERT_WINDOW).
///
/// The Nekhtem ayah overlay and the صلاتي overlay share ONE permission:
/// if صلاتي already granted it, this tile shows "مفعّل ✓" and never asks
/// again. If it is not granted, the tile offers the enable button, which
/// opens the normal system settings flow (same as صلاتي).
///
/// The tile re-checks the permission when it appears and polls briefly
/// after the user returns from Settings (same pattern as
/// `PrayerFocusScreen._requestOverlayPermission`: the user may take any
/// amount of time granting it there).
class OverlayPermissionTile extends StatefulWidget {
  const OverlayPermissionTile({super.key});

  @override
  State<OverlayPermissionTile> createState() => _OverlayPermissionTileState();
}

class _OverlayPermissionTileState extends State<OverlayPermissionTile> {
  bool? _granted;
  bool _requesting = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final granted = await OverlayPermissionService.isGranted();
    if (!mounted) return;
    setState(() => _granted = granted);
  }

  Future<void> _onEnable() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    final launched = await OverlayPermissionService.request();
    if (!mounted) return;
    if (!launched) {
      setState(() => _requesting = false);
      return;
    }
    // Poll for up to ~30s: the user grants the permission in Settings and
    // comes back whenever they are ready — no fixed wait.
    for (var i = 0; i < 15; i++) {
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted || !_requesting) return;
      final granted = await OverlayPermissionService.isGranted();
      if (!mounted) return;
      if (granted) {
        setState(() {
          _granted = true;
          _requesting = false;
        });
        return;
      }
    }
    if (mounted) {
      setState(() => _requesting = false);
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final granted = _granted == true;
    return GoldCard(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: ListTile(
        tileColor: AppTokens.transparent,
        leading: Icon(
          granted ? Icons.layers : Icons.layers_outlined,
          color: granted ? context.greenText : context.goldText,
        ),
        title: const Text('إذن العرض فوق التطبيقات'),
        subtitle: Text(
          granted
              ? 'مفعّل ✓ — نفس الإذن يستخدمه أوفرلاي صلاتي، ولن يُطلب منك مجدداً'
              : 'غير مفعّل — فعّله لعرض الآية عند فتح القفل',
        ),
        trailing: _granted == null
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : granted
            ? Text(
                'مفعّل ✓',
                style: TextStyle(
                  color: context.greenText,
                  fontWeight: FontWeight.bold,
                ),
              )
            : MetallicButton(
                onPressed: _requesting ? null : _onEnable,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryGold,
                  foregroundColor: MetallicGold.onGold,
                ),
                child: _requesting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: MetallicGold.onGold,
                        ),
                      )
                    : const Text('تفعيل'),
              ),
      ),
    );
  }
}
