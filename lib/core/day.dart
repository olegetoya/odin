DateTime localDay(DateTime d, [int offset = 0]) =>
    DateTime(d.year, d.month, d.day + offset);
DateTime weekStart(DateTime d) => localDay(d, 1 - d.weekday);

String dayKey(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

typedef DateSpan = ({DateTime start, DateTime end});
