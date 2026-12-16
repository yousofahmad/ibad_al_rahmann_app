import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import '../bloc/khatma_cubit.dart';
import '../utils/wird_calculator.dart';
import 'package:ibad_al_rahmann/core/helpers/cache_helper.dart';
import 'package:ibad_al_rahmann/core/widgets/metallic_button.dart';

class NewKhatmaScreen extends StatefulWidget {
  const NewKhatmaScreen({super.key});

  @override
  State<NewKhatmaScreen> createState() => _NewKhatmaScreenState();
}

class _NewKhatmaScreenState extends State<NewKhatmaScreen> {
  final TextEditingController _nameController = TextEditingController(text: "");

  // Mode selection
  bool _isByAmount = false;

  // Simple duration selection
  int _totalDays = 30; // 1 to 365

  // Start date & past progress
  bool _isCustomStartDate = false;
  DateTime _startDate = DateTime.now();
  int _initialCompletedWirds = 0;

  // Amount selection
  int _amountValue = 1;
  WirdUnit _selectedUnit = WirdUnit.page;

  int _startJuz = 1;
  int _startPage = 1; // For page-based start selection (1-604)
  bool _startByJuz = true; // Toggle: start by juz or page
  String _reminderType = 'none'; // none, daily, prayer
  String _noneDivision =
      'daily'; // sub-choice when _reminderType == 'none': daily or prayer

  // Daily reminder time
  TimeOfDay _dailyTime = const TimeOfDay(hour: 20, minute: 0);

  // Custom Adhan delay (minutes after prayer for Wird notification)
  int _adhanDelayMinutes = 30;

  // Prayer start calculation preference
  bool _startPrayerFromBeginningOfDay = true;

  bool _isLoading = false;

  // Accountability Label Selection
  List<String> _accountabilityLabels = [];
  String _selectedAccountabilityLabel = '+ بند جديد بنفس اسم الختمة';

  @override
  void initState() {
    super.initState();
    _loadAccountabilityLabels();
  }

  void _loadAccountabilityLabels() {
    final prefs = CacheHelper.prefs;
    final defaultQuran = ['ورد التلاوة', 'حفظ جديد', 'مراجعة', 'سماع قرآن'];
    final custom = prefs.getStringList('custom_items_temp_quran') ?? [];
    final deleted = (prefs.getStringList('deleted_items_temp_quran') ?? [])
        .toSet();

    final List<String> items = [
      ...defaultQuran.where((e) => !deleted.contains(e)),
      ...custom.where((e) => !deleted.contains(e)),
    ];

    setState(() {
      _accountabilityLabels = items;
      _accountabilityLabels.add('+ بند جديد بنفس اسم الختمة');
    });
  }

  /// Remaining pages from the chosen start point
  int get _remainingPages {
    if (_startByJuz) {
      return WirdCalculator.getRemainingPages(_startJuz);
    }
    return 604 - _startPage + 1;
  }

  /// Whether the division is prayer-based (5 wirds/day)
  bool get _isPerPrayer =>
      _reminderType == 'prayer' ||
      (_reminderType == 'none' && _noneDivision == 'prayer');

  /// The actual division type to store (daily or prayer)
  String get _effectiveDivision =>
      _reminderType == 'none' ? _noneDivision : _reminderType;

  /// Pages per day, dynamically computed based on mode and division type
  int get _pagesPerDay {
    if (!_isByAmount) {
      int speed = (_remainingPages / _totalDays).ceil();
      return speed > 0 ? speed : 1;
    }
    // Amount mode: depends on whether daily or per-prayer
    return WirdCalculator.getPagesPerDay(
      amount: _amountValue,
      unit: _selectedUnit,
      isPerPrayer: _isPerPrayer,
    );
  }

  /// Effective start page based on toggle
  int get _effectiveStartPage {
    if (_startByJuz) {
      return WirdCalculator.juzStartPages[_startJuz - 1];
    }
    return _startPage;
  }

  /// Total estimated days dynamically calculated
  int get _estimatedDays {
    if (!_isByAmount) {
      return _totalDays;
    }

    // Amount mode logic...
    if (_selectedUnit == WirdUnit.juz) {
      int remainingJuzs = 31 - _startJuz;
      return (remainingJuzs / _amountValue).ceil();
    } else if (_selectedUnit == WirdUnit.quarter) {
      // 8 quarters per juz, 240 total
      int totalQuarters = (31 - _startJuz) * 8;
      return (totalQuarters / _amountValue).ceil();
    } else {
      // Pages
      int remaining = 604 - _effectiveStartPage + 1;
      int ppd = _pagesPerDay;
      if (ppd <= 0) ppd = 1;
      return (remaining / ppd).ceil();
    }
  }

  /// Whether "Distribute over prayers" should be enabled
  /// (disabled if less than 5 pages per day)
  bool get _canDistributeOverPrayers {
    if (!_isByAmount) {
      // Allow if average pages per day >= 5
      return (_remainingPages / _totalDays) >= 5;
    }
    // In amount mode, calculate what the per-prayer setting would give
    int ppdIfPrayer = WirdCalculator.getPagesPerDay(
      amount: _amountValue,
      unit: _selectedUnit,
      isPerPrayer: true,
    );
    return ppdIfPrayer >= 5;
  }

  /// Estimated total wirds
  int get _estimatedWirds {
    return _isPerPrayer ? _estimatedDays * 5 : _estimatedDays;
  }

  /// Auto-adjust _totalDays when start point changes (duration mode)
  void _autoAdjustDays() {
    if (!_isByAmount) {
      if (_startByJuz) {
        // Count remaining Juz directly for accurate day count
        _totalDays = 31 - _startJuz;
      } else {
        // Default to roughly 1 Juz (20 pages) per day for the remaining pages
        _totalDays = (_remainingPages / 20).ceil();
      }
      if (_totalDays < 1) _totalDays = 1;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// Days elapsed since the chosen start date
  int get _passedDaysSinceStart {
    if (!_isCustomStartDate) return 0;
    final today = DateTime.now();
    final startDay = DateTime(
      _startDate.year,
      _startDate.month,
      _startDate.day,
    );
    final nowDay = DateTime(today.year, today.month, today.day);
    final diff = nowDay.difference(startDay).inDays;
    return diff > 0 ? diff : 0;
  }

  /// Expected completed wirds based on passed days and division type
  int get _expectedWirdsByDate {
    final passed = _passedDaysSinceStart;
    if (passed == 0) return 0;
    final expected = _isPerPrayer ? passed * 5 : passed;
    return expected.clamp(0, _estimatedWirds);
  }

  void _pickStartDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate.isAfter(now) ? now : _startDate,
      firstDate: DateTime(now.year - 2, 1, 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: 'تاريخ بدء الختمة',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
                  primary: const Color(0xFFD0A871),
                  onPrimary: Colors.black,
                  surface: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF1E1E1E)
                      : Colors.white,
                ),
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
        );
      },
    );
    if (picked != null) {
      setState(() {
        _startDate = picked;
        _initialCompletedWirds = _expectedWirdsByDate;
      });
    }
  }

  void _pickDailyTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _dailyTime,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(
              context,
            ).colorScheme.copyWith(primary: const Color(0xFFD0A871)),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() => _dailyTime = picked);
    }
  }

  void _startKhatma() async {
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("برجاء إدخال اسم الختمة")));
      return;
    }

    setState(() => _isLoading = true);

    final khatmaCubit = context.read<KhatmaCubit>();
    final prefs = CacheHelper.prefs;

    // Save daily time if needed
    if (_reminderType == 'daily') {
      final timeStr =
          '${_dailyTime.hour.toString().padLeft(2, '0')}:${_dailyTime.minute.toString().padLeft(2, '0')}';
      await prefs.setString('wird_daily_time', timeStr);
    }

    // Save custom adhan delay
    await prefs.setInt('wird_adhan_delay_minutes', _adhanDelayMinutes);

    // Determine start parameters
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final timeStr =
        '${_dailyTime.hour.toString().padLeft(2, '0')}:${_dailyTime.minute.toString().padLeft(2, '0')}';

    await khatmaCubit.startNewKhatma(
      id: id,
      name: _nameController.text.trim(),
      totalDays: _estimatedDays,
      unit: _isByAmount ? _selectedUnit : WirdUnit.page,
      notificationType: _effectiveDivision,
      enableNotifications: _reminderType != 'none',
      startJuz: _startByJuz ? _startJuz : 1,
      startFromPage: _startByJuz ? null : _startPage,
      dailyTime: _effectiveDivision == 'daily' ? timeStr : null,
      notificationOffsetMinutes: _adhanDelayMinutes,
      accountabilityLabel: _selectedAccountabilityLabel,
      startFromBeginningOfDay: _startPrayerFromBeginningOfDay,
      startDate: _isCustomStartDate ? _startDate : DateTime.now(),
      initialCompletedWirds: _isCustomStartDate ? _initialCompletedWirds : 0,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("تم بدء الختمة بنجاح!"),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? Colors.black : const Color(0xFFF5F5F5);
    final textColor = isDark ? Colors.white : Colors.black87;
    const goldColor = Color(0xFFD0A871);

    // Auto-disable prayer distribution if not enough pages
    if (_isPerPrayer && !_canDistributeOverPrayers) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            if (_reminderType == 'prayer') _reminderType = 'daily';
            if (_reminderType == 'none' && _noneDivision == 'prayer') {
              _noneDivision = 'daily';
            }
          });
        }
      });
    }

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text(
          "بدء ختمة جديدة",
          style: TextStyle(
            color: goldColor,
            fontFamily: AppConsts.expoArabic,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: goldColor),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ═══ Khatma Name ═══
            _buildCard(
              context: context,
              title: "اسم الختمة",
              icon: FontAwesomeIcons.signature,
              child: TextField(
                controller: _nameController,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: goldColor,
                  fontWeight: FontWeight.bold,
                  fontFamily: AppConsts.cairo,
                ),
                decoration: const InputDecoration(
                  hintText: "مثلاً: ختمة رمضان، الختمة الثالثة",
                  hintStyle: TextStyle(color: Colors.grey, fontSize: 13),
                  enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: Colors.grey),
                  ),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: goldColor),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            // ═══ Mode Selection ═══
            Container(
              decoration: BoxDecoration(
                color: goldColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _isByAmount = false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: !_isByAmount ? goldColor : Colors.transparent,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Center(
                          child: Text(
                            "الختمة بالمدة",
                            style: TextStyle(
                              color: !_isByAmount ? Colors.black : goldColor,
                              fontWeight: FontWeight.bold,
                              fontFamily: AppConsts.cairo,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => _isByAmount = true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: _isByAmount ? goldColor : Colors.transparent,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Center(
                          child: Text(
                            "الختمة بالكمية",
                            style: TextStyle(
                              color: _isByAmount ? Colors.black : goldColor,
                              fontWeight: FontWeight.bold,
                              fontFamily: AppConsts.cairo,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // ═══ المـدة / الكمية ═══
            _buildCard(
              context: context,
              title: _isByAmount ? "كمية القراءة" : "مدة الختمة المُرادة",
              icon: _isByAmount
                  ? FontAwesomeIcons.bookOpenReader
                  : FontAwesomeIcons.stopwatch,
              child: Column(
                children: [
                  const SizedBox(height: 10),

                  if (!_isByAmount)
                    _buildQuantityRow(
                      value: _estimatedDays,
                      min: 1,
                      max: 365,
                      suffix: "$_estimatedDays يوم",
                      onChanged: (v) {
                        setState(() {
                          _totalDays = v;
                        });
                      },
                      goldColor: goldColor,
                    )
                  else
                    Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            DropdownButton<WirdUnit>(
                              value: _selectedUnit,
                              dropdownColor: isDark
                                  ? Colors.black
                                  : Colors.white,
                              style: TextStyle(
                                color: textColor,
                                fontFamily: AppConsts.cairo,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                              underline: const SizedBox(),
                              items: const [
                                DropdownMenuItem(
                                  value: WirdUnit.page,
                                  child: Text("صفحات"),
                                ),
                                DropdownMenuItem(
                                  value: WirdUnit.quarter,
                                  child: Text("أرباع"),
                                ),
                                DropdownMenuItem(
                                  value: WirdUnit.juz,
                                  child: Text("أجزاء"),
                                ),
                              ],
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _selectedUnit = val);
                                }
                              },
                            ),
                            const SizedBox(width: 16),
                            _buildQuantityRow(
                              value: _amountValue,
                              min: 1,
                              max: 20,
                              suffix: "$_amountValue",
                              onChanged: (v) =>
                                  setState(() => _amountValue = v),
                              goldColor: goldColor,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        // Context label showing what the amount means
                        Text(
                          _isPerPrayer ? "بعد كل صلاة (×٥ يومياً)" : "يومياً",
                          style: TextStyle(
                            color: goldColor.withValues(alpha: 0.7),
                            fontSize: 13,
                            fontFamily: AppConsts.cairo,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // ═══ نقطة البداية ═══
            _buildCard(
              context: context,
              title: "نقطة البداية",
              icon: FontAwesomeIcons.bookOpen,
              child: Column(
                children: [
                  // Toggle: start by juz or page
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: goldColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _startByJuz = true;
                              _autoAdjustDays();
                            }),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: _startByJuz
                                    ? goldColor
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Center(
                                child: Text(
                                  "بالجزء",
                                  style: TextStyle(
                                    color: _startByJuz
                                        ? Colors.black
                                        : goldColor,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: AppConsts.cairo,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _startByJuz = false;
                              _autoAdjustDays();
                            }),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: !_startByJuz
                                    ? goldColor
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Center(
                                child: Text(
                                  "بالصفحة",
                                  style: TextStyle(
                                    color: !_startByJuz
                                        ? Colors.black
                                        : goldColor,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: AppConsts.cairo,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (_startByJuz) ...[
                    // Pick starting juz
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          "ابدأ القراءة من:",
                          style: TextStyle(fontSize: 16),
                        ),
                        DropdownButton<int>(
                          value: _startJuz,
                          dropdownColor: isDark
                              ? Colors.black
                              : Colors.white,
                          style: TextStyle(
                            color: textColor,
                            fontFamily: AppConsts.cairo,
                            fontWeight: FontWeight.bold,
                          ),
                          underline: const SizedBox(),
                          items: List.generate(30, (index) => index + 1).map((
                            juz,
                          ) {
                            return DropdownMenuItem<int>(
                              value: juz,
                              child: Text("الجزء $juz"),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() {
                                _startJuz = val;
                                _autoAdjustDays();
                              });
                            }
                          },
                        ),
                      ],
                    ),
                    if (_startJuz > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          "صفحات متبقية: $_remainingPages من 604",
                          style: TextStyle(
                            color: goldColor.withValues(alpha: 0.7),
                            fontSize: 13,
                            fontFamily: AppConsts.cairo,
                          ),
                        ),
                      ),
                  ] else ...[
                    // Pick starting page number
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          "ابدأ من صفحة:",
                          style: TextStyle(fontSize: 16),
                        ),
                        _buildQuantityRow(
                          value: _startPage,
                          min: 1,
                          max: 604,
                          suffix: "$_startPage",
                          onChanged: (v) => setState(() {
                            _startPage = v;
                            _autoAdjustDays();
                          }),
                          goldColor: goldColor,
                        ),
                      ],
                    ),
                    if (_startPage > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          "صفحات متبقية: ${604 - _startPage + 1} من 604",
                          style: TextStyle(
                            color: goldColor.withValues(alpha: 0.7),
                            fontSize: 13,
                            fontFamily: AppConsts.cairo,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 20),

            // ═══ تاريخ بدء الختمة ═══
            _buildCard(
              context: context,
              title: "تاريخ بدء الختمة",
              icon: FontAwesomeIcons.calendarCheck,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Toggle: Today vs Past / Custom Date
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: goldColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _isCustomStartDate = false;
                              _startDate = DateTime.now();
                              _initialCompletedWirds = 0;
                            }),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: !_isCustomStartDate
                                    ? goldColor
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Center(
                                child: Text(
                                  "اليوم (افتراضي)",
                                  style: TextStyle(
                                    color: !_isCustomStartDate
                                        ? Colors.black
                                        : goldColor,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: AppConsts.cairo,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            onTap: () {
                              setState(() {
                                _isCustomStartDate = true;
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: _isCustomStartDate
                                    ? goldColor
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Center(
                                child: Text(
                                  "تاريخ سابق / مخصص",
                                  style: TextStyle(
                                    color: _isCustomStartDate
                                        ? Colors.black
                                        : goldColor,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: AppConsts.cairo,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (_isCustomStartDate) ...[
                    InkWell(
                      onTap: _pickStartDate,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: goldColor.withValues(alpha: 0.06),
                          border: Border.all(
                            color: goldColor.withValues(alpha: 0.4),
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.calendar_month,
                              color: goldColor,
                              size: 22,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    DateFormat(
                                      'EEEE، d MMMM yyyy',
                                      'ar',
                                    ).format(_startDate),
                                    style: TextStyle(
                                      color: textColor,
                                      fontWeight: FontWeight.bold,
                                      fontFamily: AppConsts.cairo,
                                      fontSize: 14,
                                    ),
                                  ),
                                  if (_passedDaysSinceStart > 0)
                                    Text(
                                      "بدأت منذ $_passedDaysSinceStart يوم",
                                      style: TextStyle(
                                        color: goldColor.withValues(alpha: 0.8),
                                        fontSize: 12,
                                        fontFamily: AppConsts.cairo,
                                      ),
                                    )
                                  else
                                    const Text(
                                      "تاريخ اليوم أو تاريخ قادم",
                                      style: TextStyle(
                                        color: Colors.grey,
                                        fontSize: 12,
                                        fontFamily: AppConsts.cairo,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.edit_calendar,
                              color: goldColor,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    // ── اختيار عدد الأوراد المنجزة ──
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.black
                            : const Color(0xFFFAF6EE),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: goldColor.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const FaIcon(
                                FontAwesomeIcons.circleCheck,
                                color: goldColor,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                "عدد الأوراد المنجزة حتى الآن:",
                                style: TextStyle(
                                  color: textColor,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: AppConsts.cairo,
                                  fontSize: 13.5,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Center(
                            child: _buildQuantityRow(
                              value: _initialCompletedWirds,
                              min: 0,
                              max: _estimatedWirds,
                              suffix:
                                  "$_initialCompletedWirds من أصل $_estimatedWirds ورد",
                              onChanged: (v) {
                                setState(() {
                                  _initialCompletedWirds = v;
                                });
                              },
                              goldColor: goldColor,
                            ),
                          ),
                          const SizedBox(height: 10),
                          // Quick selection chips
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: [
                              ActionChip(
                                label: const Text("لم أبدأ (0)"),
                                labelStyle: TextStyle(
                                  color: _initialCompletedWirds == 0
                                      ? Colors.black
                                      : goldColor,
                                  fontFamily: AppConsts.cairo,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                ),
                                backgroundColor: _initialCompletedWirds == 0
                                    ? goldColor
                                    : goldColor.withValues(alpha: 0.1),
                                onPressed: () {
                                  setState(() => _initialCompletedWirds = 0);
                                },
                              ),
                              if (_expectedWirdsByDate > 0 &&
                                  _expectedWirdsByDate <= _estimatedWirds)
                                ActionChip(
                                  label: Text(
                                    "متوافق مع التاريخ ($_expectedWirdsByDate)",
                                  ),
                                  labelStyle: TextStyle(
                                    color: _initialCompletedWirds ==
                                            _expectedWirdsByDate
                                        ? Colors.black
                                        : goldColor,
                                    fontFamily: AppConsts.cairo,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  backgroundColor: _initialCompletedWirds ==
                                          _expectedWirdsByDate
                                      ? goldColor
                                      : goldColor.withValues(alpha: 0.1),
                                  onPressed: () {
                                    setState(
                                      () => _initialCompletedWirds =
                                          _expectedWirdsByDate,
                                    );
                                  },
                                ),
                              if (_estimatedWirds >= 4)
                                ActionChip(
                                  label: Text(
                                    "النصف (${(_estimatedWirds / 2).round()})",
                                  ),
                                  labelStyle: TextStyle(
                                    color: _initialCompletedWirds ==
                                            (_estimatedWirds / 2).round()
                                        ? Colors.black
                                        : goldColor,
                                    fontFamily: AppConsts.cairo,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  backgroundColor: _initialCompletedWirds ==
                                          (_estimatedWirds / 2).round()
                                      ? goldColor
                                      : goldColor.withValues(alpha: 0.1),
                                  onPressed: () {
                                    setState(
                                      () => _initialCompletedWirds =
                                          (_estimatedWirds / 2).round(),
                                    );
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          // Dynamic Status message
                          if (_passedDaysSinceStart > 0) ...[
                            if (_initialCompletedWirds < _expectedWirdsByDate)
                              Text(
                                "⚠️ سيتم احتساب تأخير بمقدار ${_expectedWirdsByDate - _initialCompletedWirds} ورد للبدء في تعويضه.",
                                style: const TextStyle(
                                  color: Colors.orangeAccent,
                                  fontSize: 12,
                                  fontFamily: AppConsts.cairo,
                                  fontWeight: FontWeight.bold,
                                ),
                              )
                            else if (_initialCompletedWirds ==
                                _expectedWirdsByDate)
                              const Text(
                                "🌟 أنت في الموعد المحدد تماماً بحسب تاريخ البدء.",
                                style: TextStyle(
                                  color: Colors.green,
                                  fontSize: 12,
                                  fontFamily: AppConsts.cairo,
                                  fontWeight: FontWeight.bold,
                                ),
                              )
                            else
                              Text(
                                "🌟 ممتاز! أنت متقدم بمقدار ${_initialCompletedWirds - _expectedWirdsByDate} ورد عن الجدول.",
                                style: const TextStyle(
                                  color: Colors.green,
                                  fontSize: 12,
                                  fontFamily: AppConsts.cairo,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 20),

            // ═══ التوزيع والتذكير ═══
            _buildCard(
              context: context,
              title: "التوزيع والتذكير",
              icon: FontAwesomeIcons.bell,
              child: RadioGroup<String>(
                groupValue: _reminderType,
                onChanged: (v) {
                  if (v != null) setState(() => _reminderType = v);
                },
                child: Column(
                  children: [
                    // ── 1. بدون تذكير ──
                    RadioListTile<String>(
                      title: const Text("بدون تذكير"),
                      value: 'none',
                      groupValue: _reminderType,
                      activeColor: goldColor,
                      onChanged: (val) => setState(() => _reminderType = val!),
                    ),
                    // Sub-selector for division when بدون تذكير
                    if (_reminderType == 'none')
                      Padding(
                        padding: const EdgeInsets.only(
                          right: 32,
                          left: 16,
                          bottom: 8,
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            color: goldColor.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  onTap: () =>
                                      setState(() => _noneDivision = 'daily'),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _noneDivision == 'daily'
                                          ? goldColor
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Center(
                                      child: Text(
                                        "مرة في اليوم",
                                        style: TextStyle(
                                          color: _noneDivision == 'daily'
                                              ? Colors.black
                                              : goldColor,
                                          fontWeight: FontWeight.bold,
                                          fontFamily: AppConsts.cairo,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Expanded(
                                child: GestureDetector(
                                  onTap: () {
                                    if (_canDistributeOverPrayers) {
                                      setState(() => _noneDivision = 'prayer');
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _noneDivision == 'prayer'
                                          ? goldColor
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Center(
                                      child: Text(
                                        "بعد كل صلاة",
                                        style: TextStyle(
                                          color: !_canDistributeOverPrayers
                                              ? Colors.grey
                                              : (_noneDivision == 'prayer'
                                                    ? Colors.black
                                                    : goldColor),
                                          fontWeight: FontWeight.bold,
                                          fontFamily: AppConsts.cairo,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // ── 2. تذكير يومي ──
                    RadioListTile<String>(
                      title: const Text("تذكير يومي للورد"),
                      value: 'daily',
                      groupValue: _reminderType,
                      activeColor: goldColor,
                      onChanged: (val) => setState(() => _reminderType = val!),
                    ),
                    if (_reminderType == 'daily')
                      Padding(
                        padding: const EdgeInsets.only(right: 32, bottom: 8),
                        child: InkWell(
                          onTap: _pickDailyTime,
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: goldColor.withValues(alpha: 0.3),
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.access_time,
                                  color: goldColor,
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  "الساعة ${_dailyTime.hour.toString().padLeft(2, '0')}:${_dailyTime.minute.toString().padLeft(2, '0')}",
                                  style: const TextStyle(
                                    color: goldColor,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  Icons.edit,
                                  color: goldColor.withValues(alpha: 0.5),
                                  size: 16,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    // ── 3. توزيع بعد الصلوات ──
                    RadioListTile<String>(
                      title: Text(
                        "توزيع بعد الصلوات",
                        style: TextStyle(
                          color: _canDistributeOverPrayers ? null : Colors.grey,
                        ),
                      ),
                      subtitle: !_canDistributeOverPrayers
                          ? Text(
                              "يتطلب ٥ صفحات على الأقل يومياً",
                              style: TextStyle(
                                color: Colors.red.withValues(alpha: 0.7),
                                fontSize: 12,
                              ),
                            )
                          : (_reminderType == 'prayer'
                                ? Text(
                                    "كل صلاة = جزء من الورد اليومي",
                                    style: TextStyle(
                                      color: goldColor.withValues(alpha: 0.7),
                                      fontSize: 12,
                                    ),
                                  )
                                : null),
                      value: 'prayer',
                      activeColor: goldColor,
                      enabled: _canDistributeOverPrayers,
                    ),
                    if (_reminderType == 'prayer') ...[
                      Padding(
                        padding: const EdgeInsets.only(
                          right: 32,
                          left: 16,
                          bottom: 8,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.timer_outlined,
                                color: goldColor,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                "تأخير بعد الأذان: ",
                                style: TextStyle(
                                  color: textColor,
                                  fontFamily: AppConsts.cairo,
                                  fontSize: 14,
                                ),
                              ),
                              _buildQuantityRow(
                                value: _adhanDelayMinutes,
                                min: 5,
                                max: 60,
                                suffix: "$_adhanDelayMinutes د",
                                onChanged: (v) =>
                                    setState(() => _adhanDelayMinutes = v),
                                goldColor: goldColor,
                              ),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(
                          right: 32,
                          left: 16,
                          bottom: 8,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              "حساب ورد أول يوم:",
                              style: TextStyle(
                                color: goldColor,
                                fontFamily: AppConsts.cairo,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            RadioListTile<bool>(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                "من صلاة الفجر (اليوم كاملاً ٥ صلوات)",
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontFamily: AppConsts.cairo,
                                  color: textColor,
                                ),
                              ),
                              value: true,
                              groupValue: _startPrayerFromBeginningOfDay,
                              activeColor: goldColor,
                              onChanged: (val) {
                                if (val != null) {
                                  setState(
                                    () => _startPrayerFromBeginningOfDay = val,
                                  );
                                }
                              },
                            ),
                            RadioListTile<bool>(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                "من الصلاة الحالية / القادمة",
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontFamily: AppConsts.cairo,
                                  color: textColor,
                                ),
                              ),
                              value: false,
                              groupValue: _startPrayerFromBeginningOfDay,
                              activeColor: goldColor,
                              onChanged: (val) {
                                if (val != null) {
                                  setState(
                                    () => _startPrayerFromBeginningOfDay = val,
                                  );
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // ═══ Summary ═══
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: goldColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: goldColor.withValues(alpha: 0.3)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const FaIcon(
                        FontAwesomeIcons.calendarDay,
                        color: goldColor,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        "ختمة في $_estimatedDays يوم",
                        style: const TextStyle(
                          color: goldColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "~$_pagesPerDay صفحة يومياً",
                    style: TextStyle(
                      color: goldColor.withValues(alpha: 0.7),
                      fontSize: 13,
                    ),
                  ),
                  if (_isPerPrayer) ...[
                    const SizedBox(height: 4),
                    Text(
                      "$_estimatedWirds ورد ($_estimatedDays يوم × ٥ صلوات)",
                      style: TextStyle(
                        color: goldColor.withValues(alpha: 0.7),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // ═══ Accountability Label ═══
            _buildCard(
              context: context,
              title: "الربط بحاسب نفسك (المتابعة اليومية)",
              icon: FontAwesomeIcons.listCheck,
              child: DropdownButton<String>(
                value: _isPerPrayer
                    ? '+ بند جديد بنفس اسم الختمة'
                    : _selectedAccountabilityLabel,
                isExpanded: true,
                dropdownColor: isDark ? Colors.black : Colors.white,
                style: TextStyle(
                  color: textColor,
                  fontFamily: AppConsts.cairo,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
                underline: const SizedBox(),
                items:
                    (_isPerPrayer
                            ? ['+ بند جديد بنفس اسم الختمة']
                            : _accountabilityLabels)
                        .map((label) {
                          return DropdownMenuItem<String>(
                            value: label,
                            child: Text(label, overflow: TextOverflow.ellipsis),
                          );
                        })
                        .toList(),
                onChanged: (val) {
                  if (val != null) {
                    setState(() => _selectedAccountabilityLabel = val);
                  }
                },
              ),
            ),
            const SizedBox(height: 20),

            const SizedBox(height: 30),

            MetallicButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: goldColor,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
              onPressed: _isLoading ? null : _startKhatma,
              child: _isLoading
                  ? const CircularProgressIndicator(color: Colors.black)
                  : const Text(
                      "بدء الختمة",
                      style: TextStyle(
                        color: Colors.black,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuantityRow({
    required int value,
    required int min,
    required int max,
    required String suffix,
    required ValueChanged<int> onChanged,
    required Color goldColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.remove_circle_outline),
          color: goldColor,
          iconSize: 22,
          constraints: const BoxConstraints(),
          padding: const EdgeInsets.all(4),
          onPressed: value > min ? () => onChanged(value - 1) : null,
        ),
        GestureDetector(
          onTap: () => _showNumberInputDialog(
            currentValue: value,
            min: min,
            max: max,
            goldColor: goldColor,
            onChanged: onChanged,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              border: Border.all(color: goldColor.withValues(alpha: 0.3)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  suffix,
                  style: TextStyle(
                    color: goldColor,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.edit,
                  color: goldColor.withValues(alpha: 0.5),
                  size: 14,
                ),
              ],
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.add_circle_outline),
          color: goldColor,
          iconSize: 22,
          constraints: const BoxConstraints(),
          padding: const EdgeInsets.all(4),
          onPressed: value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    );
  }

  void _showNumberInputDialog({
    required int currentValue,
    required int min,
    required int max,
    required Color goldColor,
    required ValueChanged<int> onChanged,
  }) {
    final controller = TextEditingController(text: currentValue.toString());
    showDialog(
      context: context,
      builder: (context) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: isDark ? Colors.black : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            "أدخل الرقم ($min - $max)",
            textAlign: TextAlign.center,
            style: TextStyle(
              color: goldColor,
              fontFamily: AppConsts.cairo,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            autofocus: true,
            style: TextStyle(
              color: goldColor,
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
            decoration: InputDecoration(
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: goldColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: goldColor, width: 2),
              ),
              hintText: "$currentValue",
              hintStyle: TextStyle(color: goldColor.withValues(alpha: 0.3)),
            ),
            onSubmitted: (text) {
              final parsed = int.tryParse(text);
              if (parsed != null && parsed >= min && parsed <= max) {
                onChanged(parsed);
                Navigator.pop(context);
              }
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text(
                "إلغاء",
                style: TextStyle(
                  color: Colors.grey,
                  fontFamily: AppConsts.cairo,
                ),
              ),
            ),
            TextButton(
              onPressed: () {
                final parsed = int.tryParse(controller.text);
                if (parsed != null && parsed >= min && parsed <= max) {
                  onChanged(parsed);
                  Navigator.pop(context);
                } else {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text("الرجاء إدخال رقم بين $min و $max"),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              },
              child: Text(
                "تأكيد",
                style: TextStyle(
                  color: goldColor,
                  fontFamily: AppConsts.cairo,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCard({
    required BuildContext context,
    required String title,
    required FaIconData icon,
    required Widget child,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const goldColor = Color(0xFFD0A871);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? Colors.black : Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FaIcon(icon, color: goldColor, size: 18),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  color: goldColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          child,
        ],
      ),
    );
  }
}
