class EvidenceCitation {
  const EvidenceCitation({
    required this.sourceId,
    required this.title,
    required this.url,
    required this.license,
    required this.section,
    required this.pages,
    required this.pdfPages,
    required this.translationNotice,
  });

  final String sourceId;
  final String title;
  final String url;
  final String license;
  final String section;
  final String pages;
  final String pdfPages;
  final String translationNotice;

  factory EvidenceCitation.fromJson(Map<String, dynamic> json) {
    return EvidenceCitation(
      sourceId: _requiredString(json, 'source_id'),
      title: _requiredString(json, 'title'),
      url: _requiredString(json, 'url'),
      license: _requiredString(json, 'license'),
      section: _requiredString(json, 'section'),
      pages: _requiredString(json, 'pages'),
      pdfPages: _requiredString(json, 'pdf_pages'),
      translationNotice: _requiredString(json, 'translation_notice'),
    );
  }

  static String _requiredString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String || value.isEmpty) {
      throw FormatException('Falta el campo de cita "$key".');
    }
    return value;
  }
}
