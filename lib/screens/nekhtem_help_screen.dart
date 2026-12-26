import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/helpers/extensions/theme.dart';

/// Help / FAQ for «آية عند فتح القفل» (the ayah overlay).
///
/// The feature is the overlay only since 2026-12-11; its settings,
/// stats and downloads live behind the الورد اليومي entry, which is
/// where this screen is opened from.
///
/// Same pattern as [AppFeaturesGuideScreen]: gold header, grouped
/// question/answer cards — but focused only on this section, so the
/// user finds the answer without searching the whole app guide.
class NekhtemHelpScreen extends StatelessWidget {
  const NekhtemHelpScreen({super.key});

  static const List<({String question, String answer})> _faqs = [
    (
      question: 'ليه الآية مش بتظهر لما أفتح القفل؟',
      answer:
          'أولاً تأكد أن "إظهار آية عند فتح القفل" مفعّلة من الورد اليومي ← «آية عند فتح القفل». ثانياً التطبيق يحتاج إذن "العرض فوق التطبيقات" — ستظهر لك حالة الإذن في نفس القسم، ولو غير مفعّلة اضغط عليها وفعّلها من إعدادات الهاتف. ثالثاً: لو فعّلت النافذة الزمنية، الآية تظهر داخل ساعاتها فقط. رابعاً: بعض الهواتف (هواوي، أوبو، شاومي، سامسونج) تقتل التطبيقات في الخلفية لتوفير البطارية — استثنِ عباد الرحمن من "تحسين البطارية" حتى تظهر الآية بانتظام. ملاحظة: الآية لا توقظ الشاشة أبداً؛ تظهر فقط عندما تفتح الشاشة بنفسك.',
    ),
    (
      question: 'إمتى تتحسب الآية "مقروءة"؟',
      answer:
          'فقط عندما تضغط زر ✓ الأخضر في الآية التي تظهر عند فتح القفل. بمجرد الضغط تُسجَّل القراءة فورًا، وتختفي النافذة، وتنتقل للآية التالية. مجرد ظهور الآية أو تشغيل صوتها أو التصفح بالأسهم لا يحسبها مقروءة. لو ضغطت زر «لاحقاً» (الساعة بسهم) لا تُحسب، وتظهر لك نفس الآية في المرة التالية.',
    ),
    (
      question: 'إزاي أغيّر القارئ؟',
      answer:
          'من الورد اليومي ← «آية عند فتح القفل» ← بطاقة "القارئ والتحميل": اضغط على اسم القارئ الحالي وستظهر قائمة فيها 48 قارئاً. اختيارك يُحفظ ويُستخدم في تشغيل صوت الآية عند فتح القفل.',
    ),
    (
      question: 'إزاي أحمّل سورة للاستماع من غير إنترنت؟',
      answer:
          'من بطاقة "القارئ والتحميل" في «آية عند فتح القفل» بالورد اليومي: زر تحميل السورة يحمّل السورة الحالية للقارئ المختار. وزر "تحميل القارئ كاملاً" يحمّل الـ 114 سورة مرة واحدة — قبل أن يبدأ سيعرض لك الحجم التقريبي ويطلب تأكيدك، ويمكن إلغاؤه في أي وقت، والسور المنزّلة لا تُحمَّل من جديد. عدد السور المنزّلة يظهر تحت الزر: "X/114 منزّلة".',
    ),
    (
      question: 'إيه تقدّم الختمة؟',
      answer:
          'الختمة هنا تُقاس بالآيات: كل آية مميزة تضغط عليها "قرأت ✓" تزيد العدّاد، حتى 6,236 آية (كل آيات القرآن). عند اكتمال 6,236 آية تكتمل الختمة وتبدأ ختمة جديدة تلقائياً، وعدد الختمات المكتملة يظهر تحت الشريط.',
    ),
    (
      question: 'إيه "عدد الحروف"؟',
      answer:
          'مجموع الحروف العربية في الآيات التي سجلتها كمقروءة (من حرف الألف إلى الياء فقط) — من غير حساب التشكيل أو المسافات أو علامات الوقف.',
    ),
    (
      question: 'الآية بتظهر في وقت معين ولا طول اليوم؟',
      answer:
          'الافتراضي: تظهر عند كل مرة تفتح فيها الهاتف طالما الميزة مفعّلة. ولو أردت ساعات معينة فقط، فعّل «نافذة زمنية» من إعدادات «آية عند فتح القفل» في الورد اليومي وحدّد من/إلى (مثلاً من 7 صباحاً إلى 11 مساءً) — خارج النافذة لن تظهر الآية.',
    ),
    (
      question: 'هل القراءة هنا تتداخل مع الورد أو حاسب نفسك؟',
      answer:
          'لا — إحصائيات «آية عند فتح القفل» منفصلة تماماً عن الورد والختمات وعن حاسب نفسك وعن صلاتي. كل قسم له عدّاداته الخاصة، وتجد إحصائياتها في الورد اليومي ← «آية عند فتح القفل».',
    ),
    (
      question: 'التطبيق بيستهلك البطارية بسبب الآية؟',
      answer:
          'الآية نفسها لا تعمل في الخلفية باستمرار؛ تظهر فقط لحظة فتح الشاشة. لو لاحظت استهلاكاً، تأكد أن تحميل القارئ كاملاً اكتمل (التحميل يستهلك البطارية والإنترنت أثناء تنفيذه فقط)، وأن التطبيق مستثنى من تحسين البطارية بالطريقة الصحيحة بدلاً من منعه.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مساعدة — آية عند فتح القفل'),
        centerTitle: true,
      ),
      body: ListView(
        padding: EdgeInsets.all(16.w),
        children: [
          GoldCard(
            padding: EdgeInsets.all(16.w),
            borderRadius: BorderRadius.circular(20.r),
            child: Text(
              'كل مرة تفتح فيها هاتفك تظهر لك آية من حيث توقفت، فتختم القرآن آيةً آية — اضغط ✓ عندما تنتهي من قراءتها فتُسجَّل فورًا وتنتقل للآية التالية.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontSize: 16.sp,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).brightness == Brightness.dark
                    ? AppTokens.white
                    : AppTokens.black87,
                height: 1.7,
              ),
            ),
          ),
          SizedBox(height: 12.h),
          ..._faqs.map(
            (faq) => GoldCard(
              margin: EdgeInsets.only(bottom: 10.h),
              borderRadius: BorderRadius.circular(16.r),
              child: ExpansionTile(
                backgroundColor: AppTokens.transparent,
                collapsedBackgroundColor: AppTokens.transparent,
                title: Text(
                  faq.question,
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 15.sp,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                iconColor: context.goldText,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 16.h),
                    child: Text(
                      faq.answer,
                      style: TextStyle(fontSize: 14.sp, height: 1.7),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
