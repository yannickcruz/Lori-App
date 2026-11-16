/// Injectable clock abstraction for deterministic time parsing and testing.
class AppClock {
  final DateTime Function() _now;

  const AppClock([DateTime Function()? now]) : _now = now ?? DateTime.now;

  DateTime now() => _now();
}
