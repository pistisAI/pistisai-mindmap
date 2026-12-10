/// The decision store: a record-side file (`decisions.json`) the builder reads
/// on every build. Confirmed proposals fold into the next build as `stated`,
/// rejected ones never come back. The store writes through a `DecisionStore`
/// the platform picks at build time — `dart:io` for the desktop, a stub that
/// reports unsupported for web/demo.
library;

// Conditional export: desktop gets `decisions_io.dart`, web gets
// `decisions_stub.dart`. Both provide a top-level `buildDecisionStore()`
// returning the right `DecisionStore` for the platform.
export 'decisions_stub.dart' if (dart.library.io) 'decisions_io.dart';

/// One row in `decisions.json`: the entity id, the kind (which may differ from
/// what the heuristic proposed, on confirm), the owner's call, and when it
/// happened. The builder reads this on every build; what survives a reload is
/// whatever is in this file.
class Decision {
  final String id;
  final String? kind;
  final String decision; // "confirmed" | "rejected"
  final String at;       // ISO-8601 timestamp
  const Decision({
    required this.id,
    required this.kind,
    required this.decision,
    required this.at,
  });

  Map<String, Object?> toJson() => {
        'id': id,
        if (kind != null) 'kind': kind,
        'decision': decision,
        'at': at,
      };

  factory Decision.fromJson(Map<String, Object?> j) => Decision(
        id: j['id'] as String,
        kind: j['kind'] as String?,
        decision: j['decision'] as String,
        at: j['at'] as String? ?? '',
      );
}

/// Result of trying to save a decision. The web build has no file system; the
/// desktop build does. Showing the result plainly is the contract — a phantom
/// "saved" on web would be a lie about persistence.
sealed class DecisionWrite {
  const DecisionWrite();
}

/// The decision landed on disk; the next build will pick it up.
class DecisionSaved extends DecisionWrite {
  const DecisionSaved();
}

/// The current platform cannot write the file (the web build, the demo, etc.).
/// The UI surfaces [hint] so the user knows where the desktop build lives.
class DecisionUnsupported extends DecisionWrite {
  final String hint;
  const DecisionUnsupported(this.hint);
}

/// Abstract persistence layer. One implementation per build target — desktop
/// writes through `dart:io`, web/demo reports unsupported. The inspector only
/// sees the result; the widget tree never imports a `dart:io` symbol.
abstract class DecisionStore {
  /// Append or replace the decision for [entry.id], then return the result.
  /// The store decides whether persistence is possible on this platform.
  Future<DecisionWrite> save(Decision entry);

  /// Where this store writes (or claims to write) the decision file. Null on
  /// platforms that cannot persist (web, demo); the inspector uses that to
  /// explain why Confirm/Reject are read-only there.
  String? get path;
}
