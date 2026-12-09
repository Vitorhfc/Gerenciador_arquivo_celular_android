import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../models/file_item.dart';
import '../utils/paths.dart';

/// Sobe a cada mudança no sistema de arquivos feita pelo app (apagar, restaurar,
/// renomear...). As telas escutam isso para recarregar.
final ValueNotifier<int> fsChanged = ValueNotifier<int>(0);
void notifyFsChanged() => fsChanged.value++;

class OpResult {
  const OpResult(this.ok, this.failed, this.bytes);
  final int ok;
  final int failed;
  final int bytes;
}

/// Um item a renomear: caminho completo de origem e de destino.
/// Também serve para o "Desfazer" (basta inverter origem e destino).
class RenamePair {
  const RenamePair(this.from, this.to, this.isDir);
  final String from;
  final String to;
  final bool isDir;
}

class TrashEntry {
  TrashEntry({
    required this.id,
    required this.originalPath,
    required this.deletedAt,
    required this.size,
    required this.isDir,
  });

  final String id;
  final String originalPath;
  final DateTime deletedAt;
  final int size;
  final bool isDir;

  String get name => p.basename(originalPath);

  int get daysLeft {
    final left = StorageService.trashRetentionDays -
        DateTime.now().difference(deletedAt).inDays;
    return left < 0 ? 0 : left;
  }

  FileItem toFileItem() => FileItem(
        path: p.join(StorageService.trashPath, id),
        isDir: isDir,
        size: size,
        modified: deletedAt,
      );
}

class StorageService {
  static const trashRetentionDays = 7;
  static final String trashPath = p.join(kRoot, '.LixeiraApp');
  static final String _indexPath = p.join(trashPath, 'index.json');

  // O Android bloqueia essas pastas para apps comuns.
  static final Set<String> _skipDirs = {
    p.join(kRoot, 'Android', 'data'),
    p.join(kRoot, 'Android', 'obb'),
  };

  // ---------------------------------------------------------------- listagem

  static Future<List<FileItem>> listDir(String path) async {
    final out = <FileItem>[];
    await for (final e in Directory(path).list(followLinks: false)) {
      final item = await FileItem.fromEntity(e);
      if (item != null) out.add(item);
    }
    return out;
  }

  /// Só os nomes das entradas de uma pasta (sem `stat`), para checar conflitos.
  static Future<Set<String>> listNames(String dir) async {
    final out = <String>{};
    await for (final e in Directory(dir).list(followLinks: false)) {
      out.add(p.basename(e.path));
    }
    return out;
  }

  /// Percorre [start] e devolve só arquivos (não pastas), ignorando pastas
  /// inacessíveis e a lixeira do app.
  static Stream<FileItem> walk(String start, {bool recursive = true}) async* {
    final stack = <String>[start];
    while (stack.isNotEmpty) {
      final dir = stack.removeLast();
      if (_skipDirs.contains(dir) || dir == trashPath) continue;
      try {
        await for (final e in Directory(dir).list(followLinks: false)) {
          final item = await FileItem.fromEntity(e);
          if (item == null) continue;
          if (item.isDir) {
            if (recursive) stack.add(item.path);
          } else {
            yield item;
          }
        }
      } catch (_) {
        // pasta sem permissão ou removida durante a varredura
      }
    }
  }

  // ----------------------------------------------------------------- lixeira

  static Future<Map<String, dynamic>> _readIndex() async {
    try {
      final f = File(_indexPath);
      if (!await f.exists()) return {};
      return Map<String, dynamic>.from(jsonDecode(await f.readAsString()));
    } catch (_) {
      return {};
    }
  }

  static Future<void> _writeIndex(Map<String, dynamic> index) async {
    await Directory(trashPath).create(recursive: true);
    await File(_indexPath).writeAsString(jsonEncode(index));
  }

  static Future<void> _move(String from, String to, bool isDir) async {
    try {
      if (isDir) {
        await Directory(from).rename(to);
      } else {
        await File(from).rename(to);
      }
    } on FileSystemException {
      if (isDir) rethrow;
      await File(from).copy(to);
      await File(from).delete();
    }
  }

  static Future<OpResult> moveToTrash(List<FileItem> items) async {
    var ok = 0, failed = 0, bytes = 0;
    await Directory(trashPath).create(recursive: true);
    // evita que as fotos apagadas continuem aparecendo na galeria
    final nomedia = File(p.join(trashPath, '.nomedia'));
    if (!await nomedia.exists()) await nomedia.create();

    final index = await _readIndex();
    var seq = 0;
    for (final it in items) {
      try {
        final id =
            '${DateTime.now().millisecondsSinceEpoch}_${seq++}_${it.name}';
        await _move(it.path, p.join(trashPath, id), it.isDir);
        index[id] = {
          'original': it.path,
          'deletedAt': DateTime.now().millisecondsSinceEpoch,
          'size': it.size,
          'isDir': it.isDir,
        };
        ok++;
        bytes += it.size;
      } catch (_) {
        failed++;
      }
    }
    await _writeIndex(index);
    notifyFsChanged();
    return OpResult(ok, failed, bytes);
  }

  static Future<OpResult> deleteForever(List<FileItem> items) async {
    var ok = 0, failed = 0, bytes = 0;
    for (final it in items) {
      try {
        if (it.isDir) {
          await Directory(it.path).delete(recursive: true);
        } else {
          await File(it.path).delete();
        }
        ok++;
        bytes += it.size;
      } catch (_) {
        failed++;
      }
    }
    notifyFsChanged();
    return OpResult(ok, failed, bytes);
  }

  static Future<List<TrashEntry>> listTrash() async {
    final index = await _readIndex();
    final out = <TrashEntry>[];
    index.forEach((id, raw) {
      final m = Map<String, dynamic>.from(raw as Map);
      if (FileSystemEntity.typeSync(p.join(trashPath, id)) ==
          FileSystemEntityType.notFound) {
        return;
      }
      out.add(TrashEntry(
        id: id,
        originalPath: m['original'] as String,
        deletedAt:
            DateTime.fromMillisecondsSinceEpoch(m['deletedAt'] as int),
        size: m['size'] as int? ?? 0,
        isDir: m['isDir'] as bool? ?? false,
      ));
    });
    out.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return out;
  }

  static Future<bool> restore(TrashEntry e) async {
    try {
      final src = p.join(trashPath, e.id);
      var target = e.originalPath;
      await Directory(p.dirname(target)).create(recursive: true);
      if (FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
        final base = p.basenameWithoutExtension(target);
        final ext = p.extension(target);
        target = p.join(p.dirname(target), '$base (restaurado)$ext');
      }
      await _move(src, target, e.isDir);
      final index = await _readIndex();
      index.remove(e.id);
      await _writeIndex(index);
      notifyFsChanged();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _purge(bool Function(TrashEntry) shouldDelete) async {
    final entries = await listTrash();
    final index = await _readIndex();
    for (final e in entries) {
      if (!shouldDelete(e)) continue;
      try {
        final path = p.join(trashPath, e.id);
        if (e.isDir) {
          await Directory(path).delete(recursive: true);
        } else {
          await File(path).delete();
        }
        index.remove(e.id);
      } catch (_) {}
    }
    // limpa entradas órfãs do índice
    index.removeWhere((id, _) =>
        FileSystemEntity.typeSync(p.join(trashPath, id)) ==
        FileSystemEntityType.notFound);
    if (index.isNotEmpty || await File(_indexPath).exists()) {
      await _writeIndex(index);
    }
    notifyFsChanged();
  }

  /// Apaga de vez o que está na lixeira há mais de [trashRetentionDays] dias.
  static Future<void> purgeTrash() async {
    try {
      await _purge((e) => e.daysLeft == 0);
    } catch (_) {}
  }

  static Future<void> emptyTrash() => _purge((_) => true);

  static Future<void> deleteTrashEntry(TrashEntry e) =>
      _purge((x) => x.id == e.id);

  // ----------------------------------------------------------------- renomear

  /// Itens da lixeira não podem ser renomeados: o `index.json` depende dos nomes.
  static bool isInTrash(String path) =>
      path == trashPath || p.isWithin(trashPath, path);

  static bool _exists(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.notFound;

  /// Só renomeia dentro da mesma pasta, então não precisa de cópia + delete.
  /// Atenção: `rename` do Dart sobrescreve o destino se ele existir, por isso
  /// toda chamada abaixo confere `_exists` antes.
  static Future<void> _rename(String from, String to, bool isDir) async {
    if (isDir) {
      await Directory(from).rename(to);
    } else {
      await File(from).rename(to);
    }
  }

  /// Renomeia um arquivo ou pasta. Devolve null se deu certo, ou a mensagem de
  /// erro para mostrar ao usuário. Nunca sobrescreve outro item.
  static Future<String?> renameItem(FileItem it, String newName) async {
    if (isInTrash(it.path)) {
      return 'Itens da lixeira não podem ser renomeados.';
    }
    final dir = p.dirname(it.path);
    final target = p.join(dir, newName);
    final caseOnly = newName != it.name &&
        newName.toLowerCase() == it.name.toLowerCase();
    try {
      // Em armazenamento case-insensitive, "Foto.jpg" -> "foto.jpg" aponta para
      // o próprio item; nesse caso o destino "existe" mas é o mesmo arquivo.
      if (_exists(target) &&
          !(caseOnly && FileSystemEntity.identicalSync(it.path, target))) {
        return 'Já existe um item com esse nome nesta pasta.';
      }
      if (caseOnly) {
        final tmp = p.join(dir, '.rn_${DateTime.now().microsecondsSinceEpoch}');
        await _rename(it.path, tmp, it.isDir);
        try {
          await _rename(tmp, target, it.isDir);
        } catch (_) {
          try {
            await _rename(tmp, it.path, it.isDir);
          } catch (_) {}
          rethrow;
        }
      } else {
        await _rename(it.path, target, it.isDir);
      }
      notifyFsChanged();
      return null;
    } catch (_) {
      return 'Não foi possível renomear. Verifique a permissão ou se o item '
          'ainda existe.';
    }
  }

  /// Renomeia vários itens sem nunca sobrescrever.
  ///
  /// Se algum destino é o nome de origem de outro item do lote (troca de
  /// nomes, cadeia A->B, B->C, ou só mudança de maiúsculas), todos passam por
  /// nomes temporários (`.rn_...`) para evitar colisão. Caso contrário, o
  /// rename é direto.
  ///
  /// Se [done] for passada, recebe os pares realmente renomeados, na ordem,
  /// para alimentar o [undoRename].
  static Future<OpResult> renameBatch(
    List<RenamePair> pairs, {
    List<RenamePair>? done,
  }) async {
    var ok = 0, failed = 0;
    final work = <RenamePair>[];
    for (final pr in pairs) {
      if (isInTrash(pr.from) || isInTrash(pr.to)) {
        failed++;
      } else {
        work.add(pr);
      }
    }

    final sources = {for (final w in work) w.from.toLowerCase()};
    final needsTemp = work.any((w) => sources.contains(w.to.toLowerCase()));

    if (!needsTemp) {
      for (final pr in work) {
        try {
          if (_exists(pr.to)) {
            failed++;
            continue;
          }
          await _rename(pr.from, pr.to, pr.isDir);
          ok++;
          done?.add(pr);
        } catch (_) {
          failed++;
        }
      }
    } else {
      // fase 1: tudo para nomes temporários
      final staged = <(RenamePair, String)>[];
      final stamp = DateTime.now().microsecondsSinceEpoch;
      var seq = 0;
      for (final pr in work) {
        final tmp = p.join(p.dirname(pr.from), '.rn_${stamp}_${seq++}');
        try {
          await _rename(pr.from, tmp, pr.isDir);
          staged.add((pr, tmp));
        } catch (_) {
          failed++;
        }
      }
      // fase 2: dos temporários para os nomes finais
      for (final (pr, tmp) in staged) {
        try {
          if (_exists(pr.to)) {
            await _rename(tmp, pr.from, pr.isDir); // devolve o nome original
            failed++;
            continue;
          }
          await _rename(tmp, pr.to, pr.isDir);
          ok++;
          done?.add(pr);
        } catch (_) {
          try {
            await _rename(tmp, pr.from, pr.isDir);
          } catch (_) {}
          failed++;
        }
      }
    }

    notifyFsChanged();
    return OpResult(ok, failed, 0);
  }

  /// Restaura os nomes anteriores de um lote já aplicado.
  static Future<OpResult> undoRename(List<RenamePair> done) => renameBatch([
        for (final d in done.reversed) RenamePair(d.to, d.from, d.isDir),
      ]);
}
