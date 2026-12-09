import 'dart:convert';

/// Lógica pura de renomeação: monta os novos nomes de um lote, detecta
/// conflitos e valida nomes. Não acessa disco e não usa BuildContext, então
/// pode ser testada isoladamente.

enum CaseMode { none, upper, lower, capitalize }

enum RenameIssue { none, invalid, duplicate, exists }

/// Dados mínimos de um item para montar o novo nome.
class RenameInput {
  const RenameInput({
    required this.name,
    required this.isDir,
    required this.modified,
  });

  final String name;
  final bool isDir;
  final DateTime modified;
}

/// Opções do lote. A ordem de aplicação é:
/// substituir texto -> numeração -> prefixo/sufixo -> data -> caixa.
class RenameOptions {
  const RenameOptions({
    this.prefix = '',
    this.suffix = '',
    this.find = '',
    this.replaceWith = '',
    this.ignoreCase = false,
    this.numbering = false,
    this.numberText = 'Foto_',
    this.numberStart = 1,
    this.numberDigits = 3,
    this.caseMode = CaseMode.none,
    this.insertDate = false,
    this.dateFormat = 'yyyyMMdd',
    this.dateAtEnd = false,
    this.keepExtension = true,
  });

  final String prefix;
  final String suffix;
  final String find;
  final String replaceWith;
  final bool ignoreCase;

  /// Quando ligada, o nome base vira [numberText] + número sequencial.
  final bool numbering;
  final String numberText;
  final int numberStart;
  final int numberDigits;

  final CaseMode caseMode;

  /// Insere a data de modificação do item (formato em [dateFormat]).
  final bool insertDate;
  final String dateFormat;
  final bool dateAtEnd;

  final bool keepExtension;
}

class RenamePreview {
  const RenamePreview(this.oldName, this.newName, this.issue);

  final String oldName;
  final String newName;
  final RenameIssue issue;

  bool get changed => newName != oldName;
  bool get hasIssue => issue != RenameIssue.none;
}

/// Separa nome base e extensão (com o ponto). Pastas e nomes que começam com
/// ponto (ex.: `.bashrc`) não têm extensão. Só o último ponto conta
/// (`a.tar.gz` -> base `a.tar`, extensão `.gz`).
(String, String) splitName(String name, {required bool isDir}) {
  if (isDir) return (name, '');
  final i = name.lastIndexOf('.');
  if (i <= 0) return (name, '');
  return (name.substring(0, i), name.substring(i));
}

/// Tamanho do nome base, para selecionar só ele no diálogo de renomear.
int baseNameLength(String name, {required bool isDir}) =>
    splitName(name, isDir: isDir).$1.length;

String? _syntaxError(String name) {
  if (name.isEmpty) return 'O nome não pode ficar vazio.';
  if (name == '.' || name == '..') return 'Nome inválido.';
  if (name.contains('/') || name.contains('\u0000')) {
    return 'O nome não pode ter "/" nem caracteres nulos.';
  }
  if (utf8.encode(name).length > 255) {
    return 'Nome muito longo (máximo de 255 bytes).';
  }
  return null;
}

/// Valida um nome digitado para renomear um único item.
/// [siblingsLower] são os nomes da pasta em minúsculas, sem o do próprio item.
/// Devolve a mensagem de erro ou null se estiver tudo certo.
String? validateNewName(
  String name, {
  required String currentName,
  Set<String> siblingsLower = const {},
}) {
  final syntax = _syntaxError(name);
  if (syntax != null) return syntax;
  if (name == currentName) return 'O novo nome é igual ao atual.';
  if (siblingsLower.contains(name.toLowerCase())) {
    return 'Já existe um item com esse nome nesta pasta.';
  }
  return null;
}

/// Formata [d] trocando os tokens yyyy, MM, dd, HH, mm e ss.
String formatDatePattern(String pattern, DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return pattern.replaceAllMapped(RegExp(r'yyyy|MM|dd|HH|mm|ss'), (m) {
    return switch (m[0]) {
      'yyyy' => d.year.toString().padLeft(4, '0'),
      'MM' => two(d.month),
      'dd' => two(d.day),
      'HH' => two(d.hour),
      'mm' => two(d.minute),
      _ => two(d.second),
    };
  });
}

String _replace(String s, String find, String replacement, bool ignoreCase) {
  if (find.isEmpty) return s;
  if (!ignoreCase) return s.replaceAll(find, replacement);
  return s.replaceAll(
    RegExp(RegExp.escape(find), caseSensitive: false),
    replacement,
  );
}

String _applyCase(String s, CaseMode mode) {
  switch (mode) {
    case CaseMode.none:
      return s;
    case CaseMode.upper:
      return s.toUpperCase();
    case CaseMode.lower:
      return s.toLowerCase();
    case CaseMode.capitalize:
      if (s.isEmpty) return s;
      return s[0].toUpperCase() + s.substring(1).toLowerCase();
  }
}

String _newName(RenameInput it, int index, RenameOptions o) {
  var (base, ext) = o.keepExtension
      ? splitName(it.name, isDir: it.isDir)
      : (it.name, '');

  base = _replace(base, o.find, o.replaceWith, o.ignoreCase);

  if (o.numbering) {
    final n = (o.numberStart + index).toString().padLeft(o.numberDigits, '0');
    base = '${o.numberText}$n';
  }

  base = '${o.prefix}$base${o.suffix}';

  if (o.insertDate) {
    final d = formatDatePattern(o.dateFormat, it.modified);
    if (d.isNotEmpty) base = o.dateAtEnd ? '${base}_$d' : '${d}_$base';
  }

  base = _applyCase(base, o.caseMode);

  // Nome base vazio viraria um arquivo oculto só com a extensão: inválido.
  if (base.isEmpty) return '';
  return '$base$ext';
}

/// Monta a prévia do lote, na ordem de [items] (a numeração segue essa ordem).
/// [folderNames] são todos os nomes que existem hoje na pasta.
///
/// Conflitos marcados (só em itens que mudam de nome):
/// - invalid: nome vazio ou com caractere proibido;
/// - duplicate: o mesmo nome final aparece mais de uma vez no lote;
/// - exists: já existe na pasta um item de fora do lote com esse nome.
/// Comparação sem diferenciar maiúsculas, porque o armazenamento do Android
/// costuma ser case-insensitive.
List<RenamePreview> buildRenamePreview(
  List<RenameInput> items,
  RenameOptions options,
  Set<String> folderNames,
) {
  final names = <String>[
    for (var i = 0; i < items.length; i++) _newName(items[i], i, options),
  ];

  final batchOld = {for (final it in items) it.name.toLowerCase()};
  final others = {
    for (final n in folderNames)
      if (!batchOld.contains(n.toLowerCase())) n.toLowerCase(),
  };

  final count = <String, int>{};
  for (final n in names) {
    final k = n.toLowerCase();
    count[k] = (count[k] ?? 0) + 1;
  }

  final out = <RenamePreview>[];
  for (var i = 0; i < items.length; i++) {
    final old = items[i].name;
    final now = names[i];
    var issue = RenameIssue.none;
    if (now != old) {
      final k = now.toLowerCase();
      if (_syntaxError(now) != null) {
        issue = RenameIssue.invalid;
      } else if ((count[k] ?? 0) > 1) {
        issue = RenameIssue.duplicate;
      } else if (others.contains(k)) {
        issue = RenameIssue.exists;
      }
    }
    out.add(RenamePreview(old, now, issue));
  }
  return out;
}
