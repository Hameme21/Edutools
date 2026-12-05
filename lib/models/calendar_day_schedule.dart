import 'class_schedule.dart';
import 'academic_notice.dart';

class CalendarDaySchedule {
  final DateTime date;
  final bool isHoliday;
  final bool isExamDay;
  final bool isClassesSuspended;
  final List<AcademicNotice> holidayNotices;
  final List<AcademicNotice> examNotices;
  final List<AcademicNotice> otherNotices;
  final List<ClassSchedule> scheduledClasses;
  final bool isOutsideRoutineRange;
  final bool isBeforeRoutineStart;
  final bool isAfterRoutineEnd;
  final String? routineStatusMessage;

  CalendarDaySchedule({
    required this.date,
    required this.isHoliday,
    this.isExamDay = false,
    this.isClassesSuspended = false,
    required this.holidayNotices,
    this.examNotices = const [],
    required this.otherNotices,
    required this.scheduledClasses,
    this.isOutsideRoutineRange = false,
    this.isBeforeRoutineStart = false,
    this.isAfterRoutineEnd = false,
    this.routineStatusMessage,
  });

  /// When a holiday falls on a day with scheduled classes,
  /// classes are cancelled and reminders are suppressed.
  bool get classesCancelledDueToHoliday => isHoliday && scheduledClasses.isNotEmpty;

  /// When an exam day falls on a day with scheduled classes,
  /// class routines are removed and class notifications are suppressed.
  bool get classesCancelledDueToExam => isExamDay && scheduledClasses.isNotEmpty;

  /// Whether classes are suppressed for the day (holiday, exam day, suspended, or outside routine range).
  bool get hasClassesRemoved =>
      isHoliday || isExamDay || isClassesSuspended || isOutsideRoutineRange;

  /// Returns only active classes if NOT a holiday, NOT an exam day, NOT suspended, and inside routine window.
  List<ClassSchedule> get activeClasses =>
      hasClassesRemoved ? [] : scheduledClasses;

  /// Returns true if this day has any notices (holidays, exams, fee deadlines, events)
  bool get hasNotices => holidayNotices.isNotEmpty || otherNotices.isNotEmpty;

  /// Returns total event count (classes + notices)
  int get totalEventCount =>
      (hasClassesRemoved ? 0 : scheduledClasses.length) +
      holidayNotices.length +
      otherNotices.length;

  /// Holiday names joined
  String get holidayNameSummary =>
      holidayNotices.map((n) => n.title).join(', ');

  /// Exam names joined
  String get examNameSummary =>
      examNotices.map((n) => n.title).join(', ');
}

