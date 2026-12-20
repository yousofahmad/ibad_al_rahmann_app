import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../core/app_colors.dart';
import 'gradient_icons.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';

/// A small reusable card used in the services grid.
/// Displays a gradient icon and a title, and notifies via [onTap] when tapped.
/// Intended for use on the HomeScreen to represent app features (e.g. أذكار الصباح).
class ServiceCard extends StatelessWidget {
  final String name;
  final IconData icon;
  final VoidCallback onTap;

  const ServiceCard({
    super.key,
    required this.name,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // Handle tap events coming from the parent
      onTap: onTap,
      child: GoldCard(
        borderRadius: BorderRadius.circular(16.r),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Custom gradient icon widget (keeps visual style consistent)
            GradientIcon(icon, size: 35.sp),
            SizedBox(height: 12.h),
            // Service title shown below the icon
            Text(
              name,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).brightness == Brightness.dark
                    ? AppColors.primaryGold
                    : AppColors.goldOnLight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
