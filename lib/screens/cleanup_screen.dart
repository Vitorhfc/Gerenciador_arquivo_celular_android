import 'package:flutter/material.dart';

import '../models/cleanup_rule.dart';
import '../services/rules_service.dart';
import 'cleanup_preview_screen.dart';
import 'rule_editor_screen.dart';

/// Lista as regras de limpeza. Nada é apagado sem passar pela prévia.
class CleanupScreen extends StatefulWidget {
  const CleanupScreen({super.key});

  @override
  State<CleanupScreen> createState() => _CleanupScreenState();
}

class _CleanupScreenState extends State<CleanupScreen> {
  bool _busy = false;

  Future<void> _run(List<CleanupRule> rules) async {
    if (rules.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nenhuma regra ativa.')),
      );
      return;
    }
    setState(() => _busy = true);
    final results = await rulesService.preview(rules);
    if (!mounted) return;
    setState(() => _busy = false);

    if (results.every((r) => r.files.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nada para limpar com essas regras.')),
      );
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CleanupPreviewScreen(results: results),
      ),
    );
  }

  Future<void> _edit([CleanupRule? rule]) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RuleEditorScreen(rule: rule)),
    );
  }

  Future<void> _confirmRemove(CleanupRule r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir regra?'),
        content: Text(r.name),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Excluir')),
        ],
      ),
    );
    if (ok == true) await rulesService.remove(r.id);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: rulesService,
      builder: (context, _) {
        final rules = rulesService.rules;
        final active = rules.where((r) => r.enabled).toList();
        return Scaffold(
          appBar: AppBar(title: const Text('Limpeza')),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _edit(),
            icon: const Icon(Icons.add),
            label: const Text('Nova regra'),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('Usar lixeira'),
                      subtitle: const Text(
                          'Itens apagados ficam 7 dias na lixeira antes de sumir de vez.'),
                      value: rulesService.useTrash,
                      onChanged: rulesService.setUseTrash,
                    ),
                    if (_busy) const LinearProgressIndicator(),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _busy ? null : () => _run(active),
                          icon: const Icon(Icons.cleaning_services),
                          label: Text(_busy
                              ? 'Procurando...'
                              : 'Analisar ${active.length} regra(s) ativa(s)'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              for (final r in rules)
                Card(
                  child: ListTile(
                    title: Text(r.name),
                    subtitle: Text(r.summary),
                    isThreeLine: true,
                    onTap: () => _edit(r),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: r.enabled,
                          onChanged: (v) => rulesService.setEnabled(r.id, v),
                        ),
                        PopupMenuButton<String>(
                          onSelected: (v) {
                            if (v == 'run') _run([r]);
                            if (v == 'delete') _confirmRemove(r);
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                                value: 'run', child: Text('Analisar só esta')),
                            PopupMenuItem(
                                value: 'delete', child: Text('Excluir regra')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
