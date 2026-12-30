import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../services/whatsapp_request.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class WhatsAppScreen extends StatefulWidget {
  const WhatsAppScreen({super.key, this.request});
  final WhatsAppRequest? request;

  @override
  State<WhatsAppScreen> createState() => _WhatsAppScreenState();
}

class _WhatsAppScreenState extends State<WhatsAppScreen>
    with WidgetsBindingObserver {
  static const channel = MethodChannel('com.auramind.auramind_mobile/whatsapp');
  late final draft = TextEditingController(text: widget.request?.text);
  AudioRecorder? recorder;
  bool recording = false;
  String? clip;
  bool shared = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (recording && !busy && state != AppLifecycleState.resumed) {
      toggleRecording();
    }
  }

  Future<void> toggleRecording() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final mic = recorder ??= AudioRecorder();
      if (recording) {
        final path = await mic.stop();
        recording = false;
        if (path == null || await File(path).length() == 0) {
          throw const FileSystemException();
        }
        clip = path;
        shared = false;
      } else {
        if (!await mic.hasPermission()) {
          error = 'Permite el acceso al micrófono para grabar.';
          return;
        }
        final dir = Directory(
          '${(await getTemporaryDirectory()).path}/whatsapp',
        );
        await dir.create(recursive: true);
        final cutoff = DateTime.now().subtract(const Duration(days: 1));
        await for (final file in dir.list(followLinks: false)) {
          if (file is File && (await file.lastModified()).isBefore(cutoff)) {
            await file.delete().catchError((_) => file);
          }
        }
        if (!mounted ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          return;
        }
        await mic.start(
          const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1),
          path: '${dir.path}/${DateTime.now().microsecondsSinceEpoch}.m4a',
        );
        recording = true;
        if (WidgetsBinding.instance.lifecycleState !=
            AppLifecycleState.resumed) {
          await mic.cancel();
          recording = false;
        }
      }
    } catch (_) {
      await recorder?.dispose();
      recorder = null;
      recording = false;
      error = 'No se pudo grabar. Revisa el micrófono e inténtalo de nuevo.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> discard() async {
    final path = clip;
    if (path != null && !shared) {
      try {
        await File(path).delete();
      } on FileSystemException {
        // Android may already have cleared the cache.
      }
    }
    if (mounted) setState(() => clip = null);
  }

  bool busy = false;
  String? error;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    recorder?.dispose();
    if (clip != null && !shared) File(clip!).delete().ignore();
    draft.dispose();
    super.dispose();
  }

  Future<void> share({required bool audio, bool recorded = false}) async {
    if (busy) return;
    final text = draft.text.trim();
    if (!audio && text.isEmpty) {
      setState(() => error = 'Escribe un mensaje.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final opened = await channel.invokeMethod<bool>(
        recorded
            ? 'recording'
            : audio
            ? 'audio'
            : 'text',
        recorded
            ? {'name': File(clip!).uri.pathSegments.last}
            : audio
            ? null
            : {'text': text},
      );
      if (recorded && opened == true) shared = true;
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() => error = e.message ?? 'No se pudo abrir WhatsApp.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('WhatsApp')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('Elige el chat y confirma el envío en WhatsApp.'),
        if (widget.request?.recipient.isNotEmpty == true)
          Text('Busca el chat de ${widget.request!.recipient} en WhatsApp.'),
        if (widget.request?.audio == true)
          const Text('Graba tu audio o elige un archivo guardado.'),
        const SizedBox(height: 20),
        TextField(
          controller: draft,
          minLines: 3,
          maxLines: 8,
          maxLength: 4096,
          decoration: const InputDecoration(
            labelText: 'Mensaje',
            border: OutlineInputBorder(),
          ),
        ),
        FilledButton.icon(
          onPressed: busy || recording ? null : () => share(audio: false),
          icon: const Icon(Icons.chat_outlined),
          label: const Text('Compartir texto'),
        ),
        const Divider(height: 40),
        const Text(
          'También puedes compartir un audio guardado en tu teléfono. El texto de arriba no se adjuntará.',
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: busy || recording ? null : () => share(audio: true),
          icon: const Icon(Icons.audio_file_outlined),
          label: const Text('Elegir audio'),
        ),
        if (Platform.isAndroid && clip == null)
          FilledButton.icon(
            onPressed: busy ? null : toggleRecording,
            icon: Icon(recording ? Icons.stop : Icons.mic),
            label: Text(recording ? 'Grabando… Detener' : 'Grabar audio'),
          ),
        if (clip != null) ...[
          FilledButton(
            onPressed: busy ? null : () => share(audio: true, recorded: true),
            child: const Text('Compartir grabación'),
          ),
          TextButton(
            onPressed: busy ? null : discard,
            child: Text(shared ? 'Nueva grabación' : 'Descartar'),
          ),
        ],
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
  );
}
