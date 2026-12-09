import 'package:flutter/material.dart';

import '../models/file_item.dart';
import '../services/file_actions.dart';
import '../services/rules_service.dart';
import '../utils/format.dart';
import '../utils/paths.dart';

/// Prévia do que as regras apagariam. Tudo vem marcado; desmarque o que quiser manter.
class CleanupPreviewScreen extends StatefulWidget {
  const CleanupPreviewScreen({super.key, required this.results});

  final List<RuleResult> results;

  @override
  State<CleanupPreviewScreen> createState() => _CleanupPreviewScreenState();
}

class _CleanupPreviewScreenState extends State<CleanupPreviewScreen> {
  late final List<Object> _rows = [
    for (final r in widget.results)
      if (r.files.isNotEmpty) ...[r, ...r.files],
  ];
  late final List<FileItem> _all = [
    for (final r in widget.results) ...r.files,
  ];
  late final Set<String> _selected = _all.map((f) => f.path).toSet();

  List<FileItem> get _chosen =>
      _all.where((f) => _selected.contains(f.path)).toList();

  Future<void> _apply() async {
    final done = await confirmAndDelete(context, _chosen);
    if (done && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    final bytes = chosen.fold<int>(0, (s, f) => s + f.size);

    return Scaffold(
      appBar: AppBar(title: const Text('Prévia da limpeza')),
      body: ListView.builder(
        itemCount: _rows.length,
        itemBuilder: (_, i) {
          final row = _rows[i];
          if (row is RuleResult) {
            final allOn = row.files.every((f) => _selected.contains(f.path));
            return Container(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: ListTile(
                title: Text(row.rule.name),
                subtitle: Text('${row.files.length} arquivo(s) • ${formatBytes(row.bytes)}'),
                trailing: TextButton(
                  onPressed: () => setState(() {
                    for (final f in row.files) {
                      if (allOn) {
                        _selected.remove(f.path);
                      } else {
                        _selected.add(f.path);
                      }
                    }
                  }),
                  child: Text(allOn ? 'Desmarcar' : 'Marcar'),
                ),
              ),
            );
          }
          final f = row as FileItem;
          return CheckboxListTile(
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: _selected.contains(f.path),
            onChanged: (v) => setState(() {
              if (v == true) {
                _selected.add(f.path);
              } else {
                _selected.remove(f.path);
              }
            }),
            title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '${formatBytes(f.size)} • ${formatDate(f.modified)}\n${prettyPath(f.path)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            isThreeLine: true,
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: chosen.isEmpty ? null : _apply,
            icon: const Icon(Icons.delete_outline),
            label: Text('Apagar ${chosen.length} item(ns) • ${formatBytes(bytes)}'),
          ),
        ),
      ),
    );
  }
}
