import 'dart:io';

/// Desktop: where the record lives, in priority order.
///
/// `PISTISAI_MINDMAP_DATA` names a directory explicitly. Then the working
/// directory (running from a folder that holds `graph.json`). Then the map the
/// agent compiles on this machine (`~/.hermes/share/map`), which is what makes a
/// downloaded build show the owner's records with no configuration.
Directory? recordDirectory() {
  final env = Platform.environment;
  bool has(String dir) => File('$dir${Platform.pathSeparator}graph.json').existsSync();

  final explicit = env['PISTISAI_MINDMAP_DATA'];
  if (explicit != null) return Directory(explicit);
  if (has(Directory.current.path)) return Directory.current;
  final home = env['HOME'] ?? env['USERPROFILE'];
  if (home != null) {
    final compiled = Directory('$home${Platform.pathSeparator}.hermes'
        '${Platform.pathSeparator}share${Platform.pathSeparator}map');
    if (has(compiled.path)) return compiled;
  }
  return null;
}

/// The URL for one record file, or null when no record exists anywhere.
Uri? recordUri(String name) {
  final dir = recordDirectory();
  if (dir == null) return null;
  return Uri.file('${dir.path}${Platform.pathSeparator}$name');
}
