import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:pdfx/pdfx.dart';
import 'package:video_player/video_player.dart';

import '../models/file_item.dart';
import '../utils/format.dart';
import '../utils/paths.dart';
import 'rename_dialog.dart';

/// Visualizador interno SOMENTE LEITURA: imagens (zoom + deslizar entre fotos
/// da pasta), vídeos, PDFs e textos (com JSON formatado, busca e quebra de
/// linha). Nenhuma página edita ou grava o arquivo aberto. A única ação que
/// mexe em arquivo é "Renomear", que não altera o conteúdo.
class ViewerScreen extends StatefulWidget {
  const ViewerScreen({super.key, required this.files, required this.index});

  final List<FileItem> files;
  final int index;

  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> {
  late final PageController _pc = PageController(initialPage: widget.index);
  // cópia local: o caminho de um item muda quando ele é renomeado aqui
  late final List<FileItem> _files = List.of(widget.files);
  late int _i = widget.index;
  bool _fullscreen = false;

  @override
  void dispose() {
    if (_fullscreen) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
          overlays: SystemUiOverlay.values);
    }
    _pc.dispose();
    super.dispose();
  }

  bool _supportsFullscreen(FileItem f) =>
      f.category == FileCategory.image || f.category == FileCategory.video;

  void _setFullscreen(bool v) {
    if (v == _fullscreen) return;
    setState(() => _fullscreen = v);
    if (v) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
          overlays: SystemUiOverlay.values);
    }
  }

  void _toggleFullscreen() => _setFullscreen(!_fullscreen);

  Future<void> _rename() async {
    final f = _files[_i];
    final newPath = await showRenameDialog(context, f);
    if (newPath == null || !mounted) return;
    setState(() {
      _files[_i] = FileItem(
        path: newPath,
        isDir: f.isDir,
        size: f.size,
        modified: f.modified,
      );
    });
  }

  void _showInfo(FileItem f) {
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(f.name, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            SelectableText('Local: ${prettyPath(f.path)}'),
            Text('Tamanho: ${formatBytes(f.size)}'),
            Text('Modificado: ${formatDate(f.modified)}'),
          ],
        ),
      ),
    );
  }

  Widget _pageFor(FileItem f) {
    final key = ValueKey(f.path);
    if (!File(f.path).existsSync()) {
      return _MessagePage(
        key: key,
        file: f,
        icon: Icons.error_outline,
        title: 'Arquivo não encontrado.',
        details: 'Ele pode ter sido apagado, movido ou renomeado.',
        canOpen: false,
      );
    }
    if (f.category == FileCategory.image) {
      return _ImagePage(key: key, file: f, onTap: _toggleFullscreen);
    }
    if (f.category == FileCategory.video) {
      return _VideoPage(key: key, file: f, onTap: _toggleFullscreen);
    }
    if (f.ext == 'pdf') return _PdfPage(key: key, file: f);
    if (f.isTextLike) return _TextPage(key: key, file: f);
    return _MessagePage(
      key: key,
      file: f,
      icon: Icons.insert_drive_file_outlined,
      title: 'Este tipo de arquivo não abre aqui dentro.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _files[_i];
    return Scaffold(
      appBar: _fullscreen
          ? null
          : AppBar(
              title: Text(current.name, overflow: TextOverflow.ellipsis),
              actions: [
                if (_supportsFullscreen(current))
                  IconButton(
                    tooltip: 'Tela cheia',
                    icon: const Icon(Icons.fullscreen),
                    onPressed: () => _setFullscreen(true),
                  ),
                IconButton(
                  tooltip: 'Renomear',
                  icon: const Icon(Icons.drive_file_rename_outline),
                  onPressed: _rename,
                ),
                IconButton(
                  tooltip: 'Abrir em outro app',
                  icon: const Icon(Icons.open_in_new),
                  onPressed: () => _openExternal(context, current),
                ),
                IconButton(
                  tooltip: 'Detalhes',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => _showInfo(current),
                ),
              ],
            ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            controller: _pc,
            itemCount: _files.length,
            onPageChanged: (i) {
              setState(() => _i = i);
              if (_fullscreen && !_supportsFullscreen(_files[i])) {
                _setFullscreen(false);
              }
            },
            itemBuilder: (_, i) => _pageFor(_files[i]),
          ),
          if (_fullscreen)
            Positioned(
              top: 0,
              right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: IconButton(
                    tooltip: 'Sair da tela cheia',
                    icon: const Icon(Icons.fullscreen_exit, color: Colors.white),
                    style: IconButton.styleFrom(backgroundColor: Colors.black54),
                    onPressed: () => _setFullscreen(false),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Abre o arquivo em outro app e avisa se não deu.
Future<void> _openExternal(BuildContext context, FileItem f) async {
  final r = await OpenFilex.open(f.path);
  if (r.type == ResultType.done || !context.mounted) return;
  final msg = switch (r.type) {
    ResultType.fileNotFound => 'O arquivo não foi encontrado.',
    ResultType.permissionDenied => 'Sem permissão para abrir este arquivo.',
    _ => 'Não encontrei um app para abrir este arquivo.',
  };
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

// ------------------------------------------------------- mensagem / sem suporte

/// Tela clara com nome, tamanho e (se possível) o botão "Abrir em outro app".
/// Usada para tipos sem suporte interno e para erros de leitura.
class _MessagePage extends StatelessWidget {
  const _MessagePage({
    super.key,
    required this.file,
    required this.icon,
    required this.title,
    this.details,
    this.canOpen = true,
  });

  final FileItem file;
  final IconData icon;
  final String title;
  final String? details;
  final bool canOpen;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: cs.outline),
            const SizedBox(height: 16),
            Text(
              file.name,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: tt.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              formatBytes(file.size),
              style: tt.bodyMedium?.copyWith(color: cs.outline),
            ),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center),
            if (details != null) ...[
              const SizedBox(height: 4),
              Text(
                details!,
                textAlign: TextAlign.center,
                style: tt.bodySmall?.copyWith(color: cs.outline),
              ),
            ],
            if (canOpen) ...[
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => _openExternal(context, file),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Abrir em outro app'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- imagem

class _ImagePage extends StatelessWidget {
  const _ImagePage({super.key, required this.file, required this.onTap});
  final FileItem file;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: InteractiveViewer(
        maxScale: 6,
        child: Center(
          child: Image.file(
            File(file.path),
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => _MessagePage(
              file: file,
              icon: Icons.broken_image_outlined,
              title: 'Não consegui exibir esta imagem.',
              details: 'O formato pode não ser suportado (por exemplo, HEIC).',
            ),
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- vídeo

class _VideoPage extends StatefulWidget {
  const _VideoPage({super.key, required this.file, required this.onTap});
  final FileItem file;
  final VoidCallback onTap;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  late final VideoPlayerController _c =
      VideoPlayerController.file(File(widget.file.path));
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (mounted) setState(() => _ready = true);
    }).catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return _MessagePage(
        file: widget.file,
        icon: Icons.videocam_off_outlined,
        title: 'Não consegui reproduzir este vídeo aqui.',
        details: 'O formato ou o codec pode não ser suportado.',
      );
    }
    if (!_ready) return const Center(child: CircularProgressIndicator());
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: Center(
              child: AspectRatio(
                aspectRatio: _c.value.aspectRatio,
                child: VideoPlayer(_c),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 16, 16),
          child: Row(
            children: [
              ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: _c,
                builder: (_, v, __) => IconButton(
                  iconSize: 32,
                  icon: Icon(v.isPlaying ? Icons.pause : Icons.play_arrow),
                  onPressed: () => v.isPlaying ? _c.pause() : _c.play(),
                ),
              ),
              Expanded(
                child: VideoProgressIndicator(_c, allowScrubbing: true),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------- pdf

class _PdfPage extends StatefulWidget {
  const _PdfPage({super.key, required this.file});
  final FileItem file;

  @override
  State<_PdfPage> createState() => _PdfPageState();
}

class _PdfPageState extends State<_PdfPage> {
  late final PdfControllerPinch _controller = PdfControllerPinch(
    document: PdfDocument.openFile(widget.file.path),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PdfViewPinch(
        controller: _controller,
        builders: PdfViewPinchBuilders<DefaultBuilderOptions>(
          options: const DefaultBuilderOptions(),
          documentLoaderBuilder: (_) =>
              const Center(child: CircularProgressIndicator()),
          pageLoaderBuilder: (_) =>
              const Center(child: CircularProgressIndicator()),
          errorBuilder: (_, __) => _MessagePage(
            file: widget.file,
            icon: Icons.picture_as_pdf_outlined,
            title: 'Não consegui abrir este PDF.',
            details: 'O arquivo pode estar protegido ou corrompido.',
          ),
        ),
      );
}

// -------------------------------------------------------------------- texto

const _maxBytes = 2 * 1024 * 1024; // limite de leitura
const _maxRows = 100000; // limite de linhas exibidas
const _maxRowChars = 2000; // linhas maiores são partidas em várias
const _maxMatches = 5000; // limite de ocorrências da busca

/// Uma linha de tela. [number] é null nas continuações de uma linha longa.
class _Row {
  const _Row(this.text, this.number);
  final String text;
  final int? number;
}

class _TextData {
  _TextData(this.rows, this.bytesCut, this.rowsCut, this.maxLen);
  final List<_Row> rows;
  final bool bytesCut;
  final bool rowsCut;
  final int maxLen;
}

class _ParseArgs {
  _ParseArgs(this.bytes, this.formatJson, this.bytesCut);
  final Uint8List bytes;
  final bool formatJson;
  final bool bytesCut;
}

class _Match {
  const _Match(this.row, this.start, this.end);
  final int row;
  final int start;
  final int end;
}

/// Roda em outro isolate (via `compute`) para não travar a interface:
/// decodifica, formata JSON e separa em linhas.
_TextData _parseText(_ParseArgs a) {
  var text = utf8.decode(a.bytes, allowMalformed: true);
  if (a.formatJson) {
    try {
      text = const JsonEncoder.withIndent('  ').convert(jsonDecode(text));
    } catch (_) {
      // JSON inválido: mostra do jeito que está
    }
  }
  final lines = text.split('\n');
  final rows = <_Row>[];
  var maxLen = 0;
  var rowsCut = false;
  for (var i = 0; i < lines.length; i++) {
    if (rows.length >= _maxRows) {
      rowsCut = true;
      break;
    }
    var line = lines[i];
    if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
    if (line.length <= _maxRowChars) {
      rows.add(_Row(line, i + 1));
      if (line.length > maxLen) maxLen = line.length;
    } else {
      for (var s = 0; s < line.length; s += _maxRowChars) {
        final e = math.min(s + _maxRowChars, line.length);
        rows.add(_Row(line.substring(s, e), s == 0 ? i + 1 : null));
      }
      maxLen = _maxRowChars;
    }
  }
  return _TextData(rows, a.bytesCut, rowsCut, maxLen);
}

class _TextPage extends StatefulWidget {
  const _TextPage({super.key, required this.file});
  final FileItem file;

  @override
  State<_TextPage> createState() => _TextPageState();
}

class _TextPageState extends State<_TextPage> {
  late final Future<_TextData> _future = _read();
  final _sc = ScrollController();
  final _hc = ScrollController();
  final _searchC = TextEditingController();
  final _matchKey = GlobalKey();

  _TextData? _data;
  double _font = 14;
  bool _wrap = true;
  bool _searching = false;
  List<_Match> _matches = const [];
  Map<int, List<int>> _byRow = const {};
  int _cur = 0;
  bool _capped = false;
  double _viewW = 360;

  double get _lineH => _font * 1.4;

  @override
  void dispose() {
    _sc.dispose();
    _hc.dispose();
    _searchC.dispose();
    super.dispose();
  }

  Future<_TextData> _read() async {
    final raf = await File(widget.file.path).open();
    late Uint8List bytes;
    late bool cut;
    try {
      final len = await raf.length();
      cut = len > _maxBytes;
      bytes = await raf.read(cut ? _maxBytes : len);
    } finally {
      await raf.close();
    }
    final data = await compute(
      _parseText,
      _ParseArgs(bytes, !cut && widget.file.ext == 'json', cut),
    );
    _data = data;
    return data;
  }

  // ------------------------------------------------------------------ busca

  void _runSearch() {
    final data = _data;
    final q = _searchC.text;
    if (data == null || q.isEmpty) {
      setState(() {
        _matches = const [];
        _byRow = const {};
        _cur = 0;
        _capped = false;
      });
      return;
    }
    final re = RegExp(RegExp.escape(q), caseSensitive: false);
    final matches = <_Match>[];
    final byRow = <int, List<int>>{};
    var capped = false;
    for (var r = 0; r < data.rows.length && !capped; r++) {
      for (final m in re.allMatches(data.rows[r].text)) {
        if (matches.length >= _maxMatches) {
          capped = true;
          break;
        }
        byRow.putIfAbsent(r, () => []).add(matches.length);
        matches.add(_Match(r, m.start, m.end));
      }
    }
    setState(() {
      _matches = matches;
      _byRow = byRow;
      _cur = 0;
      _capped = capped;
    });
    if (matches.isNotEmpty) _reveal();
  }

  void _go(int delta) {
    if (_matches.isEmpty) return;
    setState(() => _cur = (_cur + delta) % _matches.length);
    _reveal();
  }

  void _closeSearch() {
    _searchC.clear();
    setState(() {
      _searching = false;
      _matches = const [];
      _byRow = const {};
      _cur = 0;
      _capped = false;
    });
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToMatch(0));
  }

  double _clamp(double v, double lo, double hi) =>
      v < lo ? lo : (v > hi ? hi : v);

  /// Linhas visuais estimadas antes de [row] (fonte monoespaçada: ~0,6 em).
  double _estimateOffset(int row) {
    final rows = _data!.rows;
    final cpl = math.max(1, ((_viewW - 44 - 8 - 20) / (_font * 0.6)).floor());
    var lines = 0;
    for (var i = 0; i < row; i++) {
      lines += math.max(1, (rows[i].text.length / cpl).ceil());
    }
    return lines * _lineH;
  }

  void _scrollToMatch(int attempt) {
    if (!mounted || !_sc.hasClients || _matches.isEmpty) return;
    final m = _matches[_cur];
    final pos = _sc.position;

    if (!_wrap) {
      // altura fixa por linha: posição exata
      final y = m.row * _lineH - pos.viewportDimension * 0.3;
      _sc.animateTo(
        _clamp(y, 0, pos.maxScrollExtent),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
      if (_hc.hasClients) {
        final x = 8 + 44 + 8 + m.start * _font * 0.6 - _viewW * 0.3;
        _hc.animateTo(
          _clamp(x, 0, _hc.position.maxScrollExtent),
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
      return;
    }

    // com quebra de linha as alturas variam: usa a linha já construída ou
    // chega perto por estimativa e refina no(s) próximo(s) quadro(s)
    final ctx = _matchKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.3,
        duration: const Duration(milliseconds: 200),
      );
      return;
    }
    if (attempt >= 3) return;
    final double target;
    if (attempt == 0) {
      target = _estimateOffset(m.row) - pos.viewportDimension * 0.3;
    } else {
      final total = pos.maxScrollExtent + pos.viewportDimension;
      target = total * (m.row / _data!.rows.length) -
          pos.viewportDimension * 0.3;
    }
    _sc.jumpTo(_clamp(target, 0, pos.maxScrollExtent));
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _scrollToMatch(attempt + 1));
  }

  // --------------------------------------------------------------------- UI

  TextSpan _span(int row, String text, TextStyle base, ColorScheme cs) {
    final idxs = _byRow[row];
    if (idxs == null) return TextSpan(text: text, style: base);
    final spans = <InlineSpan>[];
    var pos = 0;
    for (final mi in idxs) {
      final m = _matches[mi];
      if (m.start > pos) spans.add(TextSpan(text: text.substring(pos, m.start)));
      final isCur = mi == _cur;
      spans.add(TextSpan(
        text: text.substring(m.start, m.end),
        style: TextStyle(
          backgroundColor: isCur ? cs.primary : cs.tertiaryContainer,
          color: isCur ? cs.onPrimary : cs.onTertiaryContainer,
        ),
      ));
      pos = m.end;
    }
    if (pos < text.length) spans.add(TextSpan(text: text.substring(pos)));
    return TextSpan(style: base, children: spans);
  }

  Widget _toolbar(ColorScheme cs) {
    return Row(
      children: [
        const SizedBox(width: 12),
        Icon(Icons.text_fields, size: 18, color: cs.outline),
        Expanded(
          child: Slider(
            min: 10,
            max: 28,
            value: _font,
            onChanged: (v) => setState(() => _font = v),
          ),
        ),
        IconButton(
          tooltip: _wrap ? 'Desligar quebra de linha' : 'Ligar quebra de linha',
          icon: Icon(Icons.wrap_text, color: _wrap ? cs.primary : null),
          onPressed: () {
            setState(() => _wrap = !_wrap);
            if (_matches.isNotEmpty) _reveal();
          },
        ),
        IconButton(
          tooltip: 'Buscar no arquivo',
          icon: Icon(Icons.search, color: _searching ? cs.primary : null),
          onPressed: () =>
              _searching ? _closeSearch() : setState(() => _searching = true),
        ),
      ],
    );
  }

  Widget _searchBar() {
    final has = _matches.isNotEmpty;
    final label = _searchC.text.isEmpty
        ? ''
        : (has
            ? '${_cur + 1}/${_matches.length}${_capped ? '+' : ''}'
            : 'Nada');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchC,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Buscar no arquivo',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => _runSearch(),
              onSubmitted: (_) => _go(1),
            ),
          ),
          const SizedBox(width: 8),
          Text(label),
          IconButton(
            tooltip: 'Anterior',
            icon: const Icon(Icons.keyboard_arrow_up),
            onPressed: has ? () => _go(-1) : null,
          ),
          IconButton(
            tooltip: 'Próxima',
            icon: const Icon(Icons.keyboard_arrow_down),
            onPressed: has ? () => _go(1) : null,
          ),
        ],
      ),
    );
  }

  Widget _content(_TextData data, ColorScheme cs) {
    final lineH = _lineH;
    final curRow = _matches.isEmpty ? -1 : _matches[_cur].row;
    final numStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: _font - 2,
      height: lineH / (_font - 2),
      color: cs.outline,
    );
    final textStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: _font,
      height: 1.4,
      color: cs.onSurface,
    );
    const padding = EdgeInsets.fromLTRB(8, 0, 12, 24);

    return LayoutBuilder(
      builder: (context, c) {
        _viewW = c.maxWidth;
        Widget row(int i) {
          final r = data.rows[i];
          return Row(
            key: i == curRow ? _matchKey : null,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 44,
                child: Text(
                  r.number?.toString() ?? '',
                  textAlign: TextAlign.right,
                  style: numStyle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SelectableText.rich(
                  _span(i, r.text, textStyle, cs),
                  maxLines: _wrap ? null : 1,
                ),
              ),
            ],
          );
        }

        if (_wrap) {
          return Scrollbar(
            controller: _sc,
            child: ListView.builder(
              controller: _sc,
              padding: padding,
              itemCount: data.rows.length,
              itemBuilder: (_, i) => row(i),
            ),
          );
        }
        final contentW = math.max(
          c.maxWidth,
          8 + 44 + 8 + data.maxLen * _font * 0.65 + 24,
        );
        return SingleChildScrollView(
          controller: _hc,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: contentW,
            height: c.maxHeight,
            child: ListView.builder(
              controller: _sc,
              padding: padding,
              itemExtent: lineH,
              itemCount: data.rows.length,
              itemBuilder: (_, i) => row(i),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return FutureBuilder<_TextData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || snap.data == null) {
          return _MessagePage(
            file: widget.file,
            icon: Icons.error_outline,
            title: 'Não consegui ler este arquivo.',
            details:
                'Ele pode ter sido removido ou o app perdeu a permissão de acesso.',
          );
        }
        final data = snap.data!;
        final notices = [
          if (data.bytesCut) 'mostrando só os primeiros 2 MB',
          if (data.rowsCut) 'mostrando só as primeiras 100 mil linhas',
        ];
        return Column(
          children: [
            if (notices.isNotEmpty)
              Container(
                width: double.infinity,
                color: cs.secondaryContainer,
                padding: const EdgeInsets.all(8),
                child: Text(
                  'Arquivo grande: ${notices.join(' e ')}.',
                  style: TextStyle(color: cs.onSecondaryContainer),
                ),
              ),
            _toolbar(cs),
            if (_searching) _searchBar(),
            Expanded(child: _content(data, cs)),
          ],
        );
      },
    );
  }
}
