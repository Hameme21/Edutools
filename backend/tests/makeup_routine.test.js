const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

for (const file of ['index.html', 'docs/index.html', 'backend/public/index.html']) {
  test(`${file}: academic substitutions apply only on their calendar dates`, () => {
    const html = fs.readFileSync(path.join(__dirname, '../..', file), 'utf8');
    const context = vm.createContext({});
    const start = html.indexOf('const OFFICIAL_2026_CALENDAR = [');
    const end = html.indexOf('\n];', start) + 3;
    vm.runInContext(html.slice(start, end) + '\nvar state = {notices: OFFICIAL_2026_CALENDAR, classes: []};', context);
    // Run the actual page functions with its real academic calendar data.
    for (const name of ['parseDateStr', 'getHolidayNoticesForDate', 'isSemesterBreak',
      'isClassesSuspended', 'isExamPeriod', 'areClassesInSession', 'isDateHoliday',
      'routineDayFromNotice', 'routineWeekdayForDate', 'getActiveClassesForDate', 'getOtherNoticesForDate']) {
      const begin = html.indexOf(`function ${name}(`);
      const next = html.indexOf('\nfunction ', begin + 1);
      vm.runInContext(html.slice(begin, next), context);
    }
    vm.runInContext('state.classes = [2,3,4,6,7].map(dayOfWeek => ({dayOfWeek, startTime:"09:51"}));', context);
    const active = date => JSON.parse(vm.runInContext(
      `JSON.stringify(getActiveClassesForDate(parseDateStr('${date}')))`, context));
    for (const [date, day] of Object.entries({
      '2026-11-05':6, '2026-11-12':6, '2026-11-26':7,
      '2026-12-17':3, '2026-12-31':6, '2026-04-13':2, '2026-11-19':4,
    })) {
      assert.deepEqual(active(date), [{dayOfWeek:day, startTime:'09:51'}]);
    }
    vm.runInContext("state.routineRange = {startDate:'2026-11-13',endDate:'2027-01-20'}", context);
    assert.deepEqual(active('2026-11-12'), []);
    vm.runInContext("state.routineRange = null; state.notices.push({title:'Holiday',startDate:'2026-11-12',endDate:'2026-11-12',isHoliday:true});", context);
    assert.deepEqual(active('2026-11-12'), []);
    assert.deepEqual(active('2026-12-05'), []); // Exam period remains suppressed.
    vm.runInContext('state.classes = state.classes.filter(c => c.dayOfWeek !== 7)', context);
    assert.deepEqual(active('2026-11-26'), []); // No fallback to Thursday classes.
  });

  test(`${file}: regular/online class notices are classNotice and exam days hide classes & notifications`, () => {
    const html = fs.readFileSync(path.join(__dirname, '../..', file), 'utf8');
    const mkEl = () => ({
      style: {}, textContent: '', innerHTML: '', className: '',
      appendChild() {}, querySelector: () => ({ onclick: null }),
    });
    const dom = new Proxy({
      notifBadge: mkEl(), notifCountText: mkEl(), notifList: mkEl(),
      selectedDateTitle: mkEl(), selectedDateSubtitle: mkEl(),
      holidayTag: mkEl(), dayHolidayBanner: mkEl(), dayHolidayTitle: mkEl(),
      dayHolidayDesc: mkEl(), dayHolidayReminderBtn: mkEl(),
      dayClassesSection: mkEl(), dayClassesList: mkEl(),
      dayNoticesSection: mkEl(), dayNoticesList: mkEl(),
    }, { get: (t, p) => (p in t ? t[p] : mkEl()) });
    const context = vm.createContext({
      dom,
      document: { createElement: () => mkEl() },
      openNoticeReminderModal() {},
      state: {
        classes: [1, 2, 3, 4, 6, 7].map(dayOfWeek => ({
          id: `C-${dayOfWeek}`, courseCode: `CSE-${dayOfWeek}01`, subject: 'Test',
          dayOfWeek, startTime: '09:00', endTime: '10:30', room: '101', instructor: 'Prof',
          reminderEnabled: true,
        })),
        notices: [],
        selectedDate: new Date(2026, 11, 5), // Dec 5, 2026 (Mid-Term Exam)
        routineRange: { startDate: '2026-10-27', endDate: '2027-01-20' },
        reminderSettings: { holidayTime: '08:00', classMinutes: 10, normalEventTime: '22:00' },
      },
    });
    const calStart = html.indexOf('const OFFICIAL_2026_CALENDAR = [');
    const calEnd = html.indexOf('\n];', calStart) + 3;
    vm.runInContext(html.slice(calStart, calEnd) + '\nstate.notices = OFFICIAL_2026_CALENDAR;', context);

    for (const name of ['parseDateStr', 'formatDateISO', 'isSameDay', 'daysDiff', 'formatCountdownText',
      'formatDateDisplay', 'getHolidayNoticesForDate', 'isSemesterBreak', 'isClassesSuspended',
      'isClassNoticeTitle', 'normalizeNotice', 'formatCategoryLabel', 'isExamPeriod',
      'areClassesInSession', 'isDateHoliday', 'routineDayFromNotice', 'routineWeekdayForDate',
      'getActiveClassesForDate', 'getOtherNoticesForDate', 'renderAgenda', 'renderNotifications']) {
      const begin = html.indexOf(`function ${name}(`);
      assert.ok(begin > 0, `Missing function ${name} in ${file}`);
      const next = html.indexOf('\nfunction ', begin + 1);
      vm.runInContext(html.slice(begin, next), context);
    }

    // 1. All regular/online/Saturday/Wednesday/makeup class notices are categorized as classNotice
    const classNotices = vm.runInContext(
      `JSON.stringify(OFFICIAL_2026_CALENDAR.filter(n => /regular.*class|make-up class/i.test(n.title)).map(n => n.category))`,
      context
    );
    const categories = JSON.parse(classNotices);
    assert.ok(categories.length >= 8);
    assert.ok(categories.every(c => c === 'classNotice'));

    // 2. normalizeNotice promotes legacy 'event' notices for regular online class
    assert.equal(
      vm.runInContext(`normalizeNotice({title:'Regular Online Class (Wednesday)',category:'event'}).category`, context),
      'classNotice'
    );

    // 3. Exam day hides dayClassesSection in renderAgenda and emits zero class notifications
    vm.runInContext('renderAgenda(); renderNotifications();', context);
    assert.equal(dom.dayClassesSection.style.display, 'none');
    assert.match(dom.selectedDateSubtitle.textContent, /Exam Day/);
    assert.ok(!dom.notifList.innerHTML.includes('Class in '));
  });
}
