import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/widgets/gold_popup.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';
import 'package:ibad_al_rahmann/core/widgets/salati_status_button.dart';

Widget _host(Widget child) => MaterialApp(
  theme: ThemeData.dark(),
  home: Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('GoldPopup: medallion, title, metallic + outlined buttons', (
    tester,
  ) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) {
            ctx = context;
            return const SizedBox();
          },
        ),
      ),
    );
    final future = GoldPopup.show<bool>(
      ctx,
      title: 'تم حفظ الورد',
      message: 'تقبل الله منك',
      primaryLabel: 'تمام',
      secondaryLabel: 'إغلاق',
    );
    await tester.pumpAndSettle();
    expect(find.byType(GoldCard), findsOneWidget);
    expect(find.byType(GoldMedallion), findsOneWidget);
    expect(find.text('تم حفظ الورد'), findsOneWidget);
    expect(find.byType(MetallicButton), findsOneWidget);
    expect(find.byType(MetallicOutlinedButton), findsOneWidget);
    await tester.tap(find.text('تمام'));
    await tester.pumpAndSettle();
    expect(await future, isTrue);
  });

  testWidgets('GoldPopup.confirm returns false on cancel', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) {
            ctx = context;
            return const SizedBox();
          },
        ),
      ),
    );
    final future = GoldPopup.confirm(ctx, title: 'حذف؟');
    await tester.pumpAndSettle();
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(await future, isFalse);
  });

  testWidgets('GoldToast shows, replaces, and sits above a modal sheet', (
    tester,
  ) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) {
            ctx = context;
            return const SizedBox();
          },
        ),
      ),
    );
    showModalBottomSheet<void>(
      context: ctx,
      builder: (_) => const SizedBox(height: 200, child: Text('شيت')),
    );
    await tester.pumpAndSettle();
    GoldToast.show(ctx, 'تم الحفظ');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('تم الحفظ'), findsOneWidget);
    expect(find.byType(GoldMedallion), findsOneWidget);
    // Same-key/new message replaces instead of stacking.
    GoldToast.show(ctx, 'تم النسخ');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('تم الحفظ'), findsNothing);
    expect(find.text('تم النسخ'), findsOneWidget);
    // Unified success lifetime: gone after 2s.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('تم النسخ'), findsNothing);
  });

  testWidgets('GoldPopup renders above a modal sheet', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) {
            ctx = context;
            return const SizedBox();
          },
        ),
      ),
    );
    showModalBottomSheet<void>(
      context: ctx,
      builder: (_) => const SizedBox(height: 200, child: Text('شيت')),
    );
    await tester.pumpAndSettle();
    final future = GoldPopup.show<bool>(ctx, title: 'أتممت الختمة');
    await tester.pumpAndSettle();
    expect(find.text('أتممت الختمة'), findsOneWidget);
    await tester.tap(find.text('تمام'));
    await tester.pumpAndSettle();
    expect(await future, isTrue);
  });

  testWidgets('SalatiStatusButton keeps status colours, centred label', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      _host(
        SalatiStatusButton(
          status: SalatiStatus.onTime,
          label: 'في وقتها',
          icon: Icons.check_rounded,
          onPressed: () => tapped = true,
        ),
      ),
    );
    expect(find.text('في وقتها'), findsOneWidget);
    final container = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('في وقتها'),
            matching: find.byType(Container),
          )
          .first,
    );
    final decoration = container.decoration! as BoxDecoration;
    final gradient = decoration.gradient! as LinearGradient;
    expect(gradient.colors, contains(const Color(0xFF2E7D32)));
    await tester.tap(find.text('في وقتها'));
    expect(tapped, isTrue);
  });
}
