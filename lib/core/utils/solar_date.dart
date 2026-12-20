import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shamsi_date/shamsi_date.dart';

const _months = [
  'فروردین',
  'اردیبهشت',
  'خرداد',
  'تیر',
  'مرداد',
  'شهریور',
  'مهر',
  'آبان',
  'آذر',
  'دی',
  'بهمن',
  'اسفند',
];
const _weekdays = [
  'دوشنبه',
  'سه‌شنبه',
  'چهارشنبه',
  'پنجشنبه',
  'جمعه',
  'شنبه',
  'یکشنبه',
];

String _digits(String value) {
  const digits = '۰۱۲۳۴۵۶۷۸۹';
  return value.replaceAllMapped(
    RegExp(r'[0-9]'),
    (m) => digits[int.parse(m.group(0)!)],
  );
}

String formatSolarDate(
  DateTime date, {
  bool compact = false,
  bool weekday = false,
}) {
  final local = date.toLocal();
  final j = Jalali.fromDateTime(local);
  if (compact) {
    return _digits(
      '${j.year}/${j.month.toString().padLeft(2, '0')}/${j.day.toString().padLeft(2, '0')}',
    );
  }
  final day =
      '${_digits('${j.day}')} ${_months[j.month - 1]} ${_digits('${j.year}')}';
  return weekday ? '${_weekdays[local.weekday - 1]}، $day' : day;
}

/// Refreshes at local midnight and when the app resumes.
class TodaySolarDate extends StatefulWidget {
  const TodaySolarDate({super.key});
  @override
  State<TodaySolarDate> createState() => _TodaySolarDateState();
}

class _TodaySolarDateState extends State<TodaySolarDate>
    with WidgetsBindingObserver {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    final next = DateTime(_now.year, _now.month, _now.day + 1);
    _timer = Timer(
      next.difference(DateTime.now()) + const Duration(seconds: 1),
      _refresh,
    );
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _now = DateTime.now());
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    formatSolarDate(_now, weekday: true),
    textDirection: TextDirection.rtl,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w600,
    ),
  );
}
