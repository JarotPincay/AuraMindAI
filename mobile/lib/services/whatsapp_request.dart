class WhatsAppRequest {
  const WhatsAppRequest(this.recipient, this.text, this.audio);

  final String recipient;
  final String text;
  final bool audio;

  static final _command = RegExp(
    r'^[¿¡\s]*(?:victoria[,\s]+)?(?:por favor[,\s]+)?'
    r'(?:(?:me )?(?:puedes|podr[ií]as) )?'
    r'(?:env[ií]a|manda|comparte|graba|abre|escribe)(?:r|le|me)?\s+'
    r'(?:(?:un[ao]?|el|la) )?(?:(mensaje de voz|nota de voz|audio|mensaje|texto) )?'
    r'(?:(?:por|en|de) )?whats\s*app\b(?:\s+a\s+(.+?))?'
    r'(?:(?:\s*[:,]\s*|\s+(?:diciendo(?: que)?|que diga|con el mensaje)\s+)(.+))?[.!?]*$',
    caseSensitive: false,
  );

  static WhatsAppRequest? parse(String input) {
    final match = _command.firstMatch(
      input.trim().replaceFirstMapped(
        RegExp(r'\s+(a .+?) (?:por|en) whats\s*app\b', caseSensitive: false),
        (m) => ' por WhatsApp ${m[1]}',
      ),
    );
    if (match == null) return null;
    final type = match[1]?.toLowerCase();
    final audio = type == 'audio' || type?.endsWith('voz') == true;
    return WhatsAppRequest(match[2] ?? '', match[3] ?? '', audio);
  }
}
