package com.auramind.auramind_mobile

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.ContentProviderOperation
import android.content.Intent
import android.provider.CalendarContract
import android.provider.CalendarContract.Reminders
import android.content.ContentValues
import android.content.pm.PackageManager
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import android.provider.CalendarContract.Instances
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.Executors

internal class DeviceCalendar(private val activity: Activity) {
    private val worker = Executors.newSingleThreadExecutor()
    private var pending: Pair<MethodCall, MethodChannel.Result>? = null
    private val resolver get() = activity.contentResolver

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "viewEvent") {
            val id = call.argument<Number>("id")?.toLong()
            if (id == null || id <= 0) {
                result.error("calendar_invalid", "Evento no disponible.", null)
                return
            }
            try {
                activity.startActivity(Intent(Intent.ACTION_VIEW, ContentUris.withAppendedId(Events.CONTENT_URI, id)))
                result.success(null)
            } catch (_: Exception) {
                result.error("calendar_unavailable", "No se pudo abrir el evento.", null)
            }
            return
        }
        val permissions = when (call.method) {
            "agenda" -> listOf(Manifest.permission.READ_CALENDAR)
            "calendars", "saveAppointment" ->
                listOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR)
            else -> {
                result.notImplemented()
                return
            }
        }
        val missing = permissions.filter {
            activity.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) {
            execute(call, result)
        } else if (pending != null) {
            result.error("calendar_busy", "Ya hay una solicitud de acceso al calendario.", null)
        } else {
            pending = call to result
            activity.requestPermissions(missing.toTypedArray(), REQUEST_ID)
        }
    }

    fun onPermissions(requestCode: Int, grants: IntArray) {
        if (requestCode != REQUEST_ID) return
        val (call, result) = pending ?: return
        pending = null
        if (grants.isNotEmpty() && grants.all { it == PackageManager.PERMISSION_GRANTED }) {
            execute(call, result)
        } else {
            result.error(
                "calendar_permission",
                "Autoriza Calendario en los permisos de AuraMind para continuar.",
                null,
            )
        }
    }

    private fun execute(call: MethodCall, result: MethodChannel.Result) {
        worker.execute {
            try {
                val value = when (call.method) {
                    "agenda" -> agenda(call)
                    "calendars" -> writableCalendars()
                    else -> saveAppointment(call)
                }
                result.success(value)
            } catch (_: SecurityException) {
                result.error("calendar_permission", "Android restringió el acceso al calendario.", null)
            } catch (error: IllegalArgumentException) {
                result.error("calendar_invalid", error.message, null)
            } catch (_: Exception) {
                result.error("calendar_unavailable", "No se pudo acceder al calendario de Android.", null)
            }
        }
    }

    private fun writableCalendars(): List<Map<String, Any>> {
        val columns = arrayOf(Calendars._ID, Calendars.CALENDAR_DISPLAY_NAME, Calendars.ACCOUNT_NAME, Calendars.ACCOUNT_TYPE)
        return resolver.query(
            Calendars.CONTENT_URI, columns,
            "${Calendars.VISIBLE} = 1 AND ${Calendars.CALENDAR_ACCESS_LEVEL} >= ?",
            arrayOf(Calendars.CAL_ACCESS_CONTRIBUTOR.toString()),
            "${Calendars.VISIBLE} DESC, ${Calendars.CALENDAR_DISPLAY_NAME} ASC",
        )?.use { rows ->
            buildList {
                while (rows.moveToNext()) add(mapOf(
                    "id" to rows.getLong(0),
                    "name" to (rows.getString(1) ?: "Calendario"),
                    "account" to (rows.getString(2) ?: ""),
                    "google" to (rows.getString(3) == "com.google"),
                ))
            }
        } ?: error("Missing calendar provider")
    }

    private fun agenda(call: MethodCall): List<Map<String, Any>> {
        val start = requireNotNull(call.argument<Number>("start")).toLong()
        val end = requireNotNull(call.argument<Number>("end")).toLong()
        require(end > start && end - start <= 8 * 86_400_000L) { "El intervalo de agenda no es válido." }
        val uri = Instances.CONTENT_URI.buildUpon().also {
            ContentUris.appendId(it, start - 86_400_000L)
            ContentUris.appendId(it, end + 86_400_000L)
        }.build()
        val columns = arrayOf(Instances.TITLE, Instances.BEGIN, Instances.END, Instances.ALL_DAY, Instances.CALENDAR_DISPLAY_NAME, Instances.EVENT_ID)
        return resolver.query(
            uri, columns,
            "${Instances.VISIBLE} = ? AND (${Instances.STATUS} IS NULL OR ${Instances.STATUS} != ${Events.STATUS_CANCELED}) AND (${Instances.ALL_DAY} = 1 OR (${Instances.BEGIN} < ? AND ${Instances.END} >= ?))",
            arrayOf("1", end.toString(), start.toString()),
            "${Instances.BEGIN} ASC",
        )?.use { rows ->
            buildList {
                while (rows.moveToNext()) add(mapOf(
                    "title" to (rows.getString(0) ?: "Evento sin título"),
                    "start" to rows.getLong(1),
                    "end" to rows.getLong(2),
                    "allDay" to (rows.getInt(3) == 1),
                    "calendar" to (rows.getString(4) ?: ""),
                    "id" to rows.getLong(5),
                ))
            }
        } ?: error("Missing calendar provider")
    }

    private fun saveAppointment(call: MethodCall): Long {
        val calendar = requireNotNull(call.argument<Number>("calendar")).toLong()
        val title = call.argument<String>("title")?.trim()?.take(120).orEmpty()
        val start = requireNotNull(call.argument<Number>("start")).toLong()
        require(title.isNotEmpty() && start > System.currentTimeMillis()) { "El título o la fecha de la cita no son válidos." }
        require(writableCalendars().any { it["id"] == calendar }) { "El calendario elegido no admite cambios." }
        val medicine = call.argument<Boolean>("medicine") == true
        val daily = medicine && call.argument<Boolean>("daily") == true
        val values = ContentValues().apply {
            put(Events.CALENDAR_ID, calendar)
            put(Events.TITLE, title)
            put(Events.DTSTART, start)
            if (daily) {
                put(Events.RRULE, "FREQ=DAILY")
                put(Events.DURATION, "PT300S")
            } else {
                put(Events.DTEND, start + (if (medicine) 5 else 30) * 60_000)
            }
            if (medicine) put(Events.HAS_ALARM, 1)
            put(Events.EVENT_TIMEZONE, TimeZone.getDefault().id)
        }
        val ops = arrayListOf(ContentProviderOperation.newInsert(Events.CONTENT_URI).withValues(values).build())
        if (medicine) {
            ops.add(ContentProviderOperation.newInsert(Reminders.CONTENT_URI)
                .withValueBackReference(Reminders.EVENT_ID, 0)
                .withValue(Reminders.MINUTES, 0)
                .withValue(Reminders.METHOD, Reminders.METHOD_ALERT)
                .build())
        }
        val uri = resolver.applyBatch(CalendarContract.AUTHORITY, ops).first().uri ?: error("No event ID")
        val id = ContentUris.parseId(uri)
        val verified = try {
            val event = resolver.query(uri, arrayOf(Events.CALENDAR_ID, Events.TITLE, Events.DTSTART, Events.DELETED, Events.RRULE),
                null, null, null)?.use {
                it.moveToFirst() && it.getLong(0) == calendar && it.getString(1) == title &&
                    it.getLong(2) == start && it.getInt(3) == 0 && (!daily || it.getString(4) == "FREQ=DAILY")
            } == true
            event && (!medicine || resolver.query(Reminders.CONTENT_URI, arrayOf(Reminders._ID),
                "${Reminders.EVENT_ID}=? AND ${Reminders.MINUTES}=0 AND ${Reminders.METHOD}=?",
                arrayOf(id.toString(), Reminders.METHOD_ALERT.toString()), null)?.use { it.moveToFirst() } == true)
        } catch (_: Exception) { false }
        require(verified && id > 0) { "No pude verificar el guardado. Revisa el calendario antes de repetirlo." }
        return id
    }

    fun close() {
        pending?.second?.error("calendar_closed", "Se cerró AuraMind.", null)
        pending = null
        worker.shutdown()
    }

    companion object {
        private const val REQUEST_ID = 8704
    }
}
