import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/rules_service.dart';
import '../services/storage_service.dart';
import 'home_screen.dart';

/// Garante a permissão "Acesso a todos os arquivos" antes de mostrar o app.
class PermissionGate extends StatefulWidget {
  const PermissionGate({super.key});

  @override
  State<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends State<PermissionGate>
    with WidgetsBindingObserver {
  bool? _granted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // volta da tela de configurações do Android
    if (state == AppLifecycleState.resumed && _granted != true) _check();
  }

  Future<void> _check() async {
    final ok = await Permission.manageExternalStorage.isGranted;
    if (ok) {
      await rulesService.load();
      StorageService.purgeTrash(); // sem await de propósito
    }
    if (mounted) setState(() => _granted = ok);
  }

  Future<void> _ask() async {
    await Permission.manageExternalStorage.request();
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    if (_granted == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_granted == true) return const HomeScreen();

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.folder_open,
                  size: 72, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 24),
              Text('Acesso aos arquivos',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 12),
              const Text(
                'Para listar, abrir e limpar seus arquivos, o app precisa da '
                'permissão "Acesso a todos os arquivos". Vou abrir a tela de '
                'configurações do Android: ative a chave para este app e volte.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _ask,
                icon: const Icon(Icons.lock_open),
                label: const Text('Conceder permissão'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
