import '../core/clock/app_clock.dart';

class ParsedPtBrTime {
  final DateTime dateTime;
  final int hour;
  final int minute;
  final String dayReference;
  final bool isAmbiguousPeriod;
  final Duration? duration;

  const ParsedPtBrTime({
    required this.dateTime,
    required this.hour,
    required this.minute,
    required this.dayReference,
    this.isAmbiguousPeriod = false,
    this.duration,
  });

  String get formattedHourMinute =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

class _ParsedDatePart {
  final DateTime date;
  final String label;
  final bool explicitDay;
  final String maskedText;

  const _ParsedDatePart({
    required this.date,
    required this.label,
    required this.explicitDay,
    required this.maskedText,
  });
}

/// Pure Dart Portuguese (Brazil) natural time and duration parser (Section 7.3).
class PtBrTimeParser {
  final AppClock clock;

  const PtBrTimeParser({this.clock = const AppClock()});

  static const Map<String, int> _monthMap = {
    'janeiro': 1,
    'fevereiro': 2,
    'março': 3,
    'marco': 3,
    'abril': 4,
    'maio': 5,
    'junho': 6,
    'julho': 7,
    'agosto': 8,
    'setembro': 9,
    'outubro': 10,
    'novembro': 11,
    'dezembro': 12,
  };

  static const Map<String, int> _weekdayMap = {
    'segunda': DateTime.monday,
    'terça': DateTime.tuesday,
    'terca': DateTime.tuesday,
    'quarta': DateTime.wednesday,
    'quinta': DateTime.thursday,
    'sexta': DateTime.friday,
    'sábado': DateTime.saturday,
    'sabado': DateTime.saturday,
    'domingo': DateTime.sunday,
  };

  /// Parses duration strings like "timer de 5 minutos", "daqui a 20 minutos",
  /// "em 1 hora e meia", "30 segundos".
  Duration? parseDuration(String input) {
    final text = input.toLowerCase().trim();

    if (RegExp(r'\b(1|uma)\s*hora\s+e\s+meia\b').hasMatch(text)) {
      return const Duration(minutes: 90);
    }

    int totalSeconds = 0;
    bool matched = false;

    final hoursMatch =
        RegExp(r'(\d+)\s*(?:hora|horas|h\b)(?!\s*\d)').firstMatch(text);
    final minsMatch = RegExp(
      r'(\d+)\s*(?:minuto|minutos|min|m\b)',
    ).firstMatch(text);
    final secsMatch = RegExp(
      r'(\d+)\s*(?:segundo|segundos|seg|s\b)',
    ).firstMatch(text);

    if (hoursMatch != null) {
      totalSeconds += int.parse(hoursMatch.group(1)!) * 3600;
      matched = true;
    }
    if (minsMatch != null) {
      totalSeconds += int.parse(minsMatch.group(1)!) * 60;
      matched = true;
    }
    if (secsMatch != null) {
      totalSeconds += int.parse(secsMatch.group(1)!);
      matched = true;
    }

    if (matched && totalSeconds > 0) {
      return Duration(seconds: totalSeconds);
    }
    return null;
  }

  /// Parses an explicit or relative date without requiring a clock time
  /// (useful for To-Do task deadlines like "até amanhã" or "até 15/12").
  /// Returns the target day at 23:59, or `null` if no date clue was found.
  DateTime? parseDateOnly(String input) {
    final text = input.toLowerCase().trim();
    final part = _extractDatePart(text, clock.now());
    if (!part.explicitDay) return null;
    return DateTime(
      part.date.year,
      part.date.month,
      part.date.day,
      23,
      59,
    );
  }

  /// Parses date/time expressions in Portuguese.
  ParsedPtBrTime? parseDateTime(String input) {
    final now = clock.now();
    final text = input.toLowerCase().trim();

    // 1. Relative duration ("daqui a 20 minutos", "em 1 hora e meia")
    if (text.contains('daqui a') ||
        RegExp(r'\bem\s+\d+\s*(?:min|hora|seg)').hasMatch(text) ||
        text.contains('em 1 hora e meia') ||
        text.contains('em uma hora e meia')) {
      final dur = parseDuration(text);
      if (dur != null) {
        final target = now.add(dur);
        return ParsedPtBrTime(
          dateTime: target,
          hour: target.hour,
          minute: target.minute,
          dayReference: target.day == now.day ? 'hoje' : 'amanhã',
          isAmbiguousPeriod: false,
          duration: dur,
        );
      }
    }

    // 2. Determine date part and mask matched date tokens before extracting time
    final datePart = _extractDatePart(text, now);
    DateTime baseDate = datePart.date;
    String dayRef = datePart.label;
    final bool explicitDay = datePart.explicitDay;
    final String timeSearchText = datePart.maskedText;

    // 3. Extract hour and minute from masked text so "dia 15" or "15/12" isn't read as 15h
    final timeRegex = RegExp(
      r'(?:(às|as|para\s+as|para\s+às)\s+)?(\d{1,2})(?:\s*(?:h|:)\s*(\d{1,2})|\s*h\b|\s*horas?\b)?(?:\s*(da\s+manhã|da\s+manha|da\s+tarde|da\s+noite|da\s+madrugada))?',
    );

    RegExpMatch? chosenMatch;
    for (final m in timeRegex.allMatches(timeSearchText)) {
      final full = m.group(0) ?? '';
      final hasPrefix = m.group(1) != null;
      final hasSuffix = m.group(3) != null ||
          m.group(4) != null ||
          full.contains('h') ||
          full.contains(':');
      if (hasPrefix || hasSuffix) {
        chosenMatch = m;
        break;
      }
    }

    if (chosenMatch == null) {
      return null;
    }

    int hour = int.parse(chosenMatch.group(2)!);
    final int minute =
        chosenMatch.group(3) != null ? int.parse(chosenMatch.group(3)!) : 0;
    final String? period = chosenMatch.group(4);

    if (hour > 23 || minute > 59) return null;

    bool isAmbiguous = false;
    if (period != null) {
      if (period.contains('noite') || period.contains('tarde')) {
        if (hour < 12) hour += 12;
      } else if (period.contains('manhã') ||
          period.contains('manha') ||
          period.contains('madrugada')) {
        if (hour == 12) hour = 0;
      }
    } else if (hour >= 1 && hour <= 12) {
      if (text.contains('da noite') || text.contains('da tarde')) {
        if (hour < 12) hour += 12;
      } else if (text.contains('da manhã') ||
          text.contains('da manha') ||
          text.contains('da madrugada')) {
        if (hour == 12) hour = 0;
      } else {
        final rawHour = chosenMatch.group(2)!;
        final hasLeadingZero = rawHour.length == 2 && rawHour.startsWith('0');
        if (!hasLeadingZero && !explicitDay) {
          isAmbiguous = true;
        }
      }
    }

    DateTime resultDate = DateTime(
      baseDate.year,
      baseDate.month,
      baseDate.day,
      hour,
      minute,
    );

    if (!explicitDay && resultDate.isBefore(now)) {
      resultDate = resultDate.add(const Duration(days: 1));
      dayRef = 'amanhã';
    }

    return ParsedPtBrTime(
      dateTime: resultDate,
      hour: hour,
      minute: minute,
      dayReference: dayRef,
      isAmbiguousPeriod: isAmbiguous,
    );
  }

  _ParsedDatePart _extractDatePart(String text, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);

    // Numeric date: dd/MM or dd/MM/yyyy
    final numericDateMatch =
        RegExp(r'\b(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b').firstMatch(text);
    if (numericDateMatch != null) {
      final day = int.parse(numericDateMatch.group(1)!);
      final month = int.parse(numericDateMatch.group(2)!);
      final yearRaw = numericDateMatch.group(3);
      int year = now.year;
      if (yearRaw != null) {
        final parsedY = int.parse(yearRaw);
        year = parsedY < 100 ? 2000 + parsedY : parsedY;
      }
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        var candidate = _safeDate(year, month, day);
        if (yearRaw == null && candidate.isBefore(today)) {
          candidate = _safeDate(year + 1, month, day);
        }
        final dd = candidate.day.toString().padLeft(2, '0');
        final mm = candidate.month.toString().padLeft(2, '0');
        final masked = text.replaceRange(
          numericDateMatch.start,
          numericDateMatch.end,
          ' ',
        );
        return _ParsedDatePart(
          date: candidate,
          label: '$dd/$mm/${candidate.year}',
          explicitDay: true,
          maskedText: masked,
        );
      }
    }

    // Written date: "15 de dezembro" / "10 de março de 2027"
    final monthNames = _monthMap.keys.join('|');
    final writtenDateMatch = RegExp(
      '\\b(\\d{1,2})\\s+de\\s+($monthNames)(?:\\s+de\\s+(\\d{4}))?\\b',
    ).firstMatch(text);
    if (writtenDateMatch != null) {
      final day = int.parse(writtenDateMatch.group(1)!);
      final month = _monthMap[writtenDateMatch.group(2)!]!;
      final yearRaw = writtenDateMatch.group(3);
      int year = yearRaw != null ? int.parse(yearRaw) : now.year;
      if (day >= 1 && day <= 31) {
        var candidate = _safeDate(year, month, day);
        if (yearRaw == null && candidate.isBefore(today)) {
          candidate = _safeDate(year + 1, month, day);
        }
        final dd = candidate.day.toString().padLeft(2, '0');
        final mm = candidate.month.toString().padLeft(2, '0');
        final masked = text.replaceRange(
          writtenDateMatch.start,
          writtenDateMatch.end,
          ' ',
        );
        return _ParsedDatePart(
          date: candidate,
          label: '$dd/$mm/${candidate.year}',
          explicitDay: true,
          maskedText: masked,
        );
      }
    }

    // "dia 15"
    final dayOfMonthMatch = RegExp(r'\bdia\s+(\d{1,2})\b').firstMatch(text);
    if (dayOfMonthMatch != null) {
      final day = int.parse(dayOfMonthMatch.group(1)!);
      if (day >= 1 && day <= 31) {
        var candidate = _safeDate(now.year, now.month, day);
        if (candidate.isBefore(today)) {
          final nextMonth = now.month == 12 ? 1 : now.month + 1;
          final nextYear = now.month == 12 ? now.year + 1 : now.year;
          candidate = _safeDate(nextYear, nextMonth, day);
        }
        final dd = candidate.day.toString().padLeft(2, '0');
        final mm = candidate.month.toString().padLeft(2, '0');
        final masked = text.replaceRange(
          dayOfMonthMatch.start,
          dayOfMonthMatch.end,
          ' ',
        );
        return _ParsedDatePart(
          date: candidate,
          label: '$dd/$mm/${candidate.year}',
          explicitDay: true,
          maskedText: masked,
        );
      }
    }

    // Relative keywords
    if (text.contains('depois de amanhã') || text.contains('depois de amanha')) {
      return _ParsedDatePart(
        date: today.add(const Duration(days: 2)),
        label: 'depois de amanhã',
        explicitDay: true,
        maskedText: text,
      );
    }
    if (text.contains('amanhã') || text.contains('amanha')) {
      return _ParsedDatePart(
        date: today.add(const Duration(days: 1)),
        label: 'amanhã',
        explicitDay: true,
        maskedText: text,
      );
    }
    if (text.contains('hoje')) {
      return _ParsedDatePart(
        date: today,
        label: 'hoje',
        explicitDay: true,
        maskedText: text,
      );
    }

    for (final entry in _weekdayMap.entries) {
      if (RegExp('\\b${entry.key}(?:-feira)?\\b').hasMatch(text)) {
        int daysAhead = (entry.value - now.weekday) % 7;
        if (daysAhead <= 0) daysAhead += 7;
        return _ParsedDatePart(
          date: today.add(Duration(days: daysAhead)),
          label: entry.key,
          explicitDay: true,
          maskedText: text,
        );
      }
    }

    return _ParsedDatePart(
      date: today,
      label: 'hoje',
      explicitDay: false,
      maskedText: text,
    );
  }

  DateTime _safeDate(int year, int month, int day) {
    final lastDayOfMonth = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, day.clamp(1, lastDayOfMonth));
  }
}
