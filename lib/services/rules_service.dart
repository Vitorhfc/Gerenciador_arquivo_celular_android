import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/cleanup_rule.dart';
import '../models/file_item.dart';
import '../utils/paths.dart';
import 'storage_service.dart';

class RuleResult {
  RuleResult(this.rule, this.files);
  final CleanupRule rule;
  final List<FileItem> files;

  int get bytes => files.fold<int>(0, (s, f) => s + f.size);
}

class RulesService extends ChangeNotifier {
  List<CleanupRule> rules = [];
  bool useTrash = true;
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    useTrash = prefs.getBool('use_trash') ?? true;
    final raw = prefs.getString('rules_v1');
    if (raw == null) {
      rules = _defaults();
      await _save();
    } else {
      try {
        rules = (jsonDecode(raw) as List)
            .map((e) => CleanupRule.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      } catch (_) {
        rules = _defaults();
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'rules_v1', jsonEncode(rules.map((r) => r.toJson()).toList()));
  }

  Future<void> setUseTrash(bool v) async {
    useTrash = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('use_trash', v);
    notifyListeners();
  }

  Future<void> upsert(CleanupRule r) async {
    final i = rules.indexWhere((x) => x.id == r.id);
    if (i >= 0) {
      rules[i] = r;
    } else {
      rules.add(r);
    }
    await _save();
    notifyListeners();
  }

  Future<void> remove(String id) async {
    rules.removeWhere((r) => r.id == id);
    await _save();
    notifyListeners();
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final i = rules.indexWhere((r) => r.id == id);
    if (i < 0) return;
    rules[i] = rules[i].copyWith(enabled: enabled);
    await _save();
    notifyListeners();
  }

  /// Procura o que cada regra apagaria. Não mexe em nada.
  /// Um arquivo que bate em mais de uma regra só aparece na primeira.
  Future<List<RuleResult>> preview(List<CleanupRule> toRun) async {
    final now = DateTime.now();
    final seen = <String>{};
    final results = <RuleResult>[];
    for (final r in toRun) {
      final files = <FileItem>[];
      await for (final f in StorageService.walk(r.folder, recursive: r.recursive)) {
        if (r.matches(f, now) && seen.add(f.path)) files.add(f);
      }
      results.add(RuleResult(r, files));
    }
    return results;
  }

  List<CleanupRule> _defaults() => [
        CleanupRule(
          id: 'default_tmp',
          name: 'Temporários e logs',
          folder: kRoot,
          extensions: ['tmp', 'temp', 'log', 'bak'],
        ),
        CleanupRule(
          id: 'default_apk',
          name: 'APKs velhos em Downloads',
          folder: p.join(kRoot, 'Download'),
          extensions: ['apk'],
          olderThanDays: 7,
        ),
        CleanupRule(
          id: 'default_downloads',
          name: 'Downloads antigos',
          folder: p.join(kRoot, 'Download'),
          olderThanDays: 60,
          enabled: false,
        ),
        CleanupRule(
          id: 'default_screens',
          name: 'Capturas de tela antigas',
          folder: p.join(kRoot, 'DCIM', 'Screenshots'),
          olderThanDays: 90,
          enabled: false,
        ),
      ];
}

final RulesService rulesService = RulesService();
