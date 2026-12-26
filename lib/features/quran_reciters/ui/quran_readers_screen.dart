import 'package:flutter/material.dart';
import '../../../core/theme/app_tokens.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/features/quran_reciters/logic/quran_readers_cubit.dart';

import 'widgets/quran_readers_screen_body.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class QuranReadersScreen extends StatelessWidget {
  const QuranReadersScreen({super.key, this.paperColor});
  final Color? paperColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultBg = isDark ? AppTokens.black : AppTokens.white;
    final primaryColor = context.goldText;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: paperColor ?? defaultBg,
      appBar: AppBar(
        title: Text(
          'القــرّاء',
          style: TextStyle(
            fontFamily: AppConsts.expoArabic,
            fontWeight: FontWeight.bold,
            color: primaryColor,
          ),
        ),
        centerTitle: true,
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: primaryColor),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: BlocProvider(
        create: (context) => QuranReadersCubit(),
        child: const QuranReadersScreenBody(),
      ),
    );
  }
}
