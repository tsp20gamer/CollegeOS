package com.collegeos.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONObject
import java.util.Calendar

/**
 * CollegeOS home-screen widget: the next (or current) class with a live
 * countdown and the rest of today's classes.
 *
 * Flutter writes the next 8 days of timetable as JSON ("widget_schedule")
 * whenever the timetable, calendar or attendance changes and on launch/resume
 * (lib/features/home_widget). Everything time-based is worked out here at draw
 * time by [CollegeOsWidgetTimeline], and the widget books its own next redraw
 * for the exact minute its text changes (a class starting or ending, the
 * countdown ticking, midnight) with a non-waking AlarmManager alarm: it costs
 * nothing while the screen is off and catches up the moment the phone wakes.
 * updatePeriodMillis (30 min) stays as the system's own fallback.
 */
class CollegeOsHomeWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        renderAll(context, appWidgetManager, appWidgetIds, widgetData)
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_REFRESH,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_BOOT_COMPLETED,
            -> {
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(ComponentName(context, CollegeOsHomeWidgetProvider::class.java))
                if (ids.isNotEmpty()) renderAll(context, manager, ids, HomeWidgetPlugin.getData(context))
            }
            else -> super.onReceive(context, intent)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        val view = CollegeOsWidgetTimeline.resolve(readSchedule(HomeWidgetPlugin.getData(context)), Calendar.getInstance())
        render(context, appWidgetManager, appWidgetId, view, HomeWidgetPlugin.getData(context))
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        alarmManager(context)?.cancel(refreshIntent(context))
    }

    private fun renderAll(
        context: Context,
        manager: AppWidgetManager,
        ids: IntArray,
        widgetData: SharedPreferences,
    ) {
        val view = CollegeOsWidgetTimeline.resolve(readSchedule(widgetData), Calendar.getInstance())
        ids.forEach { render(context, manager, it, view, widgetData) }
        scheduleRefresh(context, view.nextRefreshAt)
    }

    private fun render(
        context: Context,
        manager: AppWidgetManager,
        widgetId: Int,
        view: CollegeOsWidgetTimeline.View,
        widgetData: SharedPreferences,
    ) {
        val options = manager.getAppWidgetOptions(widgetId)
        // Portrait home screens report width as MIN_WIDTH and height as MAX_HEIGHT.
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250)
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 150)
        val wide = width >= WIDE_MIN_WIDTH_DP && height < TALL_MIN_HEIGHT_DP
        val views = RemoteViews(
            context.packageName,
            if (wide) R.layout.college_os_home_widget else R.layout.college_os_home_widget_stacked,
        )
        val open = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse(TIMETABLE_URI))
        views.setOnClickPendingIntent(R.id.widget_container, open)

        views.setTextViewText(R.id.widget_class_label, view.label)
        views.setTextViewText(R.id.widget_class_title, view.title)
        views.setTextViewText(R.id.widget_class_time, view.time)
        setOptionalText(views, R.id.widget_class_meta, view.meta)
        if (view.badge == null) {
            views.setViewVisibility(R.id.widget_badge, View.GONE)
        } else {
            views.setViewVisibility(R.id.widget_badge, View.VISIBLE)
            views.setTextViewText(R.id.widget_badge, view.badge)
            views.setInt(
                R.id.widget_badge,
                "setBackgroundResource",
                if (view.isLive) R.drawable.college_os_widget_badge_live else R.drawable.college_os_widget_badge,
            )
            views.setTextColor(
                R.id.widget_badge,
                context.getColor(if (view.isLive) R.color.widget_badge_live_text else R.color.widget_badge_text),
            )
        }
        val accent = view.accentColor
        if (accent == null) {
            views.setViewVisibility(R.id.widget_accent, View.GONE)
        } else {
            views.setViewVisibility(R.id.widget_accent, View.VISIBLE)
            views.setInt(R.id.widget_accent, "setColorFilter", accent or 0xFF000000.toInt())
        }

        // How many of today's later classes fit: none on 2x2, two-line rows
        // beside the next class on 4x2, one-line rows when stretched taller.
        val capacity = when {
            wide -> ((height - 60) / 33).coerceIn(1, ROW_IDS.size)
            width < WIDE_MIN_WIDTH_DP && height < TALL_MIN_HEIGHT_DP -> 0
            else -> ((height - 140) / 24).coerceIn(1, ROW_IDS.size)
        }
        val later = view.laterToday
        val shown = later.take(capacity)
        ROW_IDS.forEachIndexed { index, ids ->
            val item = shown.getOrNull(index)
            if (item == null) {
                views.setViewVisibility(ids[0], View.GONE)
            } else {
                views.setViewVisibility(ids[0], View.VISIBLE)
                views.setInt(ids[1], "setColorFilter", item.color or 0xFF000000.toInt())
                views.setTextViewText(ids[3], item.subject)
                if (wide) {
                    // Second line: "11:00 AM  ·  Lab 2".
                    views.setTextViewText(ids[2], CollegeOsWidgetTimeline.formatTime(item.start))
                    views.setTextViewText(ids[4], if (item.room.isEmpty()) "" else "  ·  ${item.room}")
                } else {
                    views.setTextViewText(ids[2], CollegeOsWidgetTimeline.clock(item.start))
                    setOptionalText(views, ids[4], item.room)
                }
            }
        }
        val hidden = later.size - shown.size
        val showsClass = view.state == CollegeOsWidgetTimeline.State.CURRENT ||
            view.state == CollegeOsWidgetTimeline.State.NEXT
        val hasListSection = capacity > 0 && showsClass
        views.setViewVisibility(R.id.widget_list_section, if (hasListSection) View.VISIBLE else View.GONE)
        views.setTextViewText(R.id.widget_list_title, "LATER TODAY")
        views.setViewVisibility(R.id.widget_list_empty, if (hasListSection && later.isEmpty()) View.VISIBLE else View.GONE)
        // Footer: "+2 more" when rows were cut; on 2x2 (no list) a summary.
        val footer = when {
            capacity == 0 && hidden > 0 -> "+$hidden more today"
            capacity == 0 && showsClass -> "Last class today"
            hidden > 0 -> "+$hidden more"
            else -> ""
        }
        setOptionalText(views, R.id.widget_footer, footer)

        if (wide) {
            // "1 of 4 done" over a thin bar, under the next class.
            val total = view.classesToday
            val showProgress = showsClass && total > 0
            views.setViewVisibility(R.id.widget_progress_section, if (showProgress) View.VISIBLE else View.GONE)
            if (showProgress) {
                views.setTextViewText(
                    R.id.widget_progress_label,
                    if (view.classesDone == 0) {
                        if (total == 1) "1 class today" else "$total classes today"
                    } else {
                        "${view.classesDone} of $total done"
                    },
                )
                views.setProgressBar(R.id.widget_progress, total, view.classesDone, false)
            }
        }

        // Attendance line only on the tall stacked widget.
        if (!wide) {
            val showAttendance = height >= ATTENDANCE_MIN_HEIGHT_DP &&
                widgetData.getString("widget_date_key", null) == CollegeOsWidgetTimeline.dateKey(Calendar.getInstance())
            val summary = widgetData.getString("widget_attendance_summary", null)
            val status = widgetData.getString("widget_attendance_status", null)
            setOptionalText(
                views,
                R.id.widget_attendance,
                if (showAttendance && summary != null) listOfNotNull(summary, status).joinToString(" · ") else "",
            )
        }
        manager.updateAppWidget(widgetId, views)
    }

    private fun setOptionalText(views: RemoteViews, id: Int, text: String) {
        views.setViewVisibility(id, if (text.isEmpty()) View.GONE else View.VISIBLE)
        views.setTextViewText(id, text)
    }

    private fun scheduleRefresh(context: Context, atMillis: Long) {
        val alarms = alarmManager(context) ?: return
        // A second past the minute so the redraw lands on the new minute.
        val at = maxOf(atMillis + 1_000L, System.currentTimeMillis() + 5_000L)
        val intent = refreshIntent(context)
        try {
            // RTC (not RTC_WAKEUP): never wakes the phone; a refresh due while
            // the screen is off is delivered as soon as it is back on.
            val exactAllowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()
            if (exactAllowed) {
                alarms.setExact(AlarmManager.RTC, at, intent)
            } else {
                alarms.setWindow(AlarmManager.RTC, at, 60_000L, intent)
            }
        } catch (error: SecurityException) {
            alarms.set(AlarmManager.RTC, at, intent)
        }
    }

    private fun alarmManager(context: Context): AlarmManager? =
        context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager

    private fun refreshIntent(context: Context): PendingIntent {
        val intent = Intent(context, CollegeOsHomeWidgetProvider::class.java).setAction(ACTION_REFRESH)
        return PendingIntent.getBroadcast(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    companion object {
        /** Package-relative so it works under the test build's package id too. */
        private const val ACTION_REFRESH = "com.collegeos.app.widget.REFRESH"
        const val TIMETABLE_URI = "collegeos://widget/timetable"
        private const val WIDE_MIN_WIDTH_DP = 200
        private const val TALL_MIN_HEIGHT_DP = 200
        private const val ATTENDANCE_MIN_HEIGHT_DP = 250

        private val ROW_IDS = arrayOf(
            intArrayOf(R.id.widget_row_1, R.id.widget_row_1_dot, R.id.widget_row_1_time, R.id.widget_row_1_title, R.id.widget_row_1_room),
            intArrayOf(R.id.widget_row_2, R.id.widget_row_2_dot, R.id.widget_row_2_time, R.id.widget_row_2_title, R.id.widget_row_2_room),
            intArrayOf(R.id.widget_row_3, R.id.widget_row_3_dot, R.id.widget_row_3_time, R.id.widget_row_3_title, R.id.widget_row_3_room),
            intArrayOf(R.id.widget_row_4, R.id.widget_row_4_dot, R.id.widget_row_4_time, R.id.widget_row_4_title, R.id.widget_row_4_room),
            intArrayOf(R.id.widget_row_5, R.id.widget_row_5_dot, R.id.widget_row_5_time, R.id.widget_row_5_title, R.id.widget_row_5_room),
        )

        /** Reads the JSON Flutter wrote; null when missing or from another version. */
        fun readSchedule(widgetData: SharedPreferences): CollegeOsWidgetTimeline.Schedule? {
            val raw = widgetData.getString("widget_schedule", null) ?: return null
            return try {
                val json = JSONObject(raw)
                if (json.optInt("v") != SCHEDULE_VERSION) return null
                val days = json.optJSONArray("days")
                val parsed = ArrayList<CollegeOsWidgetTimeline.Day>()
                if (days != null) {
                    for (i in 0 until days.length()) {
                        val day = days.getJSONObject(i)
                        val classes = day.optJSONArray("c")
                        val items = ArrayList<CollegeOsWidgetTimeline.ClassItem>()
                        if (classes != null) {
                            for (j in 0 until classes.length()) {
                                val item = classes.getJSONObject(j)
                                items.add(
                                    CollegeOsWidgetTimeline.ClassItem(
                                        start = item.optInt("s"),
                                        end = item.optInt("e"),
                                        subject = item.optString("t"),
                                        room = item.optString("r"),
                                        color = item.optLong("k", 0xFF60A5FA).toInt(),
                                    ),
                                )
                            }
                        }
                        parsed.add(
                            CollegeOsWidgetTimeline.Day(
                                date = day.optString("d"),
                                kind = when (day.optString("k")) {
                                    "classes" -> CollegeOsWidgetTimeline.DayKind.CLASSES
                                    "holiday" -> CollegeOsWidgetTimeline.DayKind.HOLIDAY
                                    "closed" -> CollegeOsWidgetTimeline.DayKind.CLOSED
                                    "outside" -> CollegeOsWidgetTimeline.DayKind.OUTSIDE
                                    else -> CollegeOsWidgetTimeline.DayKind.FREE
                                },
                                note = day.optString("n"),
                                classes = items.sortedBy { it.start },
                            ),
                        )
                    }
                }
                CollegeOsWidgetTimeline.Schedule(json.optBoolean("timetable"), parsed)
            } catch (error: Exception) {
                null
            }
        }

        private const val SCHEDULE_VERSION = 2
    }
}
