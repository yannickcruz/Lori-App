import 'package:flutter_test/flutter_test.dart';
import 'package:lori/core/clock/app_clock.dart';
import 'package:lori/domain/timer_service.dart';

void main() {
  group('LoriTimerService lifecycle', () {
    test('start, sync, pause, resume, cancel and finish transitions with controlled AppClock', () {
      var now = DateTime(2026, 12, 2, 10, 0, 0);
      final service = LoriTimerService(clock: AppClock(() => now));
      addTearDown(service.dispose);

      expect(service.state.status, LoriTimerStatus.idle);

      // Start 5-minute timer
      final started = service.start(const Duration(minutes: 5));
      expect(started.status, LoriTimerStatus.running);
      expect(started.formattedRemaining, '05:00');

      // Advance 75 seconds -> 03:45 left
      now = now.add(const Duration(seconds: 75));
      service.sync();
      expect(service.state.status, LoriTimerStatus.running);
      expect(service.state.formattedRemaining, '03:45');

      // Pause freezes remaining duration even while clock advances
      final paused = service.pause();
      expect(paused, isNotNull);
      expect(paused!.status, LoriTimerStatus.paused);
      expect(paused.formattedRemaining, '03:45');

      now = now.add(const Duration(minutes: 10));
      service.sync();
      expect(service.state.status, LoriTimerStatus.paused);
      expect(service.state.formattedRemaining, '03:45');

      // Resume restores running from frozen 03:45
      final resumed = service.resume();
      expect(resumed, isNotNull);
      expect(resumed!.status, LoriTimerStatus.running);
      expect(resumed.formattedRemaining, '03:45');

      // Advance 45 seconds -> 03:00 left
      now = now.add(const Duration(seconds: 45));
      service.sync();
      expect(service.state.formattedRemaining, '03:00');

      // Cancel resets to idle
      expect(service.cancel(), isTrue);
      expect(service.state.status, LoriTimerStatus.idle);
      expect(service.cancel(), isFalse);

      // Start short timer and let it finish
      service.start(const Duration(seconds: 10));
      now = now.add(const Duration(seconds: 10));
      service.sync();
      expect(service.state.status, LoriTimerStatus.finished);
      expect(service.state.formattedRemaining, '00:00');

      service.acknowledgeFinished();
      expect(service.state.status, LoriTimerStatus.idle);
    });
  });
}
