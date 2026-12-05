import 'dart:convert';
import '../models/class_schedule.dart';
import '../models/course_catalog.dart';
import '../models/academic_notice.dart';
import 'calendar_service.dart';

class ParseResult<T> {
  final bool isSuccess;
  final List<T> items;
  final String? errorMessage;

  ParseResult.success(this.items)
      : isSuccess = true,
        errorMessage = null;

  ParseResult.failure(this.errorMessage)
      : isSuccess = false,
        items = const [];
}

class FileParserService {
  /// Parses class routine from JSON, CSV, or .ics iCalendar raw string
  static ParseResult<ClassSchedule> parseClassSchedule(String content) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      return ParseResult.failure('Content is empty.');
    }

    if (trimmed.toUpperCase().contains('BEGIN:VCALENDAR') || trimmed.toUpperCase().contains('BEGIN:VEVENT')) {
      return _parseClassIcs(trimmed);
    } else if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
      return _parseClassJson(trimmed);
    } else {
      return _parseClassCsv(trimmed);
    }
  }

  /// Parses academic calendar notices from JSON, CSV, or .ics iCalendar raw string
  static ParseResult<AcademicNotice> parseAcademicCalendar(String content) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      return ParseResult.failure('Content is empty.');
    }

    if (trimmed.toUpperCase().contains('BEGIN:VCALENDAR') || trimmed.toUpperCase().contains('BEGIN:VEVENT')) {
      return _parseAcademicIcs(trimmed);
    } else if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
      return _parseAcademicJson(trimmed);
    } else {
      return _parseAcademicCsv(trimmed);
    }
  }

  // ===================== ICS / iCALENDAR PARSING =====================

  /// Distinguishes between recurring class timetables and academic calendar milestones
  static bool isClassEvent(Map<String, String> ev) {
    final uid = (ev['UID'] ?? '').toUpperCase();
    if (uid.startsWith('CLS-') || uid.contains('CLASS')) return true;
    if (uid.startsWith('NOT-') || uid.startsWith('ACAD-') || uid.startsWith('HOL-') || uid.startsWith('FEE-')) return false;

    final categories = (ev['CATEGORIES'] ?? '').toLowerCase();
    if (categories.contains('holiday') ||
        categories.contains('semesterfee') ||
        categories.contains('administrative')) {
      return false;
    }

    final summary = (ev['SUMMARY'] ?? '').toLowerCase();
    if (summary.contains('holiday') ||
        summary.contains('last date of') ||
        summary.contains('last day of') ||
        summary.contains('installment') ||
        summary.contains('semester fee') ||
        summary.contains('advising and registration') ||
        summary.contains('course advising') ||
        summary.contains('course registration') ||
        summary.contains('orientation') ||
        summary.contains('classes begin') ||
        summary.contains('mid-term') ||
        summary.contains('final exam') ||
        summary.contains('grade change') ||
        summary.contains('grade submission') ||
        summary.contains('course withdrawal') ||
        summary.contains('course evaluation') ||
        summary.contains('classes will remain suspended')) {
      return false;
    }

    final rrule = ev['RRULE'] ?? '';
    if (rrule.contains('FREQ=WEEKLY') || rrule.contains('BYDAY=')) return true;

    final dtStartStr = ev['DTSTART'] ?? '';
    final hasTime = dtStartStr.contains('T');
    final hasLocation = (ev['LOCATION']?.trim().isNotEmpty ?? false);
    final hasInstructor = (ev['DESCRIPTION']?.toLowerCase().contains('instructor') ?? false) ||
        (ev['DESCRIPTION']?.toLowerCase().contains('teacher') ?? false);
    final hasCodeFormat = (ev['SUMMARY'] ?? '').contains(':') || (ev['SUMMARY'] ?? '').contains(' - ');

    if (hasTime && (hasLocation || hasInstructor || hasCodeFormat)) {
      return true;
    }

    return false;
  }

  static ParseResult<ClassSchedule> _parseClassIcs(String icsStr) {
    try {
      final events = _extractIcsEvents(icsStr);
      if (events.isEmpty) {
        return ParseResult.failure('No VEVENT blocks found in .ics file.');
      }

      final List<ClassSchedule> results = [];
      int counter = 1;

      for (var ev in events) {
        // Enforce: only parse actual classes; do not mix academic milestones into classes!
        if (!isClassEvent(ev)) continue;

        final summary = ev['SUMMARY'] ?? 'Untitled Class';
        final description = ev['DESCRIPTION'] ?? '';
        final location = ev['LOCATION'] ?? 'Room TBA';
        final dtStartStr = ev['DTSTART'] ?? '';
        final dtEndStr = ev['DTEND'] ?? '';
        final rrule = ev['RRULE'] ?? '';
        final duration = ev['DURATION'] ?? '';

        // Extract day(s) of week (from RRULE BYDAY=SU,TU or DTSTART)
        final List<int> daysOfWeek = [];
        if (rrule.contains('BYDAY=')) {
          final byDaySection = rrule.split('BYDAY=')[1].split(';')[0].toUpperCase().trim();
          final dayCodes = byDaySection.split(',');
          for (var code in dayCodes) {
            final d = _dayCodeToWeekday(code.trim());
            if (!daysOfWeek.contains(d)) daysOfWeek.add(d);
          }
        }
        if (daysOfWeek.isEmpty && dtStartStr.isNotEmpty) {
          final dt = _parseIcsDateTime(dtStartStr);
          if (dt != null) daysOfWeek.add(dt.weekday);
        }
        if (daysOfWeek.isEmpty) {
          daysOfWeek.add(1); // Fallback to Monday
        }

        // Extract start/end times with BST (UTC+6) precision
        final startTime = _extractTimeFromIcs(dtStartStr, fallback: '09:00');
        String endTime = _extractTimeFromIcs(dtEndStr, fallback: '');
        if (endTime.isEmpty || endTime == startTime) {
          endTime = _addDurationToTime(startTime, duration);
        }

        // Extract Course Code from summary (e.g. "CSE-201: Data Structures" or "Algorithms [CSE201]")
        String courseCode = 'GEN-101';
        String subject = summary;

        if (summary.contains(':')) {
          final parts = summary.split(':');
          courseCode = parts[0].trim();
          subject = parts.sublist(1).join(':').trim();
        } else if (summary.contains(' - ')) {
          final parts = summary.split(' - ');
          courseCode = parts[0].trim();
          subject = parts.sublist(1).join(' - ').trim();
        } else if (summary.contains('[') && summary.contains(']')) {
          final match = RegExp(r'\[(.*?)\]').firstMatch(summary);
          if (match != null) {
            courseCode = match.group(1)!.trim();
            subject = summary.replaceAll(RegExp(r'\[.*?\]'), '').trim();
          }
        }

        if (courseCode == 'GEN-101') courseCode = courseCodeForTitle(subject) ?? courseCode;

        // Extract instructor from description if present
        String instructor = '';
        final section = RegExp(r'\bsection\s*:\s*([A-Za-z]{1,3})\b',caseSensitive:false).firstMatch(description)?.group(1)
            ?? RegExp(r'\b(?:section|sec)[\s:-]+([A-Za-z]{1,3})\b',caseSensitive:false).firstMatch(subject)?.group(1) ?? '';
        if (description.toLowerCase().contains('instructor:')) {
          instructor = description.split(RegExp(r'instructor:', caseSensitive: false))[1].split(',')[0].trim();
        } else if (description.toLowerCase().contains('teacher:')) {
          instructor = description.split(RegExp(r'teacher:', caseSensitive: false))[1].split(',')[0].trim();
        }

        final baseUid = ev['UID'] ?? 'CLS-ICS-$counter';
        for (var dayOfWeek in daysOfWeek) {
          results.add(ClassSchedule(
            id: daysOfWeek.length > 1 ? '${baseUid}_d$dayOfWeek' : baseUid,
            subject: subject.isNotEmpty ? subject : summary,
            courseCode: courseCode,
            section: section,
            dayOfWeek: dayOfWeek,
            startTime: startTime,
            endTime: endTime,
            room: location,
            instructor: instructor,
            colorHex: '#2563EB',
          ));
        }
        counter++;
      }

      if (results.isEmpty) {
        return ParseResult.failure('No recurring class events found in .ics file.');
      }

      return ParseResult.success(results);
    } catch (e) {
      return ParseResult.failure('Failed to parse .ics class schedule: ${e.toString()}');
    }
  }

  static ParseResult<AcademicNotice> _parseAcademicIcs(String icsStr) {
    try {
      final events = _extractIcsEvents(icsStr);
      if (events.isEmpty) {
        return ParseResult.failure('No VEVENT blocks found in .ics file.');
      }

      final List<AcademicNotice> results = [];
      int counter = 1;

      for (var ev in events) {
        // Enforce: do not import class events as academic notices/events!
        if (isClassEvent(ev)) continue;

        final title = ev['SUMMARY'] ?? 'Untitled Notice';
        final description = ev['DESCRIPTION'] ?? '';
        final dtStartStr = ev['DTSTART'] ?? '';
        final dtEndStr = ev['DTEND'] ?? dtStartStr;
        final categories = (ev['CATEGORIES'] ?? '').toLowerCase();

        final startDate = _parseIcsDateTime(dtStartStr) ?? DateTime.now();
        final endDate = _parseIcsDateTime(dtEndStr) ?? startDate;

        final lowerTitle = title.toLowerCase();
        final isHoliday = categories.contains('holiday') ||
            lowerTitle.contains('holiday') ||
            description.toLowerCase().contains('holiday');
        final isExam = categories.contains('exam') || lowerTitle.contains('exam') || lowerTitle.contains('mid-term');

        // Rules:
        // - "last day of registration," "course withdrawal," or "course evaluation" -> Administrative
        final isAdmin = lowerTitle.contains('registration') ||
            lowerTitle.contains('advising') ||
            lowerTitle.contains('withdrawal') ||
            lowerTitle.contains('evaluation') ||
            lowerTitle.contains('drop') ||
            lowerTitle.contains('grade') ||
            categories.contains('administrative');

        // - "last day of semester fee" -> semesterFee section
        final isFee = lowerTitle.contains('installment') ||
            lowerTitle.contains('semester fee') ||
            (lowerTitle.contains('fee') && !lowerTitle.contains('drop')) ||
            categories.contains('semesterfee') ||
            categories.contains('fee');

        final isClassNotice = categories.contains('class') ||
            AcademicNotice.isClassScheduleNoticeTitle(title);

        NoticeCategory category;
        if (isHoliday) {
          category = NoticeCategory.holiday;
        } else if (isExam) {
          category = NoticeCategory.exam;
        } else if (isAdmin) {
          category = NoticeCategory.administrative;
        } else if (isFee) {
          category = NoticeCategory.semesterFee;
        } else if (isClassNotice) {
          category = NoticeCategory.classNotice;
        } else {
          // Others are Events (e.g. orientation, classes begin)
          category = NoticeCategory.event;
        }

        results.add(AcademicNotice(
          id: ev['UID'] ?? 'NOT-ICS-$counter',
          title: title,
          description: description,
          startDate: startDate,
          endDate: endDate,
          category: category,
          isHoliday: isHoliday,
          priority: isHoliday || isFee || isExam ? NoticePriority.urgent : NoticePriority.medium,
        ));
        counter++;
      }

      if (results.isEmpty) {
        return ParseResult.failure('No academic calendar notices found in .ics file.');
      }

      return ParseResult.success(results);
    } catch (e) {
      return ParseResult.failure('Failed to parse .ics academic calendar: ${e.toString()}');
    }
  }

  // ===================== ICS EXPORTER WITH HOLIDAY CONFLICT RULE =====================

  /// Exports the entire academic schedule and class timetables to standard .ics iCalendar format.
  /// Enforces Holiday rule: Classes occurring on any holiday date are excluded from the exported calendar!
  static String exportCalendarToIcs(
    CalendarService calendarService, {
    DateTime? startDate,
    DateTime? endDate,
  }) {
    final start = startDate ?? DateTime.now().subtract(const Duration(days: 30));
    final end = endDate ?? DateTime.now().add(const Duration(days: 90));

    final StringBuffer sb = StringBuffer();
    sb.writeln('BEGIN:VCALENDAR');
    sb.writeln('VERSION:2.0');
    sb.writeln('PRODID:-//EduCal//Smart Academic Calendar & Conflict Resolver//EN');
    sb.writeln('CALSCALE:GREGORIAN');
    sb.writeln('METHOD:PUBLISH');
    sb.writeln('X-WR-CALNAME:EduCal Academic Schedule');

    // 1. Export Academic Notices (Holidays, Fee Deadlines, Exams)
    for (var notice in calendarService.notices) {
      sb.writeln('BEGIN:VEVENT');
      sb.writeln('UID:${notice.id}@educal.app');
      sb.writeln('DTSTAMP:${_formatIcsDate(DateTime.now())}T000000Z');
      sb.writeln('DTSTART;VALUE=DATE:${_formatIcsDate(notice.startDate)}');
      sb.writeln('DTEND;VALUE=DATE:${_formatIcsDate(notice.endDate.add(const Duration(days: 1)))}');
      sb.writeln('SUMMARY:${_escapeIcs(notice.title)}');
      sb.writeln('DESCRIPTION:${_escapeIcs(notice.description)}');
      sb.writeln('CATEGORIES:${notice.isHoliday ? 'HOLIDAY' : notice.category.name.toUpperCase()}');
      if (notice.isHoliday) {
        sb.writeln('X-EDUCAL-TYPE:HOLIDAY-NO-CLASSES');
      }
      sb.writeln('END:VEVENT');
    }

    // 2. Export Class Schedules (Iterate each day and exclude holidays)
    DateTime current = DateTime(start.year, start.month, start.day);
    final endDay = DateTime(end.year, end.month, end.day);

    while (!current.isAfter(endDay)) {
      final daySchedule = calendarService.getDaySchedule(current);

      // Crucial logic: Only export classes if the day is NOT a holiday
      if (!daySchedule.isHoliday) {
        for (var cls in daySchedule.activeClasses) {
          final dateStr = _formatIcsDate(current);
          final startParts = cls.startTime.split(':');
          final endParts = cls.endTime.split(':');
          final startH = (int.tryParse(startParts[0]) ?? 9).toString().padLeft(2, '0');
          final startM = (startParts.length > 1 ? (int.tryParse(startParts[1]) ?? 0) : 0).toString().padLeft(2, '0');
          final endH = (int.tryParse(endParts[0]) ?? 10).toString().padLeft(2, '0');
          final endM = (endParts.length > 1 ? (int.tryParse(endParts[1]) ?? 0) : 0).toString().padLeft(2, '0');

          sb.writeln('BEGIN:VEVENT');
          sb.writeln('UID:CLS-${cls.id}-$dateStr@educal.app');
          sb.writeln('DTSTAMP:${_formatIcsDate(DateTime.now())}T000000Z');
          sb.writeln('DTSTART:${dateStr}T$startH${startM}00');
          sb.writeln('DTEND:${dateStr}T$endH${endM}00');
          sb.writeln('SUMMARY:${_escapeIcs('${cls.courseCode}: ${cls.subject}')}');
          sb.writeln('DESCRIPTION:${_escapeIcs('Instructor: ${cls.instructor}, Room: ${cls.room}')}');
          sb.writeln('LOCATION:${_escapeIcs(cls.room)}');
          sb.writeln('CATEGORIES:CLASS');
          sb.writeln('END:VEVENT');
        }
      }

      current = current.add(const Duration(days: 1));
    }

    sb.writeln('END:VCALENDAR');
    return sb.toString();
  }

  // ===================== JSON PARSING =====================

  static ParseResult<ClassSchedule> _parseClassJson(String jsonStr) {
    try {
      final dynamic decoded = jsonDecode(jsonStr);
      final List<dynamic> list = decoded is List ? decoded : [decoded];
      final List<ClassSchedule> results = [];

      for (var item in list) {
        if (item is Map<String, dynamic>) {
          results.add(ClassSchedule.fromJson(item));
        } else if (item is Map) {
          results.add(ClassSchedule.fromJson(Map<String, dynamic>.from(item)));
        }
      }

      if (results.isEmpty) {
        return ParseResult.failure('No valid class schedules found in JSON.');
      }
      return ParseResult.success(results);
    } catch (e) {
      return ParseResult.failure('Invalid JSON syntax: ${e.toString()}');
    }
  }

  static ParseResult<AcademicNotice> _parseAcademicJson(String jsonStr) {
    try {
      final dynamic decoded = jsonDecode(jsonStr);
      final List<dynamic> list = decoded is List ? decoded : [decoded];
      final List<AcademicNotice> results = [];

      for (var item in list) {
        if (item is Map<String, dynamic>) {
          results.add(AcademicNotice.fromJson(item));
        } else if (item is Map) {
          results.add(AcademicNotice.fromJson(Map<String, dynamic>.from(item)));
        }
      }

      if (results.isEmpty) {
        return ParseResult.failure('No valid academic notices found in JSON.');
      }
      return ParseResult.success(results);
    } catch (e) {
      return ParseResult.failure('Invalid JSON syntax: ${e.toString()}');
    }
  }

  // ===================== CSV PARSING =====================

  static ParseResult<ClassSchedule> _parseClassCsv(String csvStr) {
    try {
      final lines = const LineSplitter().convert(csvStr).where((l) => l.trim().isNotEmpty).toList();
      if (lines.isEmpty) {
        return ParseResult.failure('CSV file is empty.');
      }

      final header = lines.first.toLowerCase().split(',').map((h) => h.trim()).toList();
      final idIdx = header.indexOf('id');
      final subjectIdx = header.indexOf('subject');
      final codeIdx = header.indexOf('coursecode');
      final sectionIdx = header.indexOf('section');
      final dayIdx = header.indexOf('dayofweek');
      final startIdx = header.indexOf('starttime');
      final endIdx = header.indexOf('endtime');
      final roomIdx = header.indexOf('room');
      final instructorIdx = header.indexOf('instructor');
      final colorIdx = header.indexOf('color');

      final List<ClassSchedule> results = [];
      for (int i = 1; i < lines.length; i++) {
        final cols = _splitCsvLine(lines[i]);
        if (cols.length < 4) continue;

        String getCol(int idx, [String fallback = '']) {
          if (idx >= 0 && idx < cols.length) {
            return cols[idx].trim();
          }
          return fallback;
        }

        final subject = getCol(subjectIdx, cols.length > 1 ? cols[1] : 'Subject');
        final code = codeIdx < 0 ? courseCodeForTitle(subject) ?? getCol(codeIdx, 'CODE') : getCol(codeIdx);
        final dayStr = getCol(dayIdx, cols.length > 3 ? cols[3] : '1');
        final day = _parseDayOfWeek(dayStr);
        final start = getCol(startIdx, cols.length > 4 ? cols[4] : '09:00');
        final end = getCol(endIdx, cols.length > 5 ? cols[5] : '10:00');
        final room = getCol(roomIdx, cols.length > 6 ? cols[6] : 'TBA');
        final instructor = getCol(instructorIdx, cols.length > 7 ? cols[7] : 'Instructor');
        final color = getCol(colorIdx, '#2563EB');

        results.add(ClassSchedule(
          id: getCol(idIdx, 'CLS-$i'),
          subject: subject,
          courseCode: code,
          section: getCol(sectionIdx),
          dayOfWeek: day,
          startTime: start,
          endTime: end,
          room: room,
          instructor: instructor,
          colorHex: color.isNotEmpty ? color : '#2563EB',
        ));
      }

      if (results.isEmpty) {
        return ParseResult.failure('No valid records parsed from CSV.');
      }
      return ParseResult.success(results);
    } catch (e) {
      return ParseResult.failure('Failed to parse CSV: ${e.toString()}');
    }
  }

  static ParseResult<AcademicNotice> _parseAcademicCsv(String csvStr) {
    try {
      final lines = const LineSplitter().convert(csvStr).where((l) => l.trim().isNotEmpty).toList();
      if (lines.isEmpty) {
        return ParseResult.failure('CSV file is empty.');
      }

      final header = lines.first.toLowerCase().split(',').map((h) => h.trim()).toList();
      final idIdx = header.indexOf('id');
      final titleIdx = header.indexOf('title');
      final descIdx = header.indexOf('description');
      final startIdx = header.indexOf('startdate');
      final endIdx = header.indexOf('enddate');
      final catIdx = header.indexOf('category');
      final holIdx = header.indexOf('isholiday');
      final prioIdx = header.indexOf('priority');

      final List<AcademicNotice> results = [];
      for (int i = 1; i < lines.length; i++) {
        final cols = _splitCsvLine(lines[i]);
        if (cols.length < 3) continue;

        String getCol(int idx, [String fallback = '']) {
          if (idx >= 0 && idx < cols.length) {
            return cols[idx].trim();
          }
          return fallback;
        }

        final title = getCol(titleIdx, cols.length > 1 ? cols[1] : 'Notice');
        final desc = getCol(descIdx, cols.length > 2 ? cols[2] : '');
        final start = DateTime.tryParse(getCol(startIdx, DateTime.now().toIso8601String())) ?? DateTime.now();
        final end = DateTime.tryParse(getCol(endIdx, getCol(startIdx))) ?? start;
        final catStr = getCol(catIdx, 'other').toLowerCase();
        final holStr = getCol(holIdx, 'false').toLowerCase();
        final isHol = holStr == 'true' || catStr.contains('holiday');

        NoticeCategory cat;
        if (catStr.contains('holiday') || isHol) {
          cat = NoticeCategory.holiday;
        } else if (catStr.contains('fee')) {
          cat = NoticeCategory.semesterFee;
        } else if (catStr.contains('exam')) {
          cat = NoticeCategory.exam;
        } else if (catStr.contains('admin')) {
          cat = NoticeCategory.administrative;
        } else if (catStr.contains('event')) {
          cat = NoticeCategory.event;
        } else {
          cat = NoticeCategory.other;
        }

        final prioStr = getCol(prioIdx, 'medium').toLowerCase();
        NoticePriority prio;
        if (prioStr.contains('urgent')) {
          prio = NoticePriority.urgent;
        } else if (prioStr.contains('high')) {
          prio = NoticePriority.high;
        } else if (prioStr.contains('low')) {
          prio = NoticePriority.low;
        } else {
          prio = NoticePriority.medium;
        }

        results.add(AcademicNotice(
          id: getCol(idIdx, 'NOT-$i'),
          title: title,
          description: desc,
          startDate: start,
          endDate: end,
          category: cat,
          isHoliday: isHol,
          priority: prio,
        ));
      }

      if (results.isEmpty) {
        return ParseResult.failure('No valid records parsed from CSV.');
      }
      return ParseResult.success(results);
    } catch (e) {
      return ParseResult.failure('Failed to parse CSV: ${e.toString()}');
    }
  }

  // ===================== HELPER METHODS =====================

  static List<String> _unfoldIcsLines(String icsStr) {
    final rawLines = const LineSplitter().convert(icsStr);
    final List<String> unfolded = [];
    for (var line in rawLines) {
      if (line.isEmpty) continue;
      if (line.startsWith(' ') || line.startsWith('\t')) {
        if (unfolded.isNotEmpty) {
          unfolded[unfolded.length - 1] += line.substring(1);
        } else {
          unfolded.add(line.trim());
        }
      } else {
        unfolded.add(line);
      }
    }
    return unfolded;
  }

  static List<Map<String, String>> _extractIcsEvents(String icsStr) {
    final List<Map<String, String>> events = [];
    final lines = _unfoldIcsLines(icsStr);
    Map<String, String>? currentEvent;

    for (var line in lines) {
      final trimmed = line.trim();
      if (trimmed == 'BEGIN:VEVENT') {
        currentEvent = {};
      } else if (trimmed == 'END:VEVENT') {
        if (currentEvent != null) {
          events.add(currentEvent);
          currentEvent = null;
        }
      } else if (currentEvent != null && trimmed.contains(':')) {
        final colonIdx = trimmed.indexOf(':');
        final keyPart = trimmed.substring(0, colonIdx).split(';')[0].toUpperCase().trim();
        final valuePart = trimmed.substring(colonIdx + 1).trim();
        currentEvent[keyPart] = valuePart;
      }
    }

    return events;
  }

  static String _extractTimeFromIcs(String dtStr, {required String fallback}) {
    if (!dtStr.contains('T')) return fallback;
    final isUtc = dtStr.toUpperCase().endsWith('Z');
    final timeRaw = dtStr.split('T')[1].replaceAll('Z', '').trim();
    if (timeRaw.length < 4) return fallback;
    int hour = int.tryParse(timeRaw.substring(0, 2)) ?? 9;
    final int minute = int.tryParse(timeRaw.substring(2, 4)) ?? 0;

    // Bangladesh Standard Time (BST) is UTC+6
    // If tagged as UTC 'Z' or hour is early AM (< 7), convert to BST
    if (isUtc || hour < 7) {
      hour = (hour + 6) % 24;
    }
    return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
  }

  static String _addDurationToTime(String startTime, String durationStr) {
    final parts = startTime.split(':');
    int h = int.tryParse(parts[0]) ?? 9;
    int m = int.tryParse(parts[1]) ?? 0;
    int addMinutes = 90; // Default 1 hour 30 mins

    if (durationStr.isNotEmpty) {
      final upper = durationStr.toUpperCase();
      final hMatch = RegExp(r'(\d+)H').firstMatch(upper);
      final mMatch = RegExp(r'(\d+)M').firstMatch(upper);
      int parsedMins = 0;
      if (hMatch != null) parsedMins += (int.tryParse(hMatch.group(1)!) ?? 0) * 60;
      if (mMatch != null) parsedMins += int.tryParse(mMatch.group(1)!) ?? 0;
      if (parsedMins > 0) addMinutes = parsedMins;
    }

    final totalMins = h * 60 + m + addMinutes;
    final endH = (totalMins ~/ 60) % 24;
    final endM = totalMins % 60;
    return '${endH.toString().padLeft(2, '0')}:${endM.toString().padLeft(2, '0')}';
  }

  static DateTime? _parseIcsDateTime(String str) {
    if (str.isEmpty) return null;
    final isUtc = str.toUpperCase().endsWith('Z');
    final clean = str.replaceAll('-', '').replaceAll(':', '').replaceAll('Z', '').trim();
    if (clean.length >= 8) {
      final year = int.tryParse(clean.substring(0, 4)) ?? 2026;
      final month = int.tryParse(clean.substring(4, 6)) ?? 1;
      final day = int.tryParse(clean.substring(6, 8)) ?? 1;
      int hour = 0;
      int minute = 0;
      if (clean.length >= 12 && clean.contains('T')) {
        final tIdx = clean.indexOf('T');
        if (clean.length >= tIdx + 5) {
          hour = int.tryParse(clean.substring(tIdx + 1, tIdx + 3)) ?? 0;
          minute = int.tryParse(clean.substring(tIdx + 3, tIdx + 5)) ?? 0;
        }
      }
      var dt = DateTime(year, month, day, hour, minute);
      if (isUtc) {
        dt = dt.add(const Duration(hours: 6));
      }
      return dt;
    }
    return null;
  }

  static int _dayCodeToWeekday(String code) {
    final clean = code.replaceAll(RegExp(r'[^A-Z]'), '').trim();
    switch (clean) {
      case 'MO':
        return 1;
      case 'TU':
        return 2;
      case 'WE':
        return 3;
      case 'TH':
        return 4;
      case 'FR':
        return 5;
      case 'SA':
        return 6;
      case 'SU':
        return 7;
      default:
        return 1;
    }
  }

  static String _formatIcsDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y$m$d';
  }

  static String _escapeIcs(String text) {
    return text.replaceAll('\\', '\\\\').replaceAll('\n', '\\n').replaceAll(',', '\\,');
  }

  static List<String> _splitCsvLine(String line) {
    final List<String> result = [];
    final StringBuffer current = StringBuffer();
    bool insideQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        insideQuotes = !insideQuotes;
      } else if (char == ',' && !insideQuotes) {
        result.add(current.toString());
        current.clear();
      } else {
        current.write(char);
      }
    }
    result.add(current.toString());
    return result;
  }

  static int _parseDayOfWeek(String input) {
    final clean = input.trim().toLowerCase();
    final asInt = int.tryParse(clean);
    if (asInt != null && asInt >= 1 && asInt <= 7) {
      return asInt;
    }
    if (clean.startsWith('mon')) return 1;
    if (clean.startsWith('tue')) return 2;
    if (clean.startsWith('wed')) return 3;
    if (clean.startsWith('thu')) return 4;
    if (clean.startsWith('fri')) return 5;
    if (clean.startsWith('sat')) return 6;
    if (clean.startsWith('sun')) return 7;
    return 1;
  }
}
