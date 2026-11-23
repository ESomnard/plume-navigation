import 'package:flutter_test/flutter_test.dart';
import 'package:plume_gps/navigation/break_advisor.dart';

void main() {
  /// Drives (or stops) for [minutes], one update per second.
  List<String> run(BreakAdvisor b, DateTime start, int minutes, {double speed = 25}) {
    final out = <String>[];
    for (var s = 0; s < minutes * 60; s++) {
      final say = b.update(now: start.add(Duration(seconds: s)), speedMps: speed);
      if (say != null) out.add(say);
    }
    return out;
  }

  test('reminds after 2 hours of driving, then every 30 minutes', () {
    final b = BreakAdvisor();
    final t = DateTime(2026, 7, 1, 8);
    expect(run(b, t, 119), isEmpty);
    final said = run(b, t.add(const Duration(minutes: 119)), 32);
    expect(said, hasLength(2));
    expect(said.first, startsWith('Vous roulez depuis 2 heures.'));
    expect(b.breakDue, isTrue);
  });

  test('a 15-minute stop resets the counter; short stops do not', () {
    final b = BreakAdvisor();
    final t = DateTime(2026, 7, 1, 8);
    run(b, t, 90);
    run(b, t.add(const Duration(minutes: 90)), 5, speed: 0); // fuel stop
    expect(b.drivingSinceBreak.inSeconds, closeTo(90 * 60, 2));
    run(b, t.add(const Duration(minutes: 95)), 16, speed: 0); // real break
    expect(b.drivingSinceBreak, Duration.zero);
    expect(b.breakDue, isFalse);
  });

  test('meal suggestion once, only after 1 h 30 of driving', () {
    final b = BreakAdvisor();
    final said = run(b, DateTime(2026, 7, 1, 10, 30), 100);
    expect(said.where((s) => s.contains('déjeuner')), hasLength(1));
    final short = BreakAdvisor();
    expect(run(short, DateTime(2026, 7, 1, 12, 0), 30), isEmpty);
  });
}
