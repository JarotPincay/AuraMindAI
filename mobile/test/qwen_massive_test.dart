import 'package:flutter_test/flutter_test.dart';
import 'package:auramind_mobile/services/massive_spanish.dart';
import 'package:auramind_mobile/data/notes_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(MassiveSpanish.load);

  test('classify returns null for empty string', () {
    expect(MassiveSpanish.classify(''), isNull);
  });

  test('classify returns null for string longer than 300 chars', () {
    final longString = List.filled(301, 'a').join();
    expect(MassiveSpanish.classify(longString), isNull);
  });

  test('classify returns null for single punctuation', () {
    expect(MassiveSpanish.classify('!'), isNull);
  });

  test('command returns input for negation "no"', () {
    const request = 'No me levantes a las seis';
    expect(MassiveSpanish.command(request), request);
  });

  test(
    'command transforms "Levántame a las seis" to "Pon una alarma a las seis"',
    () {
      expect(
        MassiveSpanish.command('Levántame a las seis'),
        'Pon una alarma a las seis',
      );
    },
  );

  test('parse returns content without prefix for Victoria note', () {
    expect(
      NotesRepository.parse(
        MassiveSpanish.command('Victoria, agrega que hoy corrí 12km de trote'),
      ),
      'hoy corrí 12km de trote',
    );
  });

  test('parse returns null for negation "no"', () {
    expect(NotesRepository.parse('No anotes que hoy corrí 12km'), isNull);
  });
}
