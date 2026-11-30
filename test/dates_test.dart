import 'package:flutter_test/flutter_test.dart';
import 'package:nvimos_poc/ui/dates.dart';

void main() {
  test('age is the largest unit, ago says the word', () {
    DateTime before(Duration d) => DateTime.now().subtract(d + const Duration(seconds: 5));
    expect(age(before(const Duration(minutes: 45))), '45m');
    expect(age(before(const Duration(hours: 3, minutes: 59))), '3h');
    expect(age(before(const Duration(days: 1, hours: 2))), '1d');
    expect(ago(before(const Duration(days: 1))), '1d ago');
  });

  test('dateAndTime is year-month-day hour:minute, with leading zeros', () {
    expect(dateAndTime(DateTime(2026, 11, 28, 22, 33, 59)), '2026-11-28 22:33');
    expect(dateAndTime(DateTime(2026, 1, 2, 3, 4)), '2026-01-02 03:04');
  });
}
