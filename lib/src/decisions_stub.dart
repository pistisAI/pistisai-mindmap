import 'decisions.dart';

/// Web/demo: no file system, no persistence. The inspector surfaces the
/// returned hint so the user knows where the desktop build lives; nothing
/// pretends to save a decision that will not survive a reload.
class _StubDecisionStore implements DecisionStore {
  @override
  String? get path => null;

  @override
  Future<DecisionWrite> save(Decision entry) async {
    return const DecisionUnsupported(
      'Saving needs the desktop build. The web demo loads a read-only fixture.',
    );
  }
}

/// Web/demo factory: return the store that explains the limitation plainly.
DecisionStore buildDecisionStore() => _StubDecisionStore();
