import 'package:flutter_test/flutter_test.dart';
import 'package:two_probe/message_time.dart';

void main() {
  test('timestamp uses local day and year boundaries', () {
    final now = DateTime(2026, 11, 27, 12);
    expect(messageTime(DateTime(2026, 11, 27, 8, 3), now), '08:03');
    expect(messageTime(DateTime(2026, 11, 26, 23, 59), now), '11-26 23:59');
    expect(messageTime(DateTime(2025, 12, 31, 0, 5), now), '2025-12-31 00:05');
    expect(messageTime(DateTime(2027, 1, 1), now), '2027-01-01 00:00');
  });
}
