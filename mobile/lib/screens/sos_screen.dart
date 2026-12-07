import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/native_sos.dart';

class SosScreen extends StatefulWidget {
  const SosScreen({
    this.sosService,
    this.storage,
    this.countdownSeconds = 10,
    super.key,
  });

  final INativeSosService? sosService;
  final SosStorage? storage;
  final int countdownSeconds;

  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> {
  late final INativeSosService _sos;
  late final SosStorage _storage;
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();

  List<SosContact> _contacts = const [];
  Timer? _countdownTimer;
  int? _remainingSeconds;
  bool _isDispatching = false;
  bool _isLoading = true;
  SosDispatchResult? _lastResult;
  String? _error;

  @override
  void initState() {
    super.initState();
    _storage = widget.storage ?? SecureSosStorage();
    _sos = widget.sosService ?? NativeSosService(storage: _storage);
    unawaited(_loadContacts());
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _loadContacts() async {
    final loaded = await _storage.readContacts();
    if (!mounted) return;
    setState(() {
      _contacts = loaded;
      _isLoading = false;
    });
  }

  Future<void> _addContact() async {
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    if (name.isEmpty || phone.isEmpty) {
      setState(() => _error = 'Ingresa nombre y teléfono del contacto.');
      return;
    }
    final updated = [..._contacts, SosContact(name: name, phone: phone)];
    await _storage.saveContacts(updated);
    if (!mounted) return;
    setState(() {
      _contacts = updated;
      _nameController.clear();
      _phoneController.clear();
      _error = null;
    });
  }

  Future<void> _removeContact(int index) async {
    final updated = List<SosContact>.of(_contacts)..removeAt(index);
    await _storage.saveContacts(updated);
    if (!mounted) return;
    setState(() => _contacts = updated);
  }

  void _startCountdown() {
    if (_isDispatching || _remainingSeconds != null) return;
    if (_contacts.isEmpty) {
      setState(
        () => _error =
            'Agrega un contacto para enviar SMS o usa la llamada directa al ECU 911.',
      );
      return;
    }

    setState(() {
      _remainingSeconds = widget.countdownSeconds;
      _lastResult = null;
      _error = null;
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final current = _remainingSeconds;
      if (current == null || current <= 1) {
        timer.cancel();
        unawaited(_executeSos());
      } else if (mounted) {
        setState(() => _remainingSeconds = current - 1);
      }
    });
  }

  void _cancelCountdown() {
    _countdownTimer?.cancel();
    setState(() => _remainingSeconds = null);
  }

  Future<void> _executeSos() async {
    _countdownTimer?.cancel();
    if (_isDispatching) return;
    setState(() {
      _remainingSeconds = null;
      _isDispatching = true;
      _error = null;
    });
    final result = await _sos.triggerEmergencyAlert(
      contacts: _contacts.map((c) => c.phone).toList(growable: false),
      userMessage: 'ALERTA SOS AuraMind: Necesito ayuda urgente.',
    );
    if (!mounted) return;
    setState(() {
      _isDispatching = false;
      _lastResult = result;
      _error = result.error;
    });
  }

  Future<void> _call911() async {
    final launched = await _sos.callEmergencyLine(number: '911');
    if (!launched && mounted) {
      setState(
        () => _error = 'No se pudo abrir el marcador telefónico para el 911.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final countdown = _remainingSeconds;

    return Scaffold(
      appBar: AppBar(title: const Text('Emergencia SOS (Offline)')),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.errorContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Text(
                      'Este módulo funciona sin internet, sin servidor y sin IA. '
                      'Prepara un SMS nativo con tu ubicación GPS o abre la llamada al ECU 911.',
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (countdown != null) ...[
                    Card(
                      color: colors.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            Text(
                              'Enviando alerta en $countdown s',
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(
                                    color: colors.onErrorContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                OutlinedButton(
                                  onPressed: _cancelCountdown,
                                  child: const Text('Cancelar'),
                                ),
                                const SizedBox(width: 12),
                                FilledButton(
                                  onPressed: _executeSos,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: colors.error,
                                  ),
                                  child: const Text('Enviar ahora'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ] else ...[
                    FilledButton.icon(
                      onPressed: _isDispatching ? null : _startCountdown,
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.error,
                        foregroundColor: colors.onError,
                        padding: const EdgeInsets.symmetric(vertical: 18),
                      ),
                      icon: const Icon(Icons.sos_rounded, size: 28),
                      label: Text(
                        _isDispatching
                            ? 'Preparando alerta…'
                            : 'Activar alerta SOS',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _call911,
                    icon: const Icon(Icons.phone_in_talk_rounded),
                    label: const Text('Llamar al ECU 911'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: colors.error)),
                  ],
                  if (_lastResult != null && _lastResult!.smsLaunched) ...[
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          _lastResult!.locationIncluded
                              ? 'Mensajería abierta con enlace de ubicación GPS.'
                              : 'Mensajería abierta sin coordenadas GPS disponibles.',
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(
                    'Contactos locales de emergencia',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  if (_contacts.isEmpty)
                    const Text('Aún no hay contactos guardados en este teléfono.')
                  else
                    ...List.generate(_contacts.length, (index) {
                      final contact = _contacts[index];
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.contact_phone_outlined),
                          title: Text(contact.name),
                          subtitle: Text(contact.phone),
                          trailing: IconButton(
                            tooltip: 'Quitar contacto',
                            onPressed: () => _removeContact(index),
                            icon: const Icon(Icons.delete_outline_rounded),
                          ),
                        ),
                      );
                    }),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'Nombre del contacto',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _phoneController,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Teléfono (ej. +593991234567)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    onPressed: _addContact,
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Guardar contacto local'),
                  ),
                ],
              ),
      ),
    );
  }
}
