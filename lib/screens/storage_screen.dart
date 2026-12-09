import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../models/file_item.dart';
import '../services/file_actions.dart';
import '../services/storage_service.dart';
import '../utils/format.dart';
import '../utils/paths.dart';
import 'viewer_screen.dart';

/// Mostra para onde o espaço está indo: total por tipo e os maiores arquivos.
class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  bool _scanning = false;
  bool _done = false;
  int _count = 0;
  int _total = 0;
  final Map<FileCategory, int> _bytes = {};
  List<FileItem> _top = [];
  final Set<String> _selected = {};

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _done = false;
      _count = 0;
      _total = 0;
      _bytes.clear();
      _top = [];
      _selected.clear();
    });

    final totals = <FileCategory, int>{
      for (final c in FileCategory.values) c: 0,
    };
    final big = <FileItem>[];
    var n = 0;
    var total = 0;

    await for (final f in StorageService.walk(kRoot)) {
      totals[f.category] = totals[f.category]! + f.size;
      total += f.size;
      n++;
      big.add(f);
      if (big.length > 400) {
        big.sort((a, b) => b.size.compareTo(a.size));
        big.removeRange(100, big.length);
      }
      if (n % 300 == 0 && mounted) setState(() => _count = n);
    }
    big.sort((a, b) => b.size.compareTo(a.size));

    if (!mounted) return;
    setState(() {
      _bytes
        ..clear()
        ..addAll(totals);
      _top = big.take(50).toList();
      _count = n;
      _total = total;
      _scanning = false;
      _done = true;
    });
  }

  Future<void> _deleteSelected() async {
    final items = _top.where((f) => _selected.contains(f.path)).toList();
    final done = await confirmAndDelete(context, items);
    if (done && mounted) {
      setState(() {
        _top.removeWhere((f) => !File(f.path).existsSync());
        _selected.clear();
      });
    }
  }

  void _openFile(FileItem f) {
    if (f.isViewable) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ViewerScreen(files: [f], index: 0),
        ),
      );
    } else {
      OpenFilex.open(f.path);
    }
  }

  Widget _header() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _done
                  ? '${formatBytes(_total)} em $_count arquivos'
                  : 'Descubra o que ocupa espaço',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (_scanning) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              Text('$_count arquivos analisados...'),
            ] else
              FilledButton.icon(
                onPressed: _scan,
                icon: const Icon(Icons.search),
                label: Text(_done ? 'Analisar de novo' : 'Analisar armazenamento'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _categories() {
    final cats = _bytes.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            for (final e in cats)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(e.key.icon, color: e.key.color),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(e.key.label),
                              Text(formatBytes(e.value)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                            value: _total == 0 ? 0 : e.value / _total,
                            color: e.key.color,
                            minHeight: 6,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedBytes = _top
        .where((f) => _selected.contains(f.path))
        .fold<int>(0, (s, f) => s + f.size);

    return Scaffold(
      appBar: AppBar(title: const Text('Espaço')),
      floatingActionButton: _selected.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _deleteSelected,
              icon: const Icon(Icons.delete_outline),
              label: Text(
                  'Apagar ${_selected.length} • ${formatBytes(selectedBytes)}'),
            ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        children: [
          _header(),
          if (_done) ...[
            const SizedBox(height: 8),
            _categories(),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text('Maiores arquivos',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            for (final f in _top)
              CheckboxListTile(
                value: _selected.contains(f.path),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _selected.add(f.path);
                  } else {
                    _selected.remove(f.path);
                  }
                }),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${formatBytes(f.size)} • ${prettyPath(f.path)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                secondary: IconButton(
                  tooltip: 'Abrir',
                  icon: const Icon(Icons.visibility_outlined),
                  onPressed: () => _openFile(f),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
