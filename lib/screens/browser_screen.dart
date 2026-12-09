import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;

import '../models/file_item.dart';
import '../services/file_actions.dart';
import '../services/storage_service.dart';
import '../utils/format.dart';
import '../utils/paths.dart';
import 'batch_rename_screen.dart';
import 'rename_dialog.dart';
import 'viewer_screen.dart';

enum SortBy { name, size, date }

class BrowserScreen extends StatefulWidget {
  const BrowserScreen({super.key});

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  static const _quick = {
    'Download': 'Download',
    'DCIM': 'DCIM',
    'Imagens': 'Pictures',
    'Documentos': 'Documents',
    'Vídeos': 'Movies',
    'Músicas': 'Music',
  };

  String _current = kRoot;
  List<FileItem> _items = [];
  bool _loading = true;
  String? _error;
  SortBy _sort = SortBy.name;
  bool _asc = true;
  bool _grid = false;
  bool _showHidden = false;
  bool _searching = false;
  String _query = '';
  final Set<String> _selected = {};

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
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await StorageService.listDir(_current);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
        _selected.removeWhere((s) => !items.any((i) => i.path == s));
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _items = [];
        _loading = false;
        _error = 'Não foi possível abrir esta pasta.';
      });
    }
  }

  bool get _atRoot => _current == kRoot;

  void _open(String path) {
    setState(() {
      _current = path;
      _query = '';
      _searching = false;
      _selected.clear();
    });
    _load();
  }

  void _up() {
    if (!_atRoot) _open(p.dirname(_current));
  }

  List<FileItem> get _visible {
    var list = _items
        .where((i) => _showHidden || !i.name.startsWith('.'))
        .toList();
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      list = list.where((i) => i.name.toLowerCase().contains(q)).toList();
    }
    list.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      final c = switch (_sort) {
        SortBy.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        SortBy.size => a.size.compareTo(b.size),
        SortBy.date => a.modified.compareTo(b.modified),
      };
      return _asc ? c : -c;
    });
    return list;
  }

  void _toggle(FileItem it) {
    setState(() {
      if (!_selected.remove(it.path)) _selected.add(it.path);
    });
  }

  void _tap(FileItem it) {
    if (_selected.isNotEmpty) {
      _toggle(it);
    } else if (it.isDir) {
      _open(it.path);
    } else {
      _openFile(it);
    }
  }

  void _openFile(FileItem it) {
    if (it.isViewable) {
      final viewables = _visible.where((f) => f.isViewable).toList();
      final idx = viewables.indexWhere((f) => f.path == it.path);
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ViewerScreen(files: viewables, index: idx),
        ),
      );
    } else {
      OpenFilex.open(it.path);
    }
  }

  Future<void> _deleteSelected() async {
    final items = _items.where((i) => _selected.contains(i.path)).toList();
    final done = await confirmAndDelete(context, items);
    if (done && mounted) setState(() => _selected.clear());
  }

  // ----------------------------------------------------------------- renomear

  /// Selecionados na ordem em que aparecem na lista (a numeração do lote
  /// segue essa ordem). Itens selecionados que o filtro atual escondeu vão no fim.
  List<FileItem> _selectedInListOrder() {
    final vis = _visible.where((i) => _selected.contains(i.path)).toList();
    final rest = _items.where((i) =>
        _selected.contains(i.path) && !vis.any((v) => v.path == i.path));
    return [...vis, ...rest];
  }

  Future<void> _renameSelected() async {
    final items = _selectedInListOrder();
    if (items.isEmpty) return;
    if (items.any((i) => StorageService.isInTrash(i.path))) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Itens da lixeira não podem ser renomeados.'),
      ));
      return;
    }
    if (items.length == 1) {
      final newPath = await showRenameDialog(context, items.first);
      if (newPath != null && mounted) setState(_selected.clear);
      return;
    }
    final outcome = await Navigator.push<BatchRenameOutcome>(
      context,
      MaterialPageRoute(builder: (_) => BatchRenameScreen(items: items)),
    );
    if (outcome == null || !mounted) return;
    setState(_selected.clear);
    _showBatchResult(outcome);
  }

  void _showBatchResult(BatchRenameOutcome o) {
    final r = o.result;
    final msg = r.failed == 0
        ? '${r.ok} renomeado(s).'
        : '${r.ok} renomeado(s), ${r.failed} falharam.';
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 15),
      content: Text(msg),
      action: o.done.isEmpty
          ? null
          : SnackBarAction(
              label: 'Desfazer',
              onPressed: () => _undoRename(o.done),
            ),
    ));
  }

  Future<void> _undoRename(List<RenamePair> done) async {
    final r = await StorageService.undoRename(done);
    if (!mounted) return;
    final msg = r.failed == 0
        ? '${r.ok} nome(s) restaurado(s).'
        : '${r.ok} restaurado(s), ${r.failed} falharam.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------------------------------------------------------------------- UI

  Widget _thumb(FileItem it, double size) {
    if (it.isDir) {
      return Icon(Icons.folder, size: size * 0.7, color: Colors.amber.shade700);
    }
    if (it.category == FileCategory.image) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image.file(
          File(it.path),
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * 2).round(),
          errorBuilder: (_, __, ___) =>
              Icon(it.category.icon, size: size * 0.7, color: it.category.color),
        ),
      );
    }
    return Icon(it.category.icon, size: size * 0.7, color: it.category.color);
  }

  Widget _tile(FileItem it) {
    final sel = _selected.contains(it.path);
    return ListTile(
      selected: sel,
      selectedTileColor:
          Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
      leading: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: sel
              ? const CircleAvatar(radius: 18, child: Icon(Icons.check))
              : _thumb(it, 44),
        ),
      ),
      title: Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(it.isDir
          ? formatDate(it.modified)
          : '${formatBytes(it.size)} • ${formatDate(it.modified)}'),
      onTap: () => _tap(it),
      onLongPress: () => _toggle(it),
    );
  }

  Widget _gridCell(FileItem it) {
    final sel = _selected.contains(it.path);
    final primary = Theme.of(context).colorScheme.primary;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _tap(it),
      onLongPress: () => _toggle(it),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: sel ? Border.all(color: primary, width: 2) : null,
          color: sel ? primary.withValues(alpha: 0.12) : null,
        ),
        child: Column(
          children: [
            Expanded(child: Center(child: _thumb(it, 96))),
            const SizedBox(height: 4),
            Text(
              it.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _crumb(String label, String path) => InkWell(
        onTap: () => _open(path),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Text(label,
              style: TextStyle(color: Theme.of(context).colorScheme.primary)),
        ),
      );

  Widget _breadcrumb() {
    final rel = p.relative(_current, from: kRoot);
    final parts = rel == '.' ? <String>[] : p.split(rel);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          _crumb('Interno', kRoot),
          for (var i = 0; i < parts.length; i++) ...[
            const Icon(Icons.chevron_right, size: 18),
            _crumb(parts[i], p.joinAll([kRoot, ...parts.sublist(0, i + 1)])),
          ],
        ],
      ),
    );
  }

  Widget _quickAccess() {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final e in _quick.entries)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                label: Text(e.key),
                onPressed: () => _open(p.join(kRoot, e.value)),
              ),
            ),
        ],
      ),
    );
  }

  PreferredSizeWidget _appBar() {
    if (_selected.isNotEmpty) {
      return AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => setState(_selected.clear),
        ),
        title: Text('${_selected.length} selecionado(s)'),
        actions: [
          IconButton(
            tooltip: 'Selecionar tudo',
            icon: const Icon(Icons.select_all),
            onPressed: () => setState(() =>
                _selected.addAll(_visible.map((e) => e.path))),
          ),
          IconButton(
            tooltip: 'Renomear',
            icon: const Icon(Icons.drive_file_rename_outline),
            onPressed: _renameSelected,
          ),
          IconButton(
            tooltip: 'Apagar',
            icon: const Icon(Icons.delete_outline),
            onPressed: _deleteSelected,
          ),
        ],
      );
    }
    return AppBar(
      title: _searching
          ? TextField(
              autofocus: true,
              decoration: const InputDecoration(
                  hintText: 'Buscar nesta pasta', border: InputBorder.none),
              onChanged: (v) => setState(() => _query = v),
            )
          : const Text('Arquivos'),
      actions: [
        IconButton(
          icon: Icon(_searching ? Icons.search_off : Icons.search),
          onPressed: () => setState(() {
            _searching = !_searching;
            if (!_searching) _query = '';
          }),
        ),
        IconButton(
          tooltip: _grid ? 'Ver em lista' : 'Ver em grade',
          icon: Icon(_grid ? Icons.view_list : Icons.grid_view),
          onPressed: () => setState(() => _grid = !_grid),
        ),
        PopupMenuButton<String>(
          onSelected: (v) => setState(() {
            switch (v) {
              case 'name':
                _sort = SortBy.name;
              case 'size':
                _sort = SortBy.size;
              case 'date':
                _sort = SortBy.date;
              case 'order':
                _asc = !_asc;
              case 'hidden':
                _showHidden = !_showHidden;
            }
          }),
          itemBuilder: (_) => [
            CheckedPopupMenuItem(
                value: 'name', checked: _sort == SortBy.name, child: const Text('Ordenar por nome')),
            CheckedPopupMenuItem(
                value: 'size', checked: _sort == SortBy.size, child: const Text('Ordenar por tamanho')),
            CheckedPopupMenuItem(
                value: 'date', checked: _sort == SortBy.date, child: const Text('Ordenar por data')),
            PopupMenuItem(
                value: 'order',
                child: Text(_asc ? 'Ordem: crescente' : 'Ordem: decrescente')),
            CheckedPopupMenuItem(
                value: 'hidden', checked: _showHidden, child: const Text('Mostrar ocultos')),
          ],
        ),
      ],
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text(_error!));
    final list = _visible;
    if (list.isEmpty) {
      return const Center(child: Text('Nada por aqui'));
    }
    final content = _grid
        ? GridView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 120,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.85,
            ),
            itemCount: list.length,
            itemBuilder: (_, i) => _gridCell(list[i]),
          )
        : ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: list.length,
            itemBuilder: (_, i) => _tile(list[i]),
          );
    return RefreshIndicator(onRefresh: _load, child: content);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _atRoot && _selected.isEmpty && !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selected.isNotEmpty) {
          setState(_selected.clear);
        } else if (_searching) {
          setState(() {
            _searching = false;
            _query = '';
          });
        } else {
          _up();
        }
      },
      child: Scaffold(
        appBar: _appBar(),
        body: Column(
          children: [
            _breadcrumb(),
            if (_atRoot) _quickAccess(),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }
}
