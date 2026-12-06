import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'package:ibad_al_rahmann/core/app_colors.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';

/// Help / FAQ for "الحفظ والتسميع" (Nekhtem section).
///
/// Same pattern as [AppFeaturesGuideScreen]: gold header, grouped
/// question/answer cards — but focused only on this section, so the
/// user finds the answer without searching the whole app guide.
class NekhtemHelpScreen extends StatelessWidget {
  const NekhtemHelpScreen({super.key});

  static const List<({String question, String answer})> _faqs = [
    (
      question: 'ليه الآية مش بتظهر لما أفتح الهاتف؟',
      answer:
          'أولاً تأكد أن "إظهار آية عند فتح الهاتف" مفعّلة من إعدادات قسم الحفظ والتسميع. ثانياً التطبيق يحتاج إذن "العرض فوق التطبيقات" — ستظهر لك حالة الإذن في نفس قسم الإعدادات، ولو غير مفعّلة اضغط عليها وفعّلها من إعدادات الهاتف. ثالثاً: بعض الهواتف (هواوي، أوبو، شاومي، سامسونج) تقتل التطبيقات في الخلفية لتوفير البطارية — استثنِ عباد الرحمن من "تحسين البطارية" حتى تظهر الآية بانتظام. ملاحظة: الآية لا توقظ الشاشة أبداً؛ تظهر فقط عندما تفتح الشاشة بنفسك.',
    ),
    (
      question: 'إمتى تتحسب الآية "مقروءة"؟',
      answer:
          'فقط عندما تضغط زر "قرأت ✓" — سواء من هذه الشاشة أو من زر ✓ في الآية التي تظهر عند فتح الهاتف. مجرد ظهور الآية أو تشغيل صوتها أو التمرير لا يحسبها مقروءة. لو ضغطت "لاحقاً" (الساعة) من الآية، لا تُحسب، وتظهر لك نفس الآية في المرة التالية.',
    ),
    (
      question: 'إزاي أغيّر القارئ؟',
      answer:
          'من بطاقة "القارئ والتحميل" في هذه الشاشة: اضغط على اسم القارئ الحالي وستظهر قائمة فيها 41 قارئاً. اختيارك يُحفظ ويُستخدم في تشغيل الآيات هنا وفي الآية التي تظهر عند فتح الهاتف.',
    ),
    (
      question: 'إزاي أحمّل سورة للاستماع من غير إنترنت؟',
      answer:
          'من بطاقة "القارئ والتحميل": زر "تحميل سورة…" يحمّل السورة المختارة حالياً للقارئ المختار. وزر "تحميل القارئ كاملاً" يحمّل الـ 114 سورة مرة واحدة (يحتاج مساحة وإنترنت، ويمكن إلغاؤه في أي وقت). عدد السور المنزّلة يظهر تحت الزر: "X/114 منزّلة".',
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
          'حالياً تظهر عند كل مرة تفتح فيها الهاتف طالما الميزة مفعّلة. نافذة زمنية (مثلاً من 7 صباحاً إلى 11 مساءً) ليست موجودة بعد — يمكنك إيقاف الميزة مؤقتاً من نفس مفتاح الإعدادات.',
    ),
    (
      question: 'هل القراءة هنا تتداخل مع الورد أو حاسب نفسك؟',
      answer:
          'لا — إحصائيات الحفظ والتسميع منفصلة تماماً عن الورد والختمات وعن حاسب نفسك وعن صلاتي. كل قسم له عدّاداته الخاصة.',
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
        title: const Text('مساعدة — الحفظ والتسميع'),
        centerTitle: true,
      ),
      body: ListView(
        padding: EdgeInsets.all(16.w),
        children: [
          Container(
            padding: EdgeInsets.all(16.w),
            decoration: BoxDecoration(
              gradient: AppColors.goldGradient,
              borderRadius: BorderRadius.circular(20.r),
            ),
            child: Text(
              'كل مرة تفتح فيها هاتفك تظهر لك آية من حيث توقفت، فتختم القرآن آيةً آية — اضغط "قرأت ✓" عندما تنتهي من قراءتها.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: AppConsts.expoArabic,
                fontSize: 16.sp,
                fontWeight: FontWeight.bold,
                color: Colors.white,
                height: 1.7,
              ),
            ),
          ),
          SizedBox(height: 12.h),
          ..._faqs.map(
            (faq) => Card(
              margin: EdgeInsets.only(bottom: 10.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16.r),
                side: BorderSide(
                  color: AppColors.primaryGold.withValues(alpha: 0.4),
                ),
              ),
              child: ExpansionTile(
                title: Text(
                  faq.question,
                  style: TextStyle(
                    fontFamily: AppConsts.expoArabic,
                    fontSize: 15.sp,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                iconColor: AppColors.primaryGold,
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
