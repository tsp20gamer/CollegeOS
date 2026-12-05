package com.collegeos.app

import java.util.Calendar

/**
 * What the home-screen widget shows at one moment, worked out on the phone from
 * the timetable CollegeOS last wrote, so "now", "in 25 min" and the rest of the
 * day keep moving even when the app is not opened.
 *
 * Kept in step with lib/features/home_widget/domain/home_widget_timeline.dart,
 * whose Dart tests pin the behaviour both follow. Pure Kotlin (no Android
 * types) so it can be checked on the JVM.
 */
object CollegeOsWidgetTimeline {
    enum class State { NOT_SET_UP, NO_TIMETABLE, STALE, CURRENT, NEXT, DONE_FOR_TODAY, DAY_OFF }

    enum class DayKind { CLASSES, FREE, HOLIDAY, CLOSED, OUTSIDE }

    data class ClassItem(
        val start: Int,
        val end: Int,
        val subject: String,
        val room: String,
        val color: Int,
    )

    data class Day(
        /** yyyy-MM-dd, local. */
        val date: String,
        val kind: DayKind,
        val note: String,
        val classes: List<ClassItem>,
    )

    data class Schedule(val hasTimetable: Boolean, val days: List<Day>)

    data class View(
        val state: State,
        val label: String,
        val title: String,
        val time: String,
        val meta: String,
        val badge: String?,
        val laterToday: List<ClassItem>,
        val accentColor: Int?,
        /** Epoch millis of the first moment any text changes. */
        val nextRefreshAt: Long,
        /** Today's classes, and how many have ended ("1 of 4 done"). */
        val classesToday: Int = 0,
        val classesDone: Int = 0,
    ) {
        val isLive: Boolean get() = state == State.CURRENT
    }

    private val weekdays = arrayOf("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")

    fun resolve(schedule: Schedule?, now: Calendar): View {
        val today = dateKey(now)
        val midnight = atMinute(now, 24 * 60)
        if (schedule == null) {
            return message(State.NOT_SET_UP, "COLLEGEOS", "Open CollegeOS", "to load your timetable", midnight)
        }
        if (!schedule.hasTimetable) {
            return message(State.NO_TIMETABLE, "TIMETABLE", "No timetable yet", "Tap to add your classes", midnight)
        }
        val index = schedule.days.indexOfFirst { it.date == today }
        if (index < 0) {
            return message(State.STALE, "TIMETABLE", "Open CollegeOS", "to refresh your week", midnight)
        }
        val day = schedule.days[index]
        val upcoming = upcoming(schedule.days, index, now)
        val minute = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)

        if (day.kind != DayKind.CLASSES) {
            val (label, fallback) = when (day.kind) {
                DayKind.HOLIDAY -> "HOLIDAY" to "Holiday"
                DayKind.CLOSED -> "COLLEGE CLOSED" to "College closed"
                else -> "TODAY" to "No classes today"
            }
            val isOff = day.kind == DayKind.HOLIDAY || day.kind == DayKind.CLOSED
            return dayOff(
                State.DAY_OFF,
                label,
                if (isOff && day.note.isNotEmpty()) day.note else fallback,
                upcoming,
                midnight,
            )
        }

        var current: ClassItem? = null
        for (item in day.classes) {
            if (item.start <= minute && minute < item.end) {
                if (current == null || item.start >= current.start) current = item
            }
        }
        val later = day.classes.filter { it.start > minute }
        val done = day.classes.count { it.end <= minute }

        if (current != null) {
            var refresh = atMinute(now, current.end)
            if (later.isNotEmpty()) refresh = minOf(refresh, atMinute(now, later.first().start))
            return View(
                state = State.CURRENT,
                label = "IN CLASS",
                title = current.subject,
                time = formatRange(current.start, current.end),
                meta = current.room,
                badge = "now",
                laterToday = later,
                accentColor = current.color,
                nextRefreshAt = minOf(refresh, midnight),
                classesToday = day.classes.size,
                classesDone = done,
            )
        }
        if (later.isNotEmpty()) {
            val next = later.first()
            val minutesUntil = next.start - minute
            return View(
                state = State.NEXT,
                label = "UP NEXT",
                title = next.subject,
                time = formatRange(next.start, next.end),
                meta = next.room,
                badge = countdown(minutesUntil),
                laterToday = later.drop(1),
                accentColor = next.color,
                nextRefreshAt = minOf(countdownChange(now, next.start, minutesUntil), midnight),
                classesToday = day.classes.size,
                classesDone = done,
            )
        }
        return dayOff(State.DONE_FOR_TODAY, "TODAY", "No more classes today", upcoming, midnight)
    }

    /** "in 25 min"; from an hour on rounded down to 5 min ("in 1 h 40 min"). */
    fun countdown(minutes: Int): String {
        if (minutes <= 0) return "now"
        if (minutes < 60) return "in $minutes min"
        val rounded = minutes - minutes % 5
        val hours = rounded / 60
        val rest = rounded % 60
        return if (rest == 0) "in $hours h" else "in $hours h $rest min"
    }

    fun formatRange(start: Int, end: Int): String =
        if (start / 720 == end / 720) "${clock(start)} – ${formatTime(end)}"
        else "${formatTime(start)} – ${formatTime(end)}"

    fun formatTime(minutes: Int): String {
        val suffix = if ((minutes / 60) % 24 >= 12) "PM" else "AM"
        return "${clock(minutes)} $suffix"
    }

    /** "9:00" (12-hour, no AM/PM) for the compact list rows. */
    fun clock(minutes: Int): String {
        val hour = (minutes / 60) % 24
        val displayHour = if (hour % 12 == 0) 12 else hour % 12
        return "$displayHour:${(minutes % 60).toString().padStart(2, '0')}"
    }

    fun dateKey(calendar: Calendar): String =
        "%04d-%02d-%02d".format(
            calendar.get(Calendar.YEAR),
            calendar.get(Calendar.MONTH) + 1,
            calendar.get(Calendar.DAY_OF_MONTH),
        )

    private fun countdownChange(now: Calendar, start: Int, minutesUntil: Int): Long {
        val minute = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
        if (minutesUntil <= 60) return atMinute(now, minute + 1)
        val rounded = minutesUntil - minutesUntil % 5
        return atMinute(now, start - (rounded - 1))
    }

    private fun upcoming(days: List<Day>, todayIndex: Int, now: Calendar): Pair<String, ClassItem>? {
        for (i in todayIndex + 1 until days.size) {
            val day = days[i]
            if (day.kind != DayKind.CLASSES || day.classes.isEmpty()) continue
            val date = parseDate(day.date) ?: continue
            val todayStart = startOfDay(now)
            val diff = Math.round((startOfDay(date) - todayStart) / 86_400_000.0).toInt()
            // Calendar: SUNDAY = 1 ... SATURDAY = 7; the labels start on Monday.
            val weekdayIndex = (date.get(Calendar.DAY_OF_WEEK) + 5) % 7
            val label = if (diff == 1) "Tomorrow" else weekdays[weekdayIndex]
            return label to day.classes.first()
        }
        return null
    }

    private fun dayOff(
        state: State,
        label: String,
        title: String,
        upcoming: Pair<String, ClassItem>?,
        midnight: Long,
    ) = View(
        state = state,
        label = label,
        title = title,
        // The title says today is over; this line is when the next class is.
        time = if (upcoming == null) "Nothing else this week"
        else "${upcoming.first} · ${formatTime(upcoming.second.start)}",
        meta = if (upcoming == null) ""
        else listOf(upcoming.second.subject, upcoming.second.room).filter { it.isNotEmpty() }.joinToString(" · "),
        badge = null,
        laterToday = emptyList(),
        accentColor = upcoming?.second?.color,
        nextRefreshAt = midnight,
    )

    private fun message(state: State, label: String, title: String, time: String, midnight: Long) = View(
        state = state,
        label = label,
        title = title,
        time = time,
        meta = "",
        badge = null,
        laterToday = emptyList(),
        accentColor = null,
        nextRefreshAt = midnight,
    )

    /** Local wall-clock [minutes] after today's midnight (24 * 60 = next midnight). */
    private fun atMinute(now: Calendar, minutes: Int): Long {
        val calendar = now.clone() as Calendar
        calendar.set(Calendar.HOUR_OF_DAY, 0)
        calendar.set(Calendar.MINUTE, 0)
        calendar.set(Calendar.SECOND, 0)
        calendar.set(Calendar.MILLISECOND, 0)
        calendar.add(Calendar.MINUTE, minutes)
        return calendar.timeInMillis
    }

    private fun startOfDay(calendar: Calendar): Long = atMinute(calendar, 0)

    private fun parseDate(value: String): Calendar? {
        val parts = value.split("-")
        if (parts.size != 3) return null
        val year = parts[0].toIntOrNull() ?: return null
        val month = parts[1].toIntOrNull() ?: return null
        val dayOfMonth = parts[2].toIntOrNull() ?: return null
        return Calendar.getInstance().apply {
            clear()
            set(year, month - 1, dayOfMonth)
        }
    }
}
