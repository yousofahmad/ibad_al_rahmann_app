import 'package:flutter/material.dart';
import '../../../../core/theme/app_tokens.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/screen_details.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/logic/quran_readers_cubit.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class RecitersSearchBar extends StatelessWidget {
  const RecitersSearchBar({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = context.goldText;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppTokens.black : AppTokens.white,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(
          color: primaryColor.withValues(alpha: isDark ? 0.35 : 0.35),
        ),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? AppTokens.black.withValues(alpha: 0.3)
                : primaryColor.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: TextField(
        textAlign: TextAlign.right,
        textDirection: TextDirection.rtl,
        style: TextStyle(
          fontFamily: AppConsts.cairo,
          fontSize: context.isLandscape ? 13.sp : 14.sp,
          color: isDark ? AppTokens.white : AppTokens.black87,
        ),
        controller: context.read<QuranReadersCubit>().searchController,
        onChanged: (value) {
          context.read<QuranReadersCubit>().onSearch(value);
        },
        decoration: InputDecoration(
          hintText: 'ابحث باسم القارئ أو الرواية...',
          hintStyle: TextStyle(
            fontFamily: AppConsts.cairo,
            fontSize: context.isLandscape ? 12.sp : 13.sp,
            color: isDark ? AppTokens.white60 : AppTokens.cFF7D6A45,
          ),
          hintTextDirection: TextDirection.rtl,
          contentPadding: EdgeInsets.symmetric(
            vertical: 10.h,
            horizontal: 20.w,
          ),
          border: InputBorder.none,
          prefixIcon: Icon(Icons.search, color: primaryColor, size: 22.sp),
          suffixIcon:
              context.read<QuranReadersCubit>().searchController.text.isNotEmpty
              ? IconButton(
                  icon: Icon(Icons.close, color: primaryColor, size: 18.sp),
                  onPressed: () {
                    context.read<QuranReadersCubit>().searchController.clear();
                    context.read<QuranReadersCubit>().onSearch('');
                  },
                )
              : null,
        ),
      ),
    );
  }
}
