import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../models/file_item.dart';
import '../services/storage_service.dart';
import '../utils/rename_logic.dart';

/// Abre o diálogo para renomear [item] (arquivo ou pasta).
/// Devolve o novo caminho completo se renomeou, ou null se cancelou.
/// A lista do navegador recarrega sozinha (o serviço chama notifyFsChanged).
Future<String?> showRenameDialog(BuildContext context, FileItem item) async {
  Set<String> siblings;
  try {
    final names = await StorageService.listNames(p.dirname(item.path));
    siblings = {for (final n in names) n.toLowerCase()}
      ..remove(item.name.toLowerCase());
  } catch (_) {
    siblings = {};
  }
  if (!context.mounted) return null;

  final newPath = await showDialog<String>(
    context: context,
    builder: (_) => _RenameDialog(item: item, siblings: siblings),
  );

  if (newPath != null && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Renomeado para "${p.basename(newPath)}".')),
    );
  }
  return newPath;
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.item, required this.siblings});

  final FileItem item;
  final Set<String> siblings;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _c;
  String? _error;
  bool _touched = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final name = widget.item.name;
    _c = TextEditingController(text: name);
    // seleciona só o nome base, preservando a extensão
    _c.selection = TextSelection(
      baseOffset: 0,
      extentOffset: baseNameLength(name, isDir: widget.item.isDir),
    );
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String? _validate(String raw) => validateNewName(
        raw.trim(),
        currentName: widget.item.name,
        siblingsLower: widget.siblings,
      );

  Future<void> _submit() async {
    if (_busy) return;
    final err = _validate(_c.text);
    if (err != null) {
      setState(() {
        _touched = true;
        _error = err;
      });
      return;
    }
    final value = _c.text.trim();
    setState(() => _busy = true);
    final res = await StorageService.renameItem(widget.item, value);
    if (!mounted) return;
    if (res != null) {
      setState(() {
        _busy = false;
        _touched = true;
        _error = res;
      });
      return;
    }
    Navigator.pop(context, p.join(p.dirname(widget.item.path), value));
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit = !_busy && _validate(_c.text) == null;
    return AlertDialog(
      title: Text(widget.item.isDir ? 'Renomear pasta' : 'Renomear arquivo'),
      content: TextField(
        controller: _c,
        autofocus: true,
        enabled: !_busy,
        decoration: InputDecoration(
          labelText: 'Novo nome',
          errorText: _touched ? _error : null,
          errorMaxLines: 2,
        ),
        onChanged: (v) => setState(() {
          _touched = true;
          _error = _validate(v);
        }),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: canSubmit ? _submit : null,
          child: const Text('Renomear'),
        ),
      ],
    );
  }
}
