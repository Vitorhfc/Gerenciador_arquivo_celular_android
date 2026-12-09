import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

enum FileCategory { image, video, audio, document, apk, archive, other }

extension FileCategoryUi on FileCategory {
  String get label => switch (this) {
        FileCategory.image => 'Imagens',
        FileCategory.video => 'Vídeos',
        FileCategory.audio => 'Áudio',
        FileCategory.document => 'Documentos',
        FileCategory.apk => 'Apps (APK)',
        FileCategory.archive => 'Compactados',
        FileCategory.other => 'Outros',
      };

  IconData get icon => switch (this) {
        FileCategory.image => Icons.image_outlined,
        FileCategory.video => Icons.movie_outlined,
        FileCategory.audio => Icons.music_note_outlined,
        FileCategory.document => Icons.description_outlined,
        FileCategory.apk => Icons.android,
        FileCategory.archive => Icons.folder_zip_outlined,
        FileCategory.other => Icons.insert_drive_file_outlined,
      };

  Color get color => switch (this) {
        FileCategory.image => Colors.teal,
        FileCategory.video => Colors.deepPurple,
        FileCategory.audio => Colors.orange,
        FileCategory.document => Colors.blue,
        FileCategory.apk => Colors.green,
        FileCategory.archive => Colors.brown,
        FileCategory.other => Colors.blueGrey,
      };
}

const _imageExts = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'heif'};
const _videoExts = {'mp4', 'mkv', 'avi', 'mov', 'webm', '3gp'};
const _audioExts = {'mp3', 'm4a', 'aac', 'wav', 'flac', 'ogg', 'opus'};
const _docExts = {
  'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'md', 'csv',
  'json', 'xml', 'log', 'html', 'htm', 'epub', 'rtf',
};
const _apkExts = {'apk', 'apks', 'xapk'};
const _archiveExts = {'zip', 'rar', '7z', 'tar', 'gz'};
const _textExts = {
  'txt', 'md', 'csv', 'json', 'xml', 'log', 'html', 'htm', 'yaml', 'yml',
  'ini', 'conf', 'sql', 'js', 'ts', 'dart', 'java', 'kt', 'py', 'sh',
  'gradle', 'properties',
};

class FileItem {
  FileItem({
    required this.path,
    required this.isDir,
    required this.size,
    required this.modified,
  });

  final String path;
  final bool isDir;
  final int size;
  final DateTime modified;

  String get name => p.basename(path);

  String get ext => p.extension(path).replaceFirst('.', '').toLowerCase();

  FileCategory get category {
    if (isDir) return FileCategory.other;
    if (_imageExts.contains(ext)) return FileCategory.image;
    if (_videoExts.contains(ext)) return FileCategory.video;
    if (_audioExts.contains(ext)) return FileCategory.audio;
    if (_apkExts.contains(ext)) return FileCategory.apk;
    if (_archiveExts.contains(ext)) return FileCategory.archive;
    if (_docExts.contains(ext)) return FileCategory.document;
    return FileCategory.other;
  }

  bool get isTextLike => _textExts.contains(ext);

  /// Arquivos que o visualizador interno sabe abrir.
  bool get isViewable =>
      !isDir &&
      (category == FileCategory.image ||
          category == FileCategory.video ||
          ext == 'pdf' ||
          isTextLike);

  static Future<FileItem?> fromEntity(FileSystemEntity e) async {
    try {
      final s = await e.stat();
      if (s.type == FileSystemEntityType.notFound) return null;
      return FileItem(
        path: e.path,
        isDir: s.type == FileSystemEntityType.directory,
        size: s.size,
        modified: s.modified,
      );
    } catch (_) {
      return null;
    }
  }
}
