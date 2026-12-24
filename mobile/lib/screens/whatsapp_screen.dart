import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class WhatsAppScreen extends StatefulWidget {
  const WhatsAppScreen({super.key});

  @override
  State<WhatsAppScreen> createState() => _WhatsAppScreenState();
}

class _WhatsAppScreenState extends State<WhatsAppScreen> {
  static const channel = MethodChannel('com.auramind.auramind_mobile/whatsapp');
  final draft = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    draft.dispose();
    super.dispose();
  }

  Future<void> share({required bool audio}) async {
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
      await channel.invokeMethod<bool>(
        audio ? 'audio' : 'text',
        audio ? null : {'text': text},
      );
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
        const Text(
          'Elige el contacto y confirma el envío en WhatsApp. Este mensaje no se envía al asistente.',
        ),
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
          onPressed: busy ? null : () => share(audio: false),
          icon: const Icon(Icons.chat_outlined),
          label: const Text('Compartir texto'),
        ),
        const Divider(height: 40),
        const Text(
          'También puedes compartir un audio guardado en tu teléfono. El texto de arriba no se adjuntará.',
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: busy ? null : () => share(audio: true),
          icon: const Icon(Icons.audio_file_outlined),
          label: const Text('Elegir audio'),
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
  );
}
