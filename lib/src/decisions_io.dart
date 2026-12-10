import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'record_path.dart';

import 'decisions.dart';

/// Desktop: read the existing `decisions.json` if any, splice in the new entry
/// by id, write it back atomically. A crash between read and write would lose
/// a decision, so the file is written to a temp path first and renamed — a
/// half-written JSON would silently corrupt the store and the next build would
/// re-propose a person the owner already rejected.
class _FileDecisionStore implements DecisionStore {
  @override
  String? get path {
    final uri = recordUri('decisions.json');
    return uri?.toFilePath();
  }

  @override
  Future<DecisionWrite> save(Decision entry) async {
    final p = path;
    if (p == null) return const DecisionUnsupported('No record directory.');
    final file = File(p);
    List<Map<String, Object?>> existing;
    try {
      if (await file.exists()) {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, Object?> && decoded['decisions'] is List) {
          existing = (decoded['decisions'] as List)
              .whereType<Map<String, Object?>>()
              .toList();
        } else {
          existing = [];
        }
      } else {
        existing = [];
      }
    } on FormatException {
      return DecisionUnsupported(
          'decisions.json is not valid JSON; the desktop build did not overwrite it.');
    } on FileSystemException catch (e) {
      return DecisionUnsupported('Cannot read decisions.json: $e');
    }

    final next = <Map<String, Object?>>[
      for (final e in existing)
        if (e['id'] != entry.id) e,
      entry.toJson(),
    ];
    final encoded = jsonEncode({'decisions': next});

    final tmp = File('$p.tmp');
    try {
      await tmp.writeAsString(encoded, flush: true);
      await tmp.rename(p);
    } on FileSystemException catch (e) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      return DecisionUnsupported('Cannot write decisions.json: $e');
    }
    return const DecisionSaved();
  }
}

/// Desktop factory: return the file-writing store. The conditional export at
/// the top of `decisions.dart` means this symbol is only visible to the
/// desktop build.
DecisionStore buildDecisionStore() => _FileDecisionStore();
