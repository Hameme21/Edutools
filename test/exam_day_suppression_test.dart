import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:educal/models/academic_notice.dart';
import 'package:educal/models/class_schedule.dart';
import 'package:educal/models/reminder_notification.dart';
import 'package:educal/screens/dashboard/daily_schedule_widget.dart';
import 'package:educal/services/android_notification_service.dart';
import 'package:educal/services/calendar_service.dart';
import 'package:educal/services/file_parser_service.dart';
import 'package:educal/services/reminder_service.dart';
import 'package:educal/services/sample_data_service.dart';

void main() {
  group('Exam Day Routine Removal & Class Notification Suppression Tests', () {
    late CalendarService calendar;
    late ReminderService reminders;

    setUp(() {
      calendar = CalendarService();
      calendar.setNotices(SampleDataService.getOfficialAcademicCalendar());
      // Active trimester window covering Dec 5-12 Mid-Term Exam
      calendar.setRoutineDateRange(
        startDate: DateTime(2026, 10, 27),
        endDate: DateTime(2027, 1, 20),
        isAutoFigured: true,
      );
      // Add classes on Saturday (6), Sunday (7), Monday (1), and Wednesday (3)
      for (final day in [6, 7, 1, 3]) {
        calendar.addClass(ClassSchedule(
          id: 'CLS-DAY-$day',
          subject: 'Course $day',
          courseCode: 'CSE-30$day',
          dayOfWeek: day,
          startTime: '10:00',
          endTime: '11:30',
          room: 'Room 40$day',
          instructor: 'Dr. Test',
        ));
      }
      reminders = ReminderService(calendar);
    });

    test('Exam days remove active classes while preserving normal class days', () {
      // Mid-Term Exam runs Dec 5 (Sat) to Dec 12 (Sat), 2026
      final examSat = DateTime(2026, 12, 5);
      final examWed = DateTime(2026, 12, 9);
      final regularMon = DateTime(2026, 11, 30);

      final satSched = calendar.getDaySchedule(examSat);
      expect(satSched.isExamDay, isTrue);
      expect(satSched.activeClasses, isEmpty);
      expect(satSched.hasClassesRemoved, isTrue);
      expect(satSched.classesCancelledDueToExam, isTrue);

      final wedSched = calendar.getDaySchedule(examWed);
      expect(wedSched.isExamDay, isTrue);
      expect(wedSched.activeClasses, isEmpty);

      final normalSched = calendar.getDaySchedule(regularMon);
      expect(normalSched.isExamDay, isFalse);
      expect(normalSched.activeClasses.length, equals(1));
      expect(normalSched.activeClasses.first.courseCode, equals('CSE-301'));
    });

    test('No class notifications (neither active nor muted) are generated or scheduled on exam days', () {
      // Check full Mid-Term week: Dec 5 to Dec 12, 2026 (7 days ahead)
      final examStart = DateTime(2026, 12, 5);
      reminders.refreshReminders(referenceDate: examStart, daysAhead: 7, scheduleNative: false);

      final classNotifs = reminders.notifications
          .where((n) => n.type == NotificationType.classReminder)
          .toList();
      expect(classNotifs, isEmpty);

      // Exam reminders are still delivered
      final examNotifs = reminders.notifications
          .where((n) => n.type == NotificationType.examReminder)
          .toList();
      expect(examNotifs, isNotEmpty);

      // Android native alarm payload contains zero 'classes' channel entries during exam days
      final payload = AndroidNotificationService.buildPayload(
        reminders.notifications,
        now: DateTime(2026, 12, 5, 0, 1),
      );
      expect(payload.where((p) => p['channel'] == 'classes'), isEmpty);
      expect(payload.where((p) => p['channel'] == 'exams'), isNotEmpty);
    });

    test('ICS export omits classes on exam days', () {
      final ics = FileParserService.exportCalendarToIcs(
        calendar,
        startDate: DateTime(2026, 12, 5),
        endDate: DateTime(2026, 12, 12),
      );
      expect(ics, isNot(contains('UID:CLS-')));
      expect(ics, isNot(contains('CATEGORIES:CLASS\n')));
      expect(ics, isNot(contains('CATEGORIES:CLASS\r\n')));
    });

    testWidgets('DailyScheduleWidget removes CLASS TIMETABLE section on exam days', (tester) async {
      final examSched = calendar.getDaySchedule(DateTime(2026, 12, 5));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DailyScheduleWidget(schedule: examSched),
            ),
          ),
        ),
      );

      expect(find.text('Exam Day • All Classes Removed'), findsOneWidget);
      expect(find.text('Exam Day'), findsOneWidget);
      expect(find.text('CLASS TIMETABLE'), findsNothing);
      expect(find.text('CSE-306'), findsNothing);

      // Contrast: normal class day renders CLASS TIMETABLE and the class card
      final normalSched = calendar.getDaySchedule(DateTime(2026, 11, 30));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DailyScheduleWidget(schedule: normalSched),
            ),
          ),
        ),
      );

      expect(find.text('CLASS TIMETABLE'), findsOneWidget);
      expect(find.text('CSE-301'), findsOneWidget);
    });
  });
}
