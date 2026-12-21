import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/utils/clock_time.dart';
import 'package:man_power_app/core/utils/dates.dart';
import 'package:man_power_app/core/utils/formatters.dart';

void main() {
  test('ClockTime compara, convierte y es un valor', () {
    const a = ClockTime(hour: 7, minute: 30);
    const b = ClockTime(hour: 12, minute: 0);
    expect(a.minutesOfDay, 450);
    expect(a.isBefore(b), isTrue);
    expect(b.isAfter(a), isTrue);
    expect(a, const ClockTime(hour: 7, minute: 30));
    expect(
      ClockTime.fromDateTime(DateTime(2026, 12, 21, 16, 45)),
      const ClockTime(hour: 16, minute: 45),
    );
    expect(ClockTime.fromMinutes(-5), const ClockTime(hour: 23, minute: 55));
    expect(a.toString(), '07:30');
  });

  test('time12 cubre medianoche y mediodía', () {
    expect(Fmt.time12(const ClockTime(hour: 0, minute: 5)), '12:05 a.m.');
    expect(Fmt.time12(const ClockTime(hour: 12, minute: 0)), '12:00 p.m.');
    expect(Fmt.time12(const ClockTime(hour: 23, minute: 59)), '11:59 p.m.');
  });

  test('Dates equivale a DateUtils', () {
    expect(
      Dates.dateOnly(DateTime(2026, 12, 21, 18, 3)),
      DateTime(2026, 12, 21),
    );
    expect(
      Dates.isSameDay(DateTime(2026, 12, 21, 1), DateTime(2026, 12, 21, 23)),
      isTrue,
    );
    expect(
      Dates.isSameDay(DateTime(2026, 12, 21), DateTime(2026, 12, 22)),
      isFalse,
    );
    expect(Dates.isSameDay(null, null), isFalse);
  });
}
