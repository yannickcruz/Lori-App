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

/// Pure Dart Portuguese (Brazil) natural time and duration parser (Section 7.3).
class PtBrTimeParser {
  final AppClock clock;

  const PtBrTimeParser({this.clock = const AppClock()});

  /// Parses duration strings like "timer de 5 minutos", "daqui a 20 minutos",
  /// "em 1 hora e meia", "30 segundos".
  Duration? parseDuration(String input) {
    final text = input.toLowerCase().trim();

    // "1 hora e meia" / "uma hora e meia"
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

  /// Parses date/time expressions in Portuguese.
  ParsedPtBrTime? parseDateTime(String input) {
    final now = clock.now();
    final text = input.toLowerCase().trim();

    // 1. Check relative duration ("daqui a 20 minutos", "em 1 hora e meia")
    if (text.contains('daqui a') || RegExp(r'\bem\s+\d+\s*(?:min|hora|seg)').hasMatch(text) || text.contains('em 1 hora e meia') || text.contains('em uma hora e meia')) {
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

    // 2. Determine day offset / target date
    DateTime baseDate = DateTime(now.year, now.month, now.day);
    String dayRef = 'hoje';
    bool explicitDay = false;

    if (text.contains('depois de amanhã') || text.contains('depois de amanha')) {
      baseDate = baseDate.add(const Duration(days: 2));
      dayRef = 'depois de amanhã';
      explicitDay = true;
    } else if (text.contains('amanhã') || text.contains('amanha')) {
      baseDate = baseDate.add(const Duration(days: 1));
      dayRef = 'amanhã';
      explicitDay = true;
    } else if (text.contains('hoje')) {
      dayRef = 'hoje';
      explicitDay = true;
    } else {
      final weekdayMap = <String, int>{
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
      for (final entry in weekdayMap.entries) {
        if (RegExp('\\b${entry.key}(?:-feira)?\\b').hasMatch(text)) {
          int daysAhead = (entry.value - now.weekday) % 7;
          if (daysAhead <= 0) daysAhead += 7;
          baseDate = baseDate.add(Duration(days: daysAhead));
          dayRef = entry.key;
          explicitDay = true;
          break;
        }
      }
    }

    // 3. Extract hour and minute
    // Matches: "às 18h30", "às 18:30", "às 7 da manhã", "às 8 da noite", "às 9", "6h"
    final timeRegex = RegExp(
      r'(?:(às|as|para\s+as|para\s+às)\s+)?(\d{1,2})(?:\s*(?:h|:)\s*(\d{1,2})|\s*h\b|\s*horas?\b)?(?:\s*(da\s+manhã|da\s+manha|da\s+tarde|da\s+noite|da\s+madrugada))?',
    );

    RegExpMatch? chosenMatch;
    for (final m in timeRegex.allMatches(text)) {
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
      // Check if text somewhere else has "da manhã", "da tarde", "da noite"
      if (text.contains('da noite') || text.contains('da tarde')) {
        if (hour < 12) hour += 12;
      } else if (text.contains('da manhã') ||
          text.contains('da manha') ||
          text.contains('da madrugada')) {
        if (hour == 12) hour = 0;
      } else {
        // Check if written with leading zero like "07:00"
        final rawHour = chosenMatch.group(2)!;
        final hasLeadingZero = rawHour.length == 2 && rawHour.startsWith('0');
        // Ambiguous when no period and no explicit day context like "depois de amanhã às 9" / "segunda às 6h"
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
}
