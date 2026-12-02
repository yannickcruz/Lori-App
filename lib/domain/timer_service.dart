import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/clock/app_clock.dart';

/// Lifecycle states for Lori's controllable in-app countdown timer.
enum LoriTimerStatus {
  idle,
  running,
  paused,
  finished,
}

/// Immutable snapshot of the active countdown timer managed by [LoriTimerService].
class LoriTimerState {
  final LoriTimerStatus status;
  final String label;
  final Duration totalDuration;
  final Duration remaining;
  final DateTime? endsAt;

  const LoriTimerState({
    required this.status,
    this.label = 'Lori Timer',
    this.totalDuration = Duration.zero,
    this.remaining = Duration.zero,
    this.endsAt,
  });

  static const LoriTimerState idle = LoriTimerState(
    status: LoriTimerStatus.idle,
  );

  /// Formats [remaining] as `MM:SS` or `HH:MM:SS` when >= 1 hour.
  String get formattedRemaining {
    final totalSecs = remaining.inSeconds < 0 ? 0 : remaining.inSeconds;
    final hours = totalSecs ~/ 3600;
    final mins = (totalSecs % 3600) ~/ 60;
    final secs = totalSecs % 60;
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    if (hours > 0) {
      final hh = hours.toString().padLeft(2, '0');
      return '$hh:$mm:$ss';
    }
    return '$mm:$ss';
  }
}

/// In-app controllable countdown timer service.
///
/// Android's `AlarmClock` intent API provides no `PAUSE_TIMER` action and
/// `DISMISS_TIMER` only dismisses expired/ringing timers. Managing Lori's
/// chat timers here enables deterministic start, pause, resume, status query
/// and cancellation from natural chat commands and UI controls.
class LoriTimerService extends ChangeNotifier {
  final AppClock clock;

  LoriTimerState _state = LoriTimerState.idle;
  Timer? _ticker;
  bool _disposed = false;

  LoriTimerService({this.clock = const AppClock()});

  /// Current snapshot of the timer.
  LoriTimerState get state => _state;

  /// Starts a new countdown for [duration], replacing any previous timer.
  LoriTimerState start(Duration duration, {String label = 'Lori Timer'}) {
    _ticker?.cancel();
    if (duration <= Duration.zero) {
      _state = LoriTimerState(
        status: LoriTimerStatus.finished,
        label: label,
        totalDuration: Duration.zero,
        remaining: Duration.zero,
      );
      _notify();
      return _state;
    }

    final endsAt = clock.now().add(duration);
    _state = LoriTimerState(
      status: LoriTimerStatus.running,
      label: label,
      totalDuration: duration,
      remaining: duration,
      endsAt: endsAt,
    );
    _startTicker();
    _notify();
    return _state;
  }

  /// Recalculates remaining duration from [clock] and transitions to
  /// [LoriTimerStatus.finished] when elapsed.
  void sync() {
    if (_state.status != LoriTimerStatus.running || _state.endsAt == null) {
      return;
    }
    final diff = _state.endsAt!.difference(clock.now());
    if (diff <= Duration.zero) {
      _ticker?.cancel();
      _ticker = null;
      _state = LoriTimerState(
        status: LoriTimerStatus.finished,
        label: _state.label,
        totalDuration: _state.totalDuration,
        remaining: Duration.zero,
      );
      _notify();
      return;
    }

    if (diff.inSeconds != _state.remaining.inSeconds ||
        diff != _state.remaining) {
      _state = LoriTimerState(
        status: LoriTimerStatus.running,
        label: _state.label,
        totalDuration: _state.totalDuration,
        remaining: diff,
        endsAt: _state.endsAt,
      );
      _notify();
    }
  }

  /// Pauses the running timer and freezes its remaining duration.
  /// Returns `null` if no timer is currently running.
  LoriTimerState? pause() {
    if (_state.status != LoriTimerStatus.running) return null;
    sync();
    if (_state.status != LoriTimerStatus.running) return null;

    _ticker?.cancel();
    _ticker = null;
    final remaining = _state.endsAt != null
        ? _state.endsAt!.difference(clock.now())
        : _state.remaining;
    final clamped = remaining.isNegative ? Duration.zero : remaining;

    _state = LoriTimerState(
      status: LoriTimerStatus.paused,
      label: _state.label,
      totalDuration: _state.totalDuration,
      remaining: clamped,
    );
    _notify();
    return _state;
  }

  /// Resumes a paused timer from its frozen remaining duration.
  /// Returns `null` if no timer is paused.
  LoriTimerState? resume() {
    if (_state.status != LoriTimerStatus.paused ||
        _state.remaining <= Duration.zero) {
      return null;
    }
    final endsAt = clock.now().add(_state.remaining);
    _state = LoriTimerState(
      status: LoriTimerStatus.running,
      label: _state.label,
      totalDuration: _state.totalDuration,
      remaining: _state.remaining,
      endsAt: endsAt,
    );
    _startTicker();
    _notify();
    return _state;
  }

  /// Cancels any active, paused or finished timer and resets to idle.
  /// Returns `true` if a timer was cancelled.
  bool cancel() {
    if (_state.status == LoriTimerStatus.idle) return false;
    _ticker?.cancel();
    _ticker = null;
    _state = LoriTimerState.idle;
    _notify();
    return true;
  }

  /// Dismisses the finished alert back to idle.
  void acknowledgeFinished() {
    if (_state.status != LoriTimerStatus.finished) return;
    _state = LoriTimerState.idle;
    _notify();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => sync());
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }
}
