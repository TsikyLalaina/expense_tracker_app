import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/expense_provider.dart';
import '../services/plaid_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _clientIdCtrl = TextEditingController();
  final _secretCtrl = TextEditingController();
  bool _busy = false;
  String _status = '';

  @override
  void dispose() {
    _clientIdCtrl.dispose();
    _secretCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveSandboxKeys() async {
    setState(() => _busy = true);
    try {
      await PlaidService.instance.configureSandbox(
        clientId: _clientIdCtrl.text.trim(),
        secret: _secretCtrl.text.trim(),
      );
      setState(() => _status = 'Saved sandbox keys securely.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connectSandbox() async {
    setState(() => _busy = true);
    try {
      final publicToken = await PlaidService.instance.createSandboxPublicToken();
      if (publicToken == null) {
        _showSnack('Failed to create sandbox public token');
        return;
      }
      final access = await PlaidService.instance.exchangePublicToken(publicToken);
      if (access == null) {
        _showSnack('Failed to exchange public token');
        return;
      }
      _showSnack('Bank connected in sandbox');
      setState(() => _status = 'Connected (sandbox)');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importTransactions() async {
    final provider = context.read<ExpenseProvider>();
    setState(() => _busy = true);
    try {
      final added = await PlaidService.instance.connectAndImportSandbox(provider);
      _showSnack('Imported $added transactions');
      setState(() => _status = 'Imported $added');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Plaid Sandbox (Testing Only)', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(
              controller: _clientIdCtrl,
              decoration: const InputDecoration(labelText: 'Sandbox Client ID'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _secretCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Sandbox Secret'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _busy ? null : _saveSandboxKeys,
                    child: const Text('Save Keys Securely'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _busy ? null : _connectSandbox,
                    child: const Text('Connect Bank (Sandbox)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _busy ? null : _importTransactions,
              icon: const Icon(Icons.cloud_download),
              label: const Text('Import Transactions (last 30 days)'),
            ),
            const SizedBox(height: 12),
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            if (_status.isNotEmpty) Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_status, style: const TextStyle(color: Colors.grey)),
            ),
            const SizedBox(height: 24),
            const Text('Compliance & Privacy', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('Sandbox mode only. Do not enter real banking credentials. Tokens are stored securely on-device.'),
          ],
        ),
      ),
    );
  }
}
