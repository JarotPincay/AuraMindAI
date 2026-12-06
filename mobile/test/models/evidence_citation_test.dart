import 'package:auramind_mobile/models/evidence_citation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses all attribution and page fields from the API', () {
    final citation = EvidenceCitation.fromJson({
      'source_id': 'WHO-2020-STRESS-EN-ADAPT-ES',
      'title': 'Guía de bienestar',
      'url': 'https://example.org/guide',
      'license': 'CC BY-NC-SA 3.0 IGO',
      'section': 'Tool 1: Grounding',
      'pages': '122',
      'pdf_pages': '124',
      'translation_notice': 'Traducción independiente.',
    });

    expect(citation.sourceId, 'WHO-2020-STRESS-EN-ADAPT-ES');
    expect(citation.pages, '122');
    expect(citation.pdfPages, '124');
    expect(citation.translationNotice, 'Traducción independiente.');
  });

  test('rejects a citation with missing required provenance', () {
    expect(
      () => EvidenceCitation.fromJson({'title': 'Sin procedencia'}),
      throwsFormatException,
    );
  });
}
