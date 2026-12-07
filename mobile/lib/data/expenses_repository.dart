import 'api_client.dart';

class ExpenseRecord {
  const ExpenseRecord({
    required this.id,
    required this.amount,
    required this.currency,
    required this.category,
    required this.expenseDate,
    this.description,
  });

  final String id;
  final double amount;
  final String currency;
  final String category;
  final DateTime expenseDate;
  final String? description;

  factory ExpenseRecord.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final rawAmount = json['amount'];
    final currency = json['currency'];
    final category = json['category'];
    final rawDate = json['expense_date'];
    final description = json['description'];
    final parsedAmount = rawAmount is num
        ? rawAmount.toDouble()
        : rawAmount is String
        ? double.tryParse(rawAmount)
        : null;
    if (id is! String ||
        parsedAmount == null ||
        currency is! String ||
        category is! String ||
        rawDate is! String) {
      throw const ApiException('El servidor devolvió un gasto inválido.');
    }
    final parsedDate = DateTime.tryParse(rawDate);
    if (parsedDate == null) {
      throw const ApiException('Fecha de gasto inválida.');
    }
    return ExpenseRecord(
      id: id,
      amount: parsedAmount,
      currency: currency,
      category: category,
      expenseDate: parsedDate,
      description: description is String ? description : null,
    );
  }
}

class ExpensesRepository {
  const ExpensesRepository({required this.api});

  final ApiClient api;

  Future<List<ExpenseRecord>> fetchExpenses({
    required String token,
    String? category,
    int limit = 50,
  }) async {
    final query = <String, String>{
      'limit': '$limit',
      if (category != null && category.isNotEmpty) 'category': category,
    };
    final response = await api.get(
      '/api/v1/expenses',
      token: token,
      query: query,
    );
    final rawList = response['expenses'];
    if (rawList is! List) {
      throw const ApiException('El servidor devolvió gastos inválidos.');
    }
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(ExpenseRecord.fromJson)
        .toList(growable: false);
  }

  Future<ExpenseRecord> createExpense({
    required String token,
    required double amount,
    String currency = 'USD',
    String category = 'general',
    String? description,
  }) async {
    if (amount <= 0) {
      throw const FormatException('El monto debe ser mayor a cero.');
    }
    final response = await api.post('/api/v1/expenses', {
      'amount': amount.toStringAsFixed(2),
      'currency': currency.toUpperCase(),
      'category': category,
      if (description != null && description.trim().isNotEmpty)
        'description': description.trim(),
    }, token: token);
    return ExpenseRecord.fromJson(response);
  }
}
