import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_engineer/core/utils/ist_time.dart';

void main() {
  test('offline UTC timestamps display like online times in India', () {
    expect(IstTime.formatPunchTime('2026-12-17T03:46:55.674112Z'), '09:16 AM');
    expect(IstTime.formatPunchTime('2026-12-17T13:20:33Z'), '06:50 PM');
    expect(IstTime.formatPunchTime('2026-12-17T18:30:00Z'), '12:00 AM');
    expect(IstTime.formatPunchTime('2026-12-17T06:30:00Z'), '12:00 PM');
    expect(IstTime.formatPunchTime('09:16 AM'), '09:16 AM');
    expect(IstTime.formatPunchTime(null), '-');
  });
}
