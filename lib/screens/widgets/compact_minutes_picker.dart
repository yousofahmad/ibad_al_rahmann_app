import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:ibad_al_rahmann/core/app_constants.dart';
import 'package:ibad_al_rahmann/core/design/widgets/gold_card.dart';
import 'package:ibad_al_rahmann/core/theme/app_tokens.dart';

class CompactMinutesPickerWidget extends StatefulWidget {
  final String prefix;
  final int initialValue;
  final int min;
  final int max;
  final int step;
  final Color goldColor;
  final ValueChanged<int> onChanged;

  const CompactMinutesPickerWidget({
    super.key,
    required this.prefix,
    required this.initialValue,
    required this.min,
    required this.max,
    required this.step,
    required this.goldColor,
    required this.onChanged,
  });

  @override
  State<CompactMinutesPickerWidget> createState() =>
      _CompactMinutesPickerWidgetState();
}

class _CompactMinutesPickerWidgetState
    extends State<CompactMinutesPickerWidget> {
  late int _val;

  @override
  void initState() {
    super.initState();
    _val = widget.initialValue;
  }

  @override
  void didUpdateWidget(covariant CompactMinutesPickerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      _val = widget.initialValue;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GoldCard(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
      borderRadius: BorderRadius.circular(8.r),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.prefix,
            style: TextStyle(
              fontFamily: AppConsts.cairo,
              fontSize: 12.sp,
              color: (Theme.of(context).brightness == Brightness.dark
                  ? AppTokens.goldCream
                  : AppTokens.goldOnLight),
            ),
          ),
          const Spacer(),
          InkWell(
            onTap: () {
              if (_val > widget.min) {
                setState(() => _val -= widget.step);
                widget.onChanged(_val);
              }
            },
            child: Icon(
              Icons.remove_circle_outline,
              color: widget.goldColor,
              size: 20.sp,
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 8.w),
            child: Text(
              '$_val دق',
              style: TextStyle(
                fontFamily: AppConsts.cairo,
                fontSize: 13.sp,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          InkWell(
            onTap: () {
              if (_val < widget.max) {
                setState(() => _val += widget.step);
                widget.onChanged(_val);
              }
            },
            child: Icon(
              Icons.add_circle_outline,
              color: widget.goldColor,
              size: 20.sp,
            ),
          ),
        ],
      ),
    );
  }
}
