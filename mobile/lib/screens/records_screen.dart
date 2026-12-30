import 'dart:async';

import 'notes_tab.dart';
import 'medicines_tab.dart';

import 'package:material_ui/material_ui.dart';

import '../data/api_client.dart';
import '../data/expenses_repository.dart';
import '../data/vitals_repository.dart';

class RecordDraft {
  const RecordDraft(this.type, this.value);
  final String type;
  final String value;
  static RecordDraft? parse(String text) {
    final match = RegExp(
      r'^(?:guarda|registra|anota)\s+(?:(?:mi|un|la)\s+)?(peso|glucosa|presión(?: arterial)?|presion(?: arterial)?|temperatura|frecuencia cardíaca|gasto)\s*(?:de|:|es)?\s*(\$?)(\d+(?:[.,/]\d+)?)(?:\s*(kg|mg/dl|mmhg|bpm|°c|usd|dólares))?[.]?$',
      caseSensitive: false,
    ).firstMatch(text.trim());
    if (match == null) return null;
    final type = switch (match[1]!.toLowerCase()) {
      'peso' => 'weight',
      'glucosa' => 'glucose',
      'temperatura' => 'temperature',
      'frecuencia cardíaca' => 'heart_rate',
      'gasto' => 'expense',
      _ => 'blood_pressure',
    };
    const units = {
      'weight': 'kg',
      'glucose': 'mg/dl',
      'temperature': '°c',
      'heart_rate': 'bpm',
      'blood_pressure': 'mmhg',
      'expense': 'usd',
    };
    final unit = match[4]?.toLowerCase();
    if (match[2] == '\$' && type != 'expense') return null;
    if (unit != null &&
        unit != units[type] &&
        !(type == 'expense' && unit == 'dólares')) {
      return null;
    }
    return RecordDraft(type, match[3]!);
  }
}

class RecordsScreen extends StatefulWidget {
  const RecordsScreen({
    this.openMedicines = false,
    this.draft,
    required this.token,
    required this.vitalsRepository,
    required this.expensesRepository,
    required this.onSessionExpired,
    super.key,
  });

  final RecordDraft? draft;
  final bool openMedicines;
  final String token;
  final VitalsRepository vitalsRepository;
  final ExpensesRepository expensesRepository;
  final VoidCallback onSessionExpired;

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  static const _vitalTypes = <String, ({String label, String unit})>{
    'blood_pressure': (label: 'Presión arterial', unit: 'mmHg'),
    'glucose': (label: 'Glucosa', unit: 'mg/dL'),
    'heart_rate': (label: 'Frecuencia cardíaca', unit: 'bpm'),
    'weight': (label: 'Peso', unit: 'kg'),
    'temperature': (label: 'Temperatura', unit: '°C'),
    'symptom': (label: 'Síntoma', unit: 'texto'),
  };

  static const _expenseCategories = [
    'alimentos',
    'transporte',
    'salud',
    'ocio',
    'vivienda',
    'servicios',
    'general',
  ];

  List<VitalRecord> _vitals = const [];
  List<ExpenseRecord> _expenses = const [];
  bool _isLoading = true;
  bool _isSaving = false;
  String? _error;

  String _selectedVitalType = 'blood_pressure';
  final _vitalValueController = TextEditingController();
  final _vitalNotesController = TextEditingController();

  String _selectedCategory = 'alimentos';
  final _expenseAmountController = TextEditingController();
  final _expenseDescController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    if (draft != null) {
      if (draft.type == 'expense') {
        _expenseAmountController.text = draft.value;
        _selectedCategory = 'general';
      } else {
        _selectedVitalType = draft.type;
        _vitalValueController.text = draft.value;
      }
    }
    unawaited(_loadAll());
  }

  @override
  void dispose() {
    _vitalValueController.dispose();
    _vitalNotesController.dispose();
    _expenseAmountController.dispose();
    _expenseDescController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await Future.wait([
        widget.vitalsRepository.fetchVitals(token: widget.token).then((rows) {
          if (mounted) setState(() => _vitals = rows);
        }),
        widget.expensesRepository.fetchExpenses(token: widget.token).then((
          rows,
        ) {
          if (mounted) setState(() => _expenses = rows);
        }),
      ]);
      if (mounted) setState(() => _isLoading = false);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.isUnauthorized) {
        widget.onSessionExpired();
        return;
      }
      setState(() {
        _error = error.message;
        _isLoading = false;
      });
    }
  }

  Future<void> _saveVital() async {
    final meta = _vitalTypes[_selectedVitalType]!;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final created = await widget.vitalsRepository.createVital(
        token: widget.token,
        type: _selectedVitalType,
        value: _vitalValueController.text,
        unit: meta.unit,
        notes: _vitalNotesController.text,
      );
      if (!mounted) return;
      setState(() {
        _vitals = [created, ..._vitals];
        _vitalValueController.clear();
        _vitalNotesController.clear();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Signo vital guardado.')));
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.isUnauthorized) {
        widget.onSessionExpired();
        return;
      }
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _saveExpense() async {
    final amount = double.tryParse(
      _expenseAmountController.text.trim().replaceAll(',', '.'),
    );
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Ingresa un monto válido mayor a cero.');
      return;
    }
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final created = await widget.expensesRepository.createExpense(
        token: widget.token,
        amount: amount,
        category: _selectedCategory,
        description: _expenseDescController.text,
      );
      if (!mounted) return;
      setState(() {
        _expenses = [created, ..._expenses];
        _expenseAmountController.clear();
        _expenseDescController.clear();
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Gasto guardado.')));
      });
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.isUnauthorized) {
        widget.onSessionExpired();
        return;
      }
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      initialIndex: widget.openMedicines
          ? 3
          : widget.draft?.type == 'expense'
          ? 1
          : 0,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Registros'),
          actions: [
            IconButton(
              tooltip: 'Actualizar',
              onPressed: _isLoading || _isSaving ? null : _loadAll,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
          bottom: const TabBar(
            labelPadding: EdgeInsets.symmetric(horizontal: 2),
            tabs: [
              Tab(icon: Icon(Icons.favorite_outline_rounded), text: 'Salud'),
              Tab(
                icon: Icon(Icons.account_balance_wallet_outlined),
                text: 'Gastos',
              ),
              Tab(icon: Icon(Icons.notes), text: 'Notas'),
              Tab(icon: Icon(Icons.medication_outlined), text: 'Medicinas'),
            ],
          ),
        ),
        body: Column(
          children: [
            if (_isLoading) const LinearProgressIndicator(),
            if (_error != null)
              Container(
                width: double.infinity,
                color: Theme.of(context).colorScheme.errorContainer,
                padding: const EdgeInsets.all(12),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildVitalsTab(),
                  _buildExpensesTab(),
                  NotesTab(token: widget.token),
                  const MedicinesTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVitalsTab() {
    final unit = _vitalTypes[_selectedVitalType]!.unit;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<String>(
          initialValue: _selectedVitalType,
          decoration: const InputDecoration(labelText: 'Tipo de registro'),
          items: _vitalTypes.entries
              .map(
                (entry) => DropdownMenuItem(
                  value: entry.key,
                  child: Text(entry.value.label),
                ),
              )
              .toList(),
          onChanged: (value) {
            if (value != null) setState(() => _selectedVitalType = value);
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _vitalValueController,
          decoration: InputDecoration(
            labelText: 'Valor ($unit)',
            hintText: _selectedVitalType == 'blood_pressure' ? '120/80' : null,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _vitalNotesController,
          decoration: const InputDecoration(labelText: 'Notas (opcional)'),
        ),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: _isLoading || _isSaving ? null : _saveVital,
          child: const Text('Guardar signo vital'),
        ),
        const SizedBox(height: 20),
        if (_vitals.isEmpty)
          const Text('Sin signos vitales registrados aún.')
        else
          ..._vitals.map(
            (v) => Card(
              child: ListTile(
                title: Text(
                  '${_vitalTypes[v.type]?.label ?? v.type}: ${v.value} ${v.unit}',
                ),
                subtitle: Text(v.notes ?? v.recordedAt.toLocal().toString()),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildExpensesTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<String>(
          initialValue: _selectedCategory,
          decoration: const InputDecoration(labelText: 'Categoría'),
          items: _expenseCategories
              .map((cat) => DropdownMenuItem(value: cat, child: Text(cat)))
              .toList(),
          onChanged: (value) {
            if (value != null) setState(() => _selectedCategory = value);
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _expenseAmountController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Monto (USD)'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _expenseDescController,
          decoration: const InputDecoration(
            labelText: 'Descripción (opcional)',
          ),
        ),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: _isLoading || _isSaving ? null : _saveExpense,
          child: const Text('Guardar gasto'),
        ),
        const SizedBox(height: 20),
        if (_expenses.isEmpty)
          const Text('Sin gastos registrados aún.')
        else
          ..._expenses.map(
            (e) => Card(
              child: ListTile(
                title: Text(
                  '${e.currency} ${e.amount.toStringAsFixed(2)} · ${e.category}',
                ),
                subtitle: Text(
                  e.description ??
                      e.expenseDate.toIso8601String().split('T').first,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
