import '../utils/paths.dart';
import 'file_item.dart';

/// Regra de limpeza. Todas as condições preenchidas precisam bater (E lógico).
class CleanupRule {
  CleanupRule({
    required this.id,
    required this.name,
    required this.folder,
    this.enabled = true,
    this.extensions = const [],
    this.olderThanDays,
    this.largerThanMb,
    this.nameContains,
    this.recursive = true,
  });

  final String id;
  final String name;
  final String folder;
  final bool enabled;
  final List<String> extensions;
  final int? olderThanDays;
  final int? largerThanMb;
  final String? nameContains;
  final bool recursive;

  bool get hasCondition =>
      extensions.isNotEmpty ||
      olderThanDays != null ||
      largerThanMb != null ||
      (nameContains != null && nameContains!.isNotEmpty);

  bool matches(FileItem f, DateTime now) {
    if (f.isDir || !hasCondition) return false;
    if (extensions.isNotEmpty && !extensions.contains(f.ext)) return false;
    if (olderThanDays != null &&
        now.difference(f.modified).inDays < olderThanDays!) {
      return false;
    }
    if (largerThanMb != null && f.size < largerThanMb! * 1024 * 1024) {
      return false;
    }
    if (nameContains != null &&
        nameContains!.isNotEmpty &&
        !f.name.toLowerCase().contains(nameContains!.toLowerCase())) {
      return false;
    }
    return true;
  }

  String get summary {
    final parts = <String>[];
    if (extensions.isNotEmpty) {
      parts.add('tipo ${extensions.map((e) => '.$e').join(' ')}');
    }
    if (olderThanDays != null) parts.add('mais de $olderThanDays dias');
    if (largerThanMb != null) parts.add('maior que $largerThanMb MB');
    if (nameContains != null && nameContains!.isNotEmpty) {
      parts.add('nome contém "$nameContains"');
    }
    final where = prettyPath(folder) + (recursive ? ' (com subpastas)' : '');
    return '${parts.join(' • ')}\nem $where';
  }

  CleanupRule copyWith({bool? enabled}) => CleanupRule(
        id: id,
        name: name,
        folder: folder,
        enabled: enabled ?? this.enabled,
        extensions: extensions,
        olderThanDays: olderThanDays,
        largerThanMb: largerThanMb,
        nameContains: nameContains,
        recursive: recursive,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'folder': folder,
        'enabled': enabled,
        'extensions': extensions,
        'olderThanDays': olderThanDays,
        'largerThanMb': largerThanMb,
        'nameContains': nameContains,
        'recursive': recursive,
      };

  factory CleanupRule.fromJson(Map<String, dynamic> j) => CleanupRule(
        id: j['id'] as String,
        name: j['name'] as String,
        folder: j['folder'] as String,
        enabled: j['enabled'] as bool? ?? true,
        extensions: List<String>.from(j['extensions'] as List? ?? const []),
        olderThanDays: j['olderThanDays'] as int?,
        largerThanMb: j['largerThanMb'] as int?,
        nameContains: j['nameContains'] as String?,
        recursive: j['recursive'] as bool? ?? true,
      );
}
