import 'package:flutter_test/flutter_test.dart';
import 'package:dastresa_mobile/core/utils/solar_date.dart';

void main() {
  test('formats Nowruz and previous day in Persian digits', () {
    expect(formatSolarDate(DateTime(2024, 3, 20), compact: true), '۱۴۰۳/۰۱/۰۱');
    expect(formatSolarDate(DateTime(2024, 3, 19)), '۲۹ اسفند ۱۴۰۲');
  });
}
