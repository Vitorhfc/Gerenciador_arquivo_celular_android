import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../services/storage_service.dart';
import '../utils/format.dart';
import '../utils/paths.dart';

class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  List<TrashEntry>? _entries;

  @override
  void initState() {
    super.initState();
    fsChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    fsChanged.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final list = await StorageService.listTrash();
    if (mounted) setState(() => _entries = list);
  }

  void _snack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _restore(TrashEntry e) async {
    final ok = await StorageService.restore(e);
    if (mounted) _snack(ok ? 'Restaurado.' : 'Não foi possível restaurar.');
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apagar')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _deleteOne(TrashEntry e) async {
    if (await _confirm('Apagar de vez?', e.name)) {
      await StorageService.deleteTrashEntry(e);
    }
  }

  Future<void> _empty() async {
    if (await _confirm('Esvaziar lixeira?', 'Tudo será apagado definitivamente.')) {
      await StorageService.emptyTrash();
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lixeira'),
        actions: [
          if (entries != null && entries.isNotEmpty)
            IconButton(
              tooltip: 'Esvaziar',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _empty,
            ),
        ],
      ),
      body: entries == null
          ? const Center(child: CircularProgressIndicator())
          : entries.isEmpty
              ? const Center(child: Text('Lixeira vazia'))
              : ListView.builder(
                  itemCount: entries.length,
                  itemBuilder: (_, i) {
                    final e = entries[i];
                    return ListTile(
                      leading: Icon(e.isDir ? Icons.folder : Icons.insert_drive_file_outlined),
                      title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        '${prettyPath(p.dirname(e.originalPath))}\n'
                        '${formatBytes(e.size)} • some em ${e.daysLeft} dia(s)',
                      ),
                      isThreeLine: true,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Restaurar',
                            icon: const Icon(Icons.restore),
                            onPressed: () => _restore(e),
                          ),
                          IconButton(
                            tooltip: 'Apagar de vez',
                            icon: const Icon(Icons.delete_forever_outlined),
                            onPressed: () => _deleteOne(e),
                          ),
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}
