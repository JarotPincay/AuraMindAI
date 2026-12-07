import 'package:auramind_mobile/core/native_sos.dart';
import 'package:auramind_mobile/screens/sos_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _InMemorySosStorage implements SosStorage {
  List<SosContact> contacts = [];
  SosLocation? lastLocation;

  @override
  Future<List<SosContact>> readContacts() async => contacts;

  @override
  Future<void> saveContacts(List<SosContact> updated) async {
    contacts = List.of(updated);
  }

  @override
  Future<SosLocation?> readLastLocation() async => lastLocation;

  @override
  Future<void> saveLastLocation(SosLocation location) async {
    lastLocation = location;
  }
}

class _FakeSosService implements INativeSosService {
  int alertCalls = 0;
  int emergencyCalls = 0;

  @override
  Future<bool> callEmergencyLine({String number = '911'}) async {
    emergencyCalls++;
    return true;
  }

  @override
  Future<SosLocation?> resolveLocation({
    Duration timeout = const Duration(seconds: 4),
  }) async => null;

  @override
  Future<SosDispatchResult> triggerEmergencyAlert({
    required List<String> contacts,
    required String userMessage,
  }) async {
    alertCalls++;
    return const SosDispatchResult(smsLaunched: true, locationIncluded: true);
  }
}

void main() {
  testWidgets('allows saving local contact, canceling countdown, and sending SOS', (
    tester,
  ) async {
    final storage = _InMemorySosStorage();
    final service = _FakeSosService();

    await tester.pumpWidget(
      MaterialApp(
        home: SosScreen(
          sosService: service,
          storage: storage,
          countdownSeconds: 10,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'Mamá');
    await tester.enterText(find.byType(TextField).at(1), '+593991234567');
    await tester.ensureVisible(find.text('Guardar contacto local'));
    await tester.tap(find.text('Guardar contacto local'));
    await tester.pumpAndSettle();

    expect(find.text('Mamá'), findsOneWidget);
    expect(storage.contacts.length, 1);

    await tester.ensureVisible(find.text('Activar alerta SOS'));
    await tester.tap(find.text('Activar alerta SOS'));
    await tester.pump();
    expect(find.text('Enviando alerta en 10 s'), findsOneWidget);

    await tester.tap(find.text('Cancelar'));
    await tester.pump();
    expect(service.alertCalls, 0);

    await tester.tap(find.text('Activar alerta SOS'));
    await tester.pump();
    await tester.tap(find.text('Enviar ahora'));
    await tester.pumpAndSettle();

    expect(service.alertCalls, 1);
    expect(
      find.text('Mensajería abierta con enlace de ubicación GPS.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Llamar al ECU 911'));
    await tester.pump();
    expect(service.emergencyCalls, 1);
  });
}
