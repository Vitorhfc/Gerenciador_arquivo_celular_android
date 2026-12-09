import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../models/file_item.dart';
import '../services/storage_service.dart';
import '../utils/rename_logic.dart';

/// O que a tela devolve ao fechar depois de aplicar: contagem e os pares
/// realmente renomeados (usados para o "Desfazer").
class BatchRenameOutcome {
  const BatchRenameOutcome(this.result, this.done);

  final OpResult result;
  final List<RenamePair> done;
}

/// Renomear em lote. [items] devem estar na ordem em que aparecem na lista
/// do navegador (a numeração segue essa ordem) e na mesma pasta.
class BatchRenameScreen extends StatefulWidget {
  const BatchRenameScreen({super.key, required this.items});

  final List<FileItem> items;

  @override
  State<BatchRenameScreen> createState() => _BatchRenameScreenState();
}

class _BatchRenameScreenState extends State<BatchRenameScreen> {
  final _prefix = TextEditingController();
  final _suffix = TextEditingController();
  final _find = TextEditingController();
  final _replace = TextEditingController();
  final _numText = TextEditingController(text: 'Foto_');
  final _numStart = TextEditingController(text: '1');
  final _numDigits = TextEditingController(text: '3');
  final _dateFmt = TextEditingController(text: 'yyyyMMdd');

  bool _ignoreCase = false;
  bool _numbering = false;
  bool _date = false;
  bool _dateEnd = false;
  bool _keepExt = true;
  CaseMode _case = CaseMode.none;

  Set<String> _folderNames = {};
  bool _loadingNames = true;
  bool _namesFailed = false;
  bool _applying = false;

  late final List<RenameInput> _inputs = [
    for (final i in widget.items)
      RenameInput(name: i.name, isDir: i.isDir, modified: i.modified),
  ];

  @override
  void initState() {
    super.initState();
    _loadNames();
  }

  @override
  void dispose() {
    for (final c in [
      _prefix,
      _suffix,
      _find,
      _replace,
      _numText,
      _numStart,
      _numDigits,
      _dateFmt,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadNames() async {
    try {
      final names =
          await StorageService.listNames(p.dirname(widget.items.first.path));
      if (!mounted) return;
      setState(() {
        _folderNames = names;
        _loadingNames = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingNames = false;
        _namesFailed = true;
      });
    }
  }

  RenameOptions get _options => RenameOptions(
        prefix: _prefix.text,
        suffix: _suffix.text,
        find: _find.text,
        replaceWith: _replace.text,
        ignoreCase: _ignoreCase,
        numbering: _numbering,
        numberText: _numText.text,
        numberStart: (int.tryParse(_numStart.text) ?? 1).clamp(0, 999999).toInt(),
        numberDigits: (int.tryParse(_numDigits.text) ?? 3).clamp(1, 9).toInt(),
        caseMode: _case,
        insertDate: _date,
        dateFormat: _dateFmt.text,
        dateAtEnd: _dateEnd,
        keepExtension: _keepExt,
      );

  Future<void> _apply(List<RenamePreview> preview) async {
    if (_applying) return;
    setState(() => _applying = true);
    final dir = p.dirname(widget.items.first.path);
    final pairs = <RenamePair>[
      for (var i = 0; i < preview.length; i++)
        if (preview[i].changed)
          RenamePair(
            widget.items[i].path,
            p.join(dir, preview[i].newName),
            widget.items[i].isDir,
          ),
    ];
    final done = <RenamePair>[];
    final res = await StorageService.renameBatch(pairs, done: done);
    if (!mounted) return;
    Navigator.pop(context, BatchRenameOutcome(res, done));
  }

  // ---------------------------------------------------------------------- UI

  Widget _tf(
    TextEditingController c,
    String label, {
    String? hint,
    String? helper,
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
  }) =>
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: TextField(
          controller: c,
          keyboardType: keyboard,
          inputFormatters: formatters,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            helperText: helper,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
      );

  Widget _section(
    String title,
    IconData icon,
    List<Widget> children, {
    bool active = false,
    bool expanded = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    return ExpansionTile(
      initiallyExpanded: expanded,
      leading: Icon(icon, color: active ? cs.primary : null),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: active ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      children: children,
    );
  }

  List<Widget> _optionSections() {
    final digits = <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly];
    final o = _options;
    final example =
        '${o.numberText}${o.numberStart.toString().padLeft(o.numberDigits, '0')}';
    return [
      _section(
        'Prefixo e sufixo',
        Icons.text_fields,
        [
          _tf(_prefix, 'Prefixo', hint: 'Ex.: Viagem_'),
          _tf(_suffix, 'Sufixo (antes da extensão)', hint: 'Ex.: _final'),
        ],
        active: _prefix.text.isNotEmpty || _suffix.text.isNotEmpty,
        expanded: true,
      ),
      _section(
        'Substituir texto',
        Icons.find_replace,
        [
          _tf(_find, 'Localizar'),
          _tf(_replace, 'Substituir por'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Ignorar maiúsculas e minúsculas'),
            value: _ignoreCase,
            onChanged: (v) => setState(() => _ignoreCase = v),
          ),
        ],
        active: _find.text.isNotEmpty,
      ),
      _section(
        'Numeração sequencial',
        Icons.pin_outlined,
        [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Numerar (substitui o nome)'),
            subtitle: Text('Exemplo: $example'),
            value: _numbering,
            onChanged: (v) => setState(() => _numbering = v),
          ),
          _tf(_numText, 'Texto antes do número', hint: 'Ex.: Foto_'),
          Row(
            children: [
              Expanded(
                child: _tf(_numStart, 'Número inicial',
                    keyboard: TextInputType.number, formatters: digits),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _tf(_numDigits, 'Dígitos',
                    keyboard: TextInputType.number, formatters: digits),
              ),
            ],
          ),
        ],
        active: _numbering,
      ),
      _section(
        'Maiúsculas e minúsculas',
        Icons.format_size,
        [
          Wrap(
            spacing: 8,
            children: [
              for (final e in const {
                CaseMode.none: 'Original',
                CaseMode.upper: 'MAIÚSCULAS',
                CaseMode.lower: 'minúsculas',
                CaseMode.capitalize: 'Primeira maiúscula',
              }.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: _case == e.key,
                  onSelected: (_) => setState(() => _case = e.key),
                ),
            ],
          ),
        ],
        active: _case != CaseMode.none,
      ),
      _section(
        'Data de modificação',
        Icons.event,
        [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Inserir a data no nome'),
            value: _date,
            onChanged: (v) => setState(() => _date = v),
          ),
          _tf(_dateFmt, 'Formato',
              helper: 'Use yyyy, MM, dd, HH, mm, ss. Ex.: yyyy-MM-dd'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Colocar no final do nome'),
            value: _dateEnd,
            onChanged: (v) => setState(() => _dateEnd = v),
          ),
        ],
        active: _date,
      ),
      _section(
        'Extensão',
        Icons.extension_outlined,
        [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Manter a extensão'),
            subtitle: const Text('Desligue só se quiser que as opções '
                'também mexam na extensão.'),
            value: _keepExt,
            onChanged: (v) => setState(() => _keepExt = v),
          ),
        ],
        active: !_keepExt,
      ),
    ];
  }

  String _issueText(RenameIssue i) => switch (i) {
        RenameIssue.invalid => 'Nome inválido ou vazio',
        RenameIssue.duplicate => 'Nome repetido dentro do lote',
        RenameIssue.exists => 'Já existe na pasta',
        RenameIssue.none => '',
      };

  Widget _previewTile(int i, RenamePreview v) {
    final cs = Theme.of(context).colorScheme;
    final it = widget.items[i];
    return ListTile(
      dense: true,
      tileColor: v.hasIssue ? cs.errorContainer.withValues(alpha: 0.5) : null,
      leading: Icon(
        it.isDir ? Icons.folder : it.category.icon,
        size: 20,
        color: v.hasIssue ? cs.error : cs.outline,
      ),
      title: Text(
        v.oldName,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: cs.outline),
      ),
      subtitle: v.changed
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '→ ${v.newName.isEmpty ? '(vazio)' : v.newName}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: v.hasIssue ? cs.error : cs.onSurface,
                  ),
                ),
                if (v.hasIssue)
                  Text(_issueText(v.issue), style: TextStyle(color: cs.error)),
              ],
            )
          : Text('sem alteração', style: TextStyle(color: cs.outline)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final preview = buildRenamePreview(_inputs, _options, _folderNames);
    final changed = preview.where((v) => v.changed).length;
    final conflicts = preview.where((v) => v.hasIssue).length;
    final unchanged = preview.length - changed;

    String? blocked;
    if (_loadingNames) {
      blocked = 'Verificando a pasta…';
    } else if (_namesFailed) {
      blocked = 'Não consegui ler a pasta para checar conflitos.';
    } else if (conflicts > 0) {
      blocked = 'Corrija os $conflicts conflito(s) para continuar.';
    } else if (changed == 0) {
      blocked = 'Ajuste as opções para ver as mudanças.';
    }
    final canApply = blocked == null && !_applying;

    return Scaffold(
      appBar: AppBar(title: Text('Renomear ${widget.items.length} itens')),
      body: Column(
        children: [
          Expanded(flex: 5, child: ListView(children: _optionSections())),
          const Divider(height: 1),
          Container(
            width: double.infinity,
            color: cs.surfaceContainerHighest,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              '$changed serão renomeados • $conflicts conflito(s) • '
              '$unchanged sem alteração',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          Expanded(
            flex: 4,
            child: ListView.builder(
              itemCount: preview.length,
              itemBuilder: (_, i) => _previewTile(i, preview[i]),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (blocked != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        blocked,
                        style: TextStyle(
                          color: conflicts > 0 || _namesFailed
                              ? cs.error
                              : cs.outline,
                        ),
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: canApply ? () => _apply(preview) : null,
                      icon: _applying
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.drive_file_rename_outline),
                      label: Text('Renomear $changed item(ns)'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
