import 'package:flutter/material.dart';
import '../../../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import '../../../main.dart';
import '../bloc/khatma_cubit.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'isolated_wird_screen.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

class WirdListScreen extends StatelessWidget {
  final String khatmaId;
  final bool showPrevious;

  const WirdListScreen({
    super.key,
    required this.khatmaId,
    required this.showPrevious,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppTokens.black : AppTokens.cFFF5F5F5;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Text(
          showPrevious ? "الأوراد السابقة" : "الأوراد القادمة",
          style: TextStyle(
            color: context.goldText,
            fontFamily: AppConsts.expoArabic,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: AppTokens.transparent,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: AppTokens.goldBright),
      ),
      body: ValueListenableBuilder(
        valueListenable: Hive.box('appDataBox').listenable(),
        builder: (context, box, _) {
          return BlocBuilder<KhatmaCubit, KhatmaState>(
            builder: (context, state) {
              if (state is KhatmaLoaded) {
                final khatma = state.khatmas.firstWhere(
                  (k) => k.id == khatmaId,
                );
                final currentIndex = khatma.currentWirdIndex;

                // Filter
                final wirds = showPrevious
                    ? khatma.wirds.sublist(0, currentIndex)
                    : khatma.wirds.sublist(currentIndex + 1);

                if (wirds.isEmpty) {
                  return Center(
                    child: Text(
                      showPrevious
                          ? "لا توجد أوراد سابقة بعد"
                          : "لا توجد أوراد قادمة",
                      style: TextStyle(
                        fontSize: 18,
                        color: isDark ? AppTokens.white54 : AppTokens.black54,
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: wirds.length,
                  itemBuilder: (context, index) {
                    final wird = wirds[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 15),
                      child: GoldCard(
                        emphasized: wird.isCompleted,
                        borderRadius: BorderRadius.circular(15),
                        padding: const EdgeInsets.all(16),
                        onTap: () {
                          navigatorKey.currentState!.push(
                            MaterialPageRoute(
                              builder: (_) => IsolatedWirdScreen(
                                isWirdMode: true,
                                khatmaId: khatmaId,
                                wirdIndex: wird.wirdIndex,
                                targetStartPage: wird.startPage,
                                targetEndPage: wird.endPage,
                              ),
                            ),
                          );
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  "الورد ${wird.wirdIndex + 1}",
                                  style: TextStyle(
                                    color: context.goldText,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (wird.isCompleted)
                                  FaIcon(
                                    FontAwesomeIcons.circleCheck,
                                    color: context.greenText,
                                    size: 20,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Text(
                                  "من:",
                                  style: TextStyle(
                                    color:
                                        (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? AppTokens.goldCream
                                        : AppTokens.goldOnLight),
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  "سورة ${wird.startSurahName} - آية ${wird.startAyah}",
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Text(
                                  "إلى:",
                                  style: TextStyle(
                                    color:
                                        (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? AppTokens.goldCream
                                        : AppTokens.goldOnLight),
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  "سورة ${wird.endSurahName} - آية ${wird.endAyah}",
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFE9CE85,
                                ).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                "صفحة ${wird.startPage} إلى ${wird.endPage}",
                                style: TextStyle(
                                  color: context.goldText,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              }
              return const SizedBox.shrink();
            },
          );
        },
      ),
    );
  }
}
