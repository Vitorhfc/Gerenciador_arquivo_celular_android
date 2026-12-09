import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../models/cleanup_rule.dart';
import '../services/rules_service.dart';
import '../utils/paths.dart';

class RuleEditorScreen extends StatefulWidget {
  const RuleEditorScreen({super.key, this.rule});

  final CleanupRule? rule;

  @override
  State<RuleEditorScreen> createState() => _RuleEditorScreenState();
}

class _RuleEditorScreenState extends State<RuleEditorScreen> {
  static const _folders = {
    'Tudo': '',
    'Download': 'Download',
    'DCIM': 'DCIM',
    'Capturas': 'DCIM/Screenshots',
    'Imagens': 'Pictures',
    'Documentos': 'Documents',
    'Vídeos': 'Movies',
  };

  late final TextEditingController _name =
      TextEditingController(text: widget.rule?.name ?? '');
  late final TextEditingController _folder =
      TextEditingController(text: widget.rule?.folder ?? p.join(kRoot, 'Download'));
  late final TextEditingController _ext = TextEditingController(
      text: widget.rule?.extensions.join(', ') ?? '');
  late final TextEditingController _days = TextEditingController(
      text: widget.rule?.olderThanDays?.toString() ?? '');
  late final TextEditingController _mb = TextEditingController(
      text: widget.rule?.largerThanMb?.toString() ?? '');
  late final TextEditingController _contains =
      TextEditingController(text: widget.rule?.nameContains ?? '');
  late bool _recursive = widget.rule?.recursive ?? true;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _folder, _ext, _days, _mb, _contains]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final folder = _folder.text.trim().replaceAll(RegExp(r'/+$'), '');
    final exts = _ext.text
        .split(RegExp(r'[,\s;]+'))
        .map((e) => e.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), ''))
        .where((e) => e.isNotEmpty)
        .toList();
    final days = int.tryParse(_days.text.trim());
    final mb = int.tryParse(_mb.text.trim());
    final contains = _contains.text.trim();

    String? error;
    if (name.isEmpty) {
      error = 'Dê um nome para a regra.';
    } else if (folder != kRoot && !folder.startsWith('$kRoot/')) {
      error = 'A pasta precisa estar dentro de $kRoot.';
    } else if (exts.isEmpty && days == null && mb == null && contains.isEmpty) {
      error = 'Defina pelo menos uma condição (tipo, idade, tamanho ou nome).';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }

    await rulesService.upsert(CleanupRule(
      id: widget.rule?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      folder: folder,
      enabled: widget.rule?.enabled ?? true,
      extensions: exts,
      olderThanDays: days,
      largerThanMb: mb,
      nameContains: contains.isEmpty ? null : contains,
      recursive: _recursive,
    ));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.rule == null ? 'Nova regra' : 'Editar regra'),
        actions: [
          TextButton(onPressed: _save, child: const Text('Salvar')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(
                labelText: 'Nome', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _folder,
            decoration: const InputDecoration(
                labelText: 'Pasta', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final e in _folders.entries)
                ActionChip(
                  label: Text(e.key),
                  onPressed: () => setState(() => _folder.text =
                      e.value.isEmpty ? kRoot : p.join(kRoot, e.value)),
                ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Incluir subpastas'),
            value: _recursive,
            onChanged: (v) => setState(() => _recursive = v),
          ),
          const Divider(),
          Text('Condições (todas as preenchidas precisam bater)',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 12),
          TextField(
            controller: _ext,
            decoration: const InputDecoration(
              labelText: 'Extensões',
              hintText: 'apk, tmp, log',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _days,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Mais antigo que (dias)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _mb,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Maior que (MB)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _contains,
            decoration: const InputDecoration(
              labelText: 'Nome contém',
              border: OutlineInputBorder(),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    );
  }
}
