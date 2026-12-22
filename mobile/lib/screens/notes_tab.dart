import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

class NotesTab extends StatefulWidget {
  const NotesTab({required this.token, super.key});
  final String token;
  @override
  State<NotesTab> createState() => _NotesTabState();
}

class _NotesTabState extends State<NotesTab>
    with AutomaticKeepAliveClientMixin {
  static const storage = FlutterSecureStorage();
  final input = TextEditingController();
  late final String storageKey;
  List<String>? notes;
  int? editing;
  bool saving = false;
  String? error;
  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    input.addListener(() {
      if (mounted) setState(() {});
    });
    load();
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final payload = widget.token.split('.')[1];
      final subject = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(payload))),
      )['sub'];
      if (subject is! String || subject.isEmpty) throw const FormatException();
      storageKey = 'auramind_notes_$subject';
      final raw = await storage.read(key: storageKey);
      final values = List<String>.from(jsonDecode(raw ?? '[]'));
      if (mounted) setState(() => notes = values);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'No se pudieron leer las notas. Vuelve a abrir Registros.',
        );
      }
    }
  }

  Future<void> save(List<String> next) async {
    setState(() => saving = true);
    try {
      await storage.write(key: storageKey, value: jsonEncode(next));
      if (!mounted) return;
      setState(() {
        error = null;
        notes = next;
        editing = null;
        input.clear();
      });
    } catch (_) {
      if (mounted) {
        setState(() => error = 'No se pudo guardar. Inténtalo de nuevo.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final items = notes;
    if (items == null) {
      return Center(
        child: error == null ? const CircularProgressIndicator() : Text(error!),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Tus notas se guardan solo en este dispositivo.'),
        TextField(
          controller: input,
          enabled: !saving,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(labelText: 'Nota'),
        ),
        if (error != null) Text(error!),
        FilledButton(
          onPressed: saving
              ? null
              : () {
                  final text = input.text.trim();
                  if (text.isEmpty) {
                    setState(() => error = 'Escribe una nota.');
                    return;
                  }
                  final next = [...items];
                  if (editing == null) {
                    next.insert(0, text);
                  } else {
                    next[editing!] = text;
                  }
                  save(next);
                },
          child: Text(editing == null ? 'Guardar nota' : 'Guardar cambios'),
        ),
        if (editing != null)
          TextButton(
            onPressed: saving
                ? null
                : () => setState(() {
                    editing = null;
                    input.clear();
                    error = null;
                  }),
            child: const Text('Cancelar'),
          ),
        for (final (i, note) in items.indexed)
          ListTile(
            title: Text(note),
            onTap: saving || editing != null || input.text.isNotEmpty
                ? null
                : () => setState(() {
                    input.text = note;
                    editing = i;
                  }),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Eliminar nota',
              onPressed: saving || editing != null || input.text.isNotEmpty
                  ? null
                  : () async {
                      if (input.text.isNotEmpty) return;
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('¿Eliminar esta nota?'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('Cancelar'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Eliminar'),
                            ),
                          ],
                        ),
                      );
                      if (mounted && ok == true) {
                        await save([...items]..removeAt(i));
                      }
                    },
            ),
          ),
      ],
    );
  }
}
