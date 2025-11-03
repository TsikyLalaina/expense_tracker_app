import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../models/expense.dart';
import '../providers/expense_provider.dart';

class PlaidService {
  PlaidService._();
  static final PlaidService instance = PlaidService._();

  static const _baseUrl = 'https://sandbox.plaid.com';

  final _storage = const FlutterSecureStorage();

  // WARNING: For sandbox/dev only. Do not ship real keys in client apps.
  String? _clientId; // e.g., 'sandbox-CLIENT_ID'
  String? _secret; // e.g., 'sandbox-SECRET'

  Future<void> configureSandbox({
    required String clientId,
    required String secret,
  }) async {
    _clientId = clientId;
    _secret = secret;
    await _storage.write(key: 'plaid_client_id', value: clientId);
    await _storage.write(key: 'plaid_secret', value: secret);
  }

  Future<void> loadConfigFromSecureStorage() async {
    _clientId ??= await _storage.read(key: 'plaid_client_id');
    _secret ??= await _storage.read(key: 'plaid_secret');
  }

  Future<String?> _getAccessToken() => _storage.read(key: 'plaid_access_token');
  Future<void> _setAccessToken(String token) =>
      _storage.write(key: 'plaid_access_token', value: token);

  // Sandbox: create a public_token without UI using sandbox/public_token/create
  Future<String?> createSandboxPublicToken({
    String institutionId = 'ins_3',
  }) async {
    await loadConfigFromSecureStorage();
    if (_clientId == null || _secret == null) return null;
    final body = {
      'client_id': _clientId,
      'secret': _secret,
      'institution_id': institutionId,
      'initial_products': ['transactions'],
      'options': {'webhook': 'https://webhook.example.com'},
    };
    final resp = await _post('sandbox/public_token/create', body);
    if (resp == null) return null;
    return resp['public_token'] as String?;
  }

  // Exchange public_token for access_token
  Future<String?> exchangePublicToken(String publicToken) async {
    await loadConfigFromSecureStorage();
    if (_clientId == null || _secret == null) return null;
    final body = {
      'client_id': _clientId,
      'secret': _secret,
      'public_token': publicToken,
    };
    final resp = await _post('item/public_token/exchange', body);
    final accessToken = resp?['access_token'] as String?;
    if (accessToken != null) {
      await _setAccessToken(accessToken);
    }
    return accessToken;
  }

  // Fetch transactions for a date range
  Future<List<Map<String, dynamic>>> fetchTransactions({
    required DateTime start,
    required DateTime end,
    int count = 100,
    int offset = 0,
  }) async {
    final token = await _getAccessToken();
    if (token == null) return [];
    final body = {
      'client_id': _clientId,
      'secret': _secret,
      'access_token': token,
      'start_date': _fmtDate(start),
      'end_date': _fmtDate(end),
      'options': {'count': count, 'offset': offset},
    };
    final resp = await _post('transactions/get', body);
    if (resp == null) return [];
    final txns =
        (resp['transactions'] as List?)?.cast<Map<String, dynamic>>() ??
        const [];
    return txns;
  }

  // Integrate Plaid transactions into local provider (dedupe by transaction_id)
  Future<int> importToProvider(
    ExpenseProvider provider,
    List<Map<String, dynamic>> transactions,
  ) async {
    int added = 0;
    // Build a set of existing IDs for faster dedupe
    final existingIds = provider.expenses.map((e) => e.id).toSet();
    for (final t in transactions) {
      final id =
          (t['transaction_id'] ?? t['payment_meta']?['reference_number'] ?? '')
              as String;
      if (id.isEmpty || existingIds.contains(id)) continue;
      final amountNum = (t['amount'] as num?)?.toDouble();
      final isoDate = (t['date'] as String?) ?? '';
      DateTime? date;
      try {
        if (isoDate.isNotEmpty) date = DateTime.parse(isoDate);
      } catch (_) {}
      final merchant = (t['merchant_name'] ?? t['name'] ?? '') as String;
      final categories = (t['category'] as List?)?.cast<String>() ?? const [];
      final category = _mapPlaidCategory(categories, merchant);
      final notes = 'Plaid:$id ${merchant.isNotEmpty ? '• $merchant' : ''}';
      if (amountNum == null || date == null) continue;
      final expense = Expense(
        id: id,
        amount: amountNum.abs(),
        category: category,
        date: date,
        notes: notes,
      );
      await provider.addExpense(expense);
      existingIds.add(id);
      added++;
    }
    return added;
  }

  // Convenience: end-to-end sandbox connect and import last 30 days
  Future<int> connectAndImportSandbox(ExpenseProvider provider) async {
    final publicToken = await createSandboxPublicToken();
    if (publicToken == null) return 0;
    final access = await exchangePublicToken(publicToken);
    if (access == null) return 0;
    final now = DateTime.now();
    final start = now.subtract(const Duration(days: 30));
    final txns = await fetchTransactions(start: start, end: now);
    return importToProvider(provider, txns);
  }

  // Basic retry + rate limit handling
  Future<Map<String, dynamic>?> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    const maxRetries = 3;
    int attempt = 0;
    while (true) {
      attempt++;
      try {
        final resp = await http
            .post(
              Uri.parse('$_baseUrl/$path'),
              headers: _headers(),
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 40));
        if (resp.statusCode == 200) {
          return jsonDecode(resp.body) as Map<String, dynamic>;
        }
        if (kDebugMode) {
          debugPrint('[PlaidService] POST $path code=${resp.statusCode} body=${resp.body}');
        }
        if (_isRateLimited(resp.statusCode)) {
          final backoff = Duration(milliseconds: 400 * attempt);
          await Future.delayed(backoff);
          if (attempt < maxRetries) continue;
        }
        return null;
      } on TimeoutException {
        if (kDebugMode) {
          debugPrint('[PlaidService] Timeout POST $path attempt=$attempt');
        }
        if (attempt >= maxRetries) return null;
        await Future.delayed(Duration(milliseconds: 300 * attempt));
      } on IOException {
        if (kDebugMode) {
          debugPrint('[PlaidService] IO error POST $path attempt=$attempt');
        }
        if (attempt >= maxRetries) return null;
        await Future.delayed(Duration(milliseconds: 300 * attempt));
      } on FormatException {
        if (kDebugMode) {
          debugPrint('[PlaidService] Decode error POST $path');
        }
        return null;
      }
    }
  }

  Map<String, String> _headers() => {
    HttpHeaders.contentTypeHeader: 'application/json',
    'Plaid-Version': '2020-09-14',
  };

  bool _isRateLimited(int code) =>
      code == 429 || code == 408 || code == 503 || code == 504;

  String _fmtDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _mapPlaidCategory(List<String> plaidCats, String merchant) {
    final t = merchant.toLowerCase();
    if (t.contains('starbucks') || plaidCats.contains('Coffee Shop')) {
      return 'Coffee';
    }
    if (plaidCats.any(
      (c) =>
          c.toLowerCase().contains('food') ||
          c.toLowerCase().contains('restaurant'),
    )) {
      return 'Food';
    }
    if (plaidCats.any(
      (c) =>
          c.toLowerCase().contains('transport') ||
          c.toLowerCase().contains('ride'),
    )) {
      return 'Transport';
    }
    if (plaidCats.any(
      (c) =>
          c.toLowerCase().contains('shopping') ||
          c.toLowerCase().contains('retail'),
    )) {
      return 'Shopping';
    }
    if (plaidCats.any(
      (c) =>
          c.toLowerCase().contains('utility') ||
          c.toLowerCase().contains('service'),
    )) {
      return 'Bills';
    }
    if (plaidCats.any((c) => c.toLowerCase().contains('health'))) {
      return 'Health';
    }
    if (plaidCats.any((c) => c.toLowerCase().contains('entertainment'))) {
      return 'Entertainment';
    }
    return 'Misc';
  }
}
