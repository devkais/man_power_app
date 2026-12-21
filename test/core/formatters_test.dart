import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/utils/formatters.dart';
import 'package:man_power_app/core/utils/clock_time.dart';

void main() {
  test('formatos en español', () {
    expect(Fmt.date(DateTime(2026, 10, 16)), '16 oct 2026');
    expect(Fmt.shortDay(DateTime(2026, 12, 7)), 'Lun 7 dic');
    expect(Fmt.longDay(DateTime(2026, 12, 4)), 'Viernes 4 dic');
    expect(
      Fmt.dateRange(DateTime(2026, 7, 10), DateTime(2026, 7, 11)),
      '10 – 11 jul 2026',
    );
    expect(Fmt.time(const ClockTime(hour: 7, minute: 5)), '07:05');
    expect(Fmt.time(null), '--:--');
    expect(Fmt.time12(const ClockTime(hour: 13, minute: 0)), '01:00 p.m.');
    expect(Fmt.days(1), '1 día');
    expect(Fmt.days(3), '3 días');
  });
}
