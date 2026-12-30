import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/device_schedule.dart';

String calendarDate(DateTime date, {bool allDay = false}) {
  String two(int value) => value.toString().padLeft(2, '0');
  final time = '${two(date.hour)}:${two(date.minute)}';
  return '${date.day}/${date.month}/${date.year} · ${allDay ? 'Todo el día' : time}';
}

Future<({int id, String name})?> confirmCalendar(
  BuildContext context,
  DeviceSchedule schedule,
  DateTime date,
) async {
  final calendars = await DeviceSchedule.writableCalendars();
  if (!context.mounted) return null;
  if (calendars.isEmpty) {
    throw PlatformException(
      code: 'no_calendar',
      message: 'Activa un calendario visible y editable en Android.',
    );
  }
  final detail = schedule.medicine
      ? '${schedule.daily ? "Diariamente" : "Una vez"} · aviso al inicio'
      : '30 min';
  final selected = await showDialog<Map<Object?, Object?>>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text('${schedule.title}\n${calendarDate(date)}\n$detail'),
      children: [
        if (schedule.medicine)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'El nombre será visible en el calendario elegido. Usa uno privado.',
            ),
          ),
        for (final option in calendars)
          ListTile(
            leading: const Icon(Icons.calendar_today_outlined),
            title: Text('Guardar en ${option["name"]}'),
            subtitle: Text(
              [
                if (option['google'] == true) 'Google Calendar',
                if (option['account'] != '') option['account'],
              ].join(' · '),
            ),
            onTap: () => Navigator.pop(context, option),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
      ],
    ),
  );
  if (selected == null || !context.mounted) return null;
  final id = await schedule.saveAppointment(selected['id'] as int, date);
  return (id: id, name: selected['name'] as String);
}

Future<void> openCalendarEvent(BuildContext context, int id) async {
  try {
    await DeviceSchedule.viewEvent(id);
  } on PlatformException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message ?? 'No se pudo abrir el evento.')),
      );
    }
  }
}

class MedicinesTab extends StatefulWidget {
  const MedicinesTab({super.key});
  @override
  State<MedicinesTab> createState() => _MedicinesTabState();
}

class _MedicinesTabState extends State<MedicinesTab> {
  final name = TextEditingController();
  DateTime? start;
  bool daily = false;
  bool busy = false;
  String? status;
  List<Map<Object?, Object?>>? doses;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> chooseDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now,
      lastDate: DateTime(now.year + 5),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (!mounted || time == null) return;
    setState(
      () => start = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> run({required bool save}) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final date = start;
      if (save) {
        if (name.text.trim().isEmpty ||
            date == null ||
            !date.isAfter(DateTime.now())) {
          status = 'Escribe un nombre y elige una fecha y hora futuras.';
          return;
        }
        final schedule = DeviceSchedule(
          kind: ScheduleKind.appointment,
          title: DeviceSchedule.medicinePrefix + name.text.trim(),
          medicine: true,
          daily: daily,
          start: date,
        );
        final result = await confirmCalendar(context, schedule, date);
        if (!mounted || result == null) return;
        status =
            'Recordatorio verificado en ${result.name} · ${calendarDate(date)}.';
        name.clear();
        start = null;
        daily = false;
      }
      doses = null;
      final now = DateTime.now();
      final events = await DeviceSchedule(
        kind: ScheduleKind.agendaWeek,
        title: 'Medicinas',
        start: now,
        end: DateTime(now.year, now.month, now.day + 7),
      ).loadAgenda();
      doses = events
          .where(
            (e) =>
                (e['title'] as String).startsWith(
                  DeviceSchedule.medicinePrefix,
                ) &&
                (e['start'] as int) >= now.millisecondsSinceEpoch,
          )
          .toList();
    } on PlatformException catch (e) {
      status = [
        if (status != null) status,
        e.message ?? 'No se pudo acceder al calendario.',
      ].join(' ');
    } on MissingPluginException {
      status = 'El calendario está disponible en Android.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        'Recordatorios de medicinas',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const Text(
        'El aviso depende de las notificaciones de tu calendario. Toca una toma para editarla o eliminarla allí.',
      ),
      TextField(
        controller: name,
        enabled: !busy,
        maxLength: 100,
        decoration: const InputDecoration(
          labelText: 'Medicina o etiqueta privada',
        ),
      ),
      OutlinedButton.icon(
        onPressed: busy ? null : chooseDate,
        icon: const Icon(Icons.schedule),
        label: Text(
          start == null ? 'Elegir fecha y hora' : calendarDate(start!),
        ),
      ),
      SwitchListTile(
        title: const Text('Repetir todos los días'),
        value: daily,
        onChanged: busy ? null : (value) => setState(() => daily = value),
      ),
      FilledButton(
        onPressed: busy ? null : () => run(save: true),
        child: const Text('Elegir calendario'),
      ),
      if (status != null) Text(status!),
      if (busy) const LinearProgressIndicator(),
      TextButton.icon(
        onPressed: busy ? null : () => run(save: false),
        icon: const Icon(Icons.refresh),
        label: const Text('Consultar tomas de los próximos 7 días'),
      ),
      if (doses?.isEmpty == true)
        const Text('Sin tomas próximas de AuraMind en calendarios visibles.'),
      for (final dose in doses ?? const <Map<Object?, Object?>>[])
        ListTile(
          title: Text(
            (dose['title'] as String).substring(
              DeviceSchedule.medicinePrefix.length,
            ),
          ),
          subtitle: Text(
            '${calendarDate(DateTime.fromMillisecondsSinceEpoch(dose["start"] as int))} · ${dose["calendar"]}',
          ),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => openCalendarEvent(context, dose['id'] as int),
        ),
    ],
  );
}
