/// Raiz do armazenamento interno no Android.
const String kRoot = '/storage/emulated/0';

/// Versão legível de um caminho para mostrar na interface.
String prettyPath(String path) {
  if (path == kRoot) return 'Armazenamento interno';
  if (path.startsWith('$kRoot/')) return path.substring(kRoot.length + 1);
  return path;
}
