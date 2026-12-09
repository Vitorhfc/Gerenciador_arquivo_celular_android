import 'package:flutter/material.dart';

import '../models/file_item.dart';
import '../utils/format.dart';
import 'rules_service.dart';
import 'storage_service.dart';

Future<OpResult> performDelete(List<FileItem> items) {
  return rulesService.useTrash
      ? StorageService.moveToTrash(items)
      : StorageService.deleteForever(items);
}

/// Pede confirmação e apaga (ou manda pra lixeira, conforme a configuração).
/// Devolve true se a operação foi executada.
Future<bool> confirmAndDelete(BuildContext context, List<FileItem> items) async {
  if (items.isEmpty) return false;
  final toTrash = rulesService.useTrash;
  final total = items.fold<int>(0, (s, i) => s + i.size);

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(toTrash ? 'Mover para a lixeira?' : 'Apagar definitivamente?'),
      content: Text(
        '${items.length} item(ns) • ${formatBytes(total)}\n\n'
        '${toTrash ? 'Dá para restaurar em até ${StorageService.trashRetentionDays} dias.' : 'Essa ação não pode ser desfeita.'}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(toTrash ? 'Mover' : 'Apagar'),
        ),
      ],
    ),
  );
  if (ok != true) return false;

  final res = await performDelete(items);
  if (context.mounted) {
    final msg = res.failed == 0
        ? '${res.ok} item(ns) removido(s) • ${formatBytes(res.bytes)} liberados'
        : '${res.ok} removido(s), ${res.failed} falharam';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
  return true;
}
