import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/fetch.dart';
import 'src/open.dart';
import 'src/record_path.dart';
import 'src/decisions.dart';
import 'src/server/web_server.dart';
import 'src/build_info.dart';
import 'src/cartography_3d.dart';
import 'src/type_registry.dart';
import 'src/setup/setup.dart';
import 'src/setup/setup_prompt.dart';
import 'src/url.dart';

// ── tokens ────────────────────────────────────────────────────────────────────
// Lifted from pistisai-app (lib/brand/active_brand.g.dart + lib/config/theme_config.dart):
// gold-on-dark brand, card surfaces, product type scale and radii.
class T {
  // brand
  static const gold = Color(0xFFFFD700); // primaryArgb
  static const goldWarm = Color(0xFFFFE44D); // secondaryArgb
  static const goldDeep = Color(0xFFD4A017); // accentArgb

  // surfaces
  static const bg = Color(0xFF181A20); // backgroundArgb
  static const card = Color(0xFF1E2230); // darkBackgroundCard
  static const border = Color(0xFF2A2A3E); // darkBorderColor

  // text
  static const ink = Color(0xFFFFFFFF); // headings
  static const body = Color(0xFFF5E6C8); // textArgb
  static const muted = Color(0xFFB8A88A); // darkTextColorLight

  // status (theme_config.dart)
  static const pos = Color(0xFF4CAF50);
  static const neg = Color(0xFFFF5252);
  static const warn = Color(0xFFFFA726);
  static const info = Color(0xFF2196F3);

  // derived surfaces (not in the product file — hover/selection only)
  static const surface = Color(0xFF262B3A);
  static const faint = Color(0xFF8C7F63);
  static const goldSoft = Color(0x33FFD700);
  static const line = Color(0x332A2A3E);
  static const line2 = Color(0x552A2A3E);

  // radii / spacing (theme_config.dart)
  static const rS = 8.0;
  static const rM = 16.0;
  static const rL = 24.0;
}

/// Product type scale: 32/28/24/20/18/16/14/12, height 1.2–1.5.
TextStyle ts(
  double size, {
  int weight = 400,
  Color color = T.body,
  double height = 1.5,
  double? track,
  bool mono = false,
}) =>
    TextStyle(
      fontSize: size,
      fontWeight: FontWeight.values[(weight ~/ 100) - 1],
      color: color,
      height: height,
      letterSpacing: track,
      fontFamily: mono ? 'monospace' : null,
      fontFamilyFallback: mono
          ? const ['JetBrains Mono', 'DejaVu Sans Mono', 'monospace']
          : const [
              'Segoe UI',
              'Roboto',
              'Helvetica Neue',
              'Arial',
              'sans-serif',
            ],
    );

void main() => runApp(const MindmapApp());

class MindmapApp extends StatelessWidget {
  const MindmapApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PistisAI Mindmap',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: T.bg,
        canvasColor: T.bg,
        colorScheme: const ColorScheme.dark(
          surface: T.card,
          primary: T.gold,
          secondary: T.goldWarm,
          onSurface: T.body,
          outline: T.border,
        ),
        cardTheme: CardThemeData(
          color: T.card,
          elevation: 8,
          shadowColor: T.gold.withValues(alpha: 0.3),
          margin: const EdgeInsets.all(8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(T.rM),
            side: BorderSide(color: T.goldWarm.withValues(alpha: 0.5), width: 1.5),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: T.gold,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(T.rS)),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: T.card,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(T.rS),
            borderSide: BorderSide(color: T.goldWarm.withValues(alpha: 0.3)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(T.rS),
            borderSide: BorderSide(color: T.goldWarm.withValues(alpha: 0.3)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(T.rS),
            borderSide: const BorderSide(color: T.gold),
          ),
        ),
        textSelectionTheme: TextSelectionThemeData(
          cursorColor: T.gold,
          selectionColor: T.gold.withValues(alpha: 0.25),
          selectionHandleColor: T.gold,
        ),
      ),
      home: const Shell(),
    );
  }
}

// ── model ────────────────────────────────────────────────────────────────────
class Claim {
  final String text;
  final String source;
  final int depth;
  Claim(this.text, this.source, this.depth);
}

class SectionData {
  final String n;
  final String title;
  final List<Claim> claims;
  final List<Map<String, String>> sources;

  /// `personal` or `business` — the switch in the top bar. The record marks it
  /// with `<!-- profile: ... -->` in its source document.
  final String profile;

  /// Which lens owns this section: `map` (default), `budget` or `people`. A
  /// money section marked `budget` is drawn by the budget tab, not as a card.
  final String lens;

  /// The entity kind the record declared for this section (`<!-- type: ... -->`),
  /// or null when the section is a container, not an entity itself.
  final String? kind;

  /// `stated` when [kind] came from a marker; null when the section is untyped.
  final String? kindConfidence;
  SectionData(this.n, this.title, this.claims, this.sources,
      {this.profile = 'personal', this.lens = 'map', this.kind, this.kindConfidence});

  String get label {
    final parts = title.split('.');
    return parts.length > 1 ? parts.skip(1).join('.').trim() : title;
  }
}

class Tx {
  final String d;
  final String m;
  final String desc;
  final String sub;
  final double amt;
  final double bal;
  final String cat;
  Tx(this.d, this.m, this.desc, this.sub, this.amt, this.bal, this.cat);
}

class Person {
  final String id;
  final String name;
  final String role;
  final String profile;
  final List<String> aliases;
  final List<String> claimIds;
  final List<String> sectionIds;
  final int line;

  /// How many claims name them, and when the record first and last spoke of them.
  /// Borrowed from the entity page: a count and two dates are enough to see whether
  /// a line is live, and neither is an opinion.
  final int mentions;
  final String? firstSeen;
  final String? lastSeen;

  /// `proposed` now: a person read out of a `**Name** — role` bullet is a
  /// reading, not a record, until the owner confirms it.
  final String confidence;
  Person(this.id, this.name, this.role, this.profile, this.aliases, this.claimIds,
      this.sectionIds, this.line,
      {this.mentions = 0, this.firstSeen, this.lastSeen, this.confidence = 'proposed'});

  String get shortRole => role.isEmpty ? 'from the record' : role;
}

/// A line between two people, inferred from co-occurrence and weighted by count.
class CoMention {
  final String a, b;
  final int weight;
  final List<String> claimIds;
  final String? lastCooccurred;
  const CoMention(this.a, this.b, this.weight, this.claimIds, this.lastCooccurred);

  String? other(String id) => id == a ? b : (id == b ? a : null);
}

/// One raw edge exactly as the builder wrote it into `graph.json["edges"]`: the two
/// ends, the relation type, its weight, the claims that support it (for the one
/// honest inference, co-occurrence), and its provenance. The involvement lens groups
/// these straight off the store — no second serialised copy exists for it.
class GraphEdge {
  final String from;
  final String to;
  final String type;
  final double weight;
  final List<String> claims;
  final String? source;
  final String? confidence;
  const GraphEdge(this.from, this.to, this.type,
      {this.weight = 1, this.claims = const [], this.source, this.confidence});

  /// The id at the far end when looking from [id], or null when [id] is not an end.
  String? other(String id) => id == from ? to : (id == to ? from : null);
}

/// One concept the record marked as its own thing (`<!-- entity: ... -->`), with
/// its declared kind and the section it sits in.
class EntityNode {
  final String id;
  final String kind; // entity_types.type id; '' when the marker left it untyped
  final String label;
  final String? role; // asset only: durable | evidence
  final String profile;
  final String section; // section id, e.g. 's1'
  final String? confidence;
  EntityNode(this.id, this.kind, this.label, this.role, this.profile, this.section,
      this.confidence);
}

/// What the builder proposed but nobody confirmed: a typed-or-untyped thing the
/// record left open, with its evidence line. Listed in the Untyped review, ignored
/// everywhere else.
class Proposal {
  final String id;
  final String? kind;
  final String label;
  final String evidence;
  final String status;
  Proposal(this.id, this.kind, this.label, this.evidence, this.status);
}

/// `<!-- agent: Name -->` plus `<!-- agent keeps: 0, 4 -->`, rendered as a second,
/// thinner line: the part of the record someone else is holding.
class AgentLine {
  final String name;
  final List<String> keeps;
  const AgentLine(this.name, this.keeps);

  /// `keeps` holds section numbers ("0", "4"), the same numbers the record writes.
  bool keepsSection(String number) => keeps.contains(number);
  String get keepsLabel =>
      keeps.isEmpty ? 'nothing marked' : keeps.map((k) => '§$k').join(' · ');
}

class NoRecordFound implements Exception {
  const NoRecordFound();
  @override
  String toString() => 'No record found beside the app.';
}

/// Thrown when the loaded graph carries a `schema` the loader does not know. A
/// newer builder talking to an older app, or vice versa, is not a silent
/// reinterpretation — both versions are named so the upgrade is visible.
class UnknownGraphSchema implements Exception {
  final String? found;
  final String expected;
  const UnknownGraphSchema({this.found, required this.expected});
  @override
  String toString() =>
      'unknown graph schema: found ${found ?? '(none)'}, expected $expected';
}

class GraphData {
  /// The schema this loader accepts. Anything else is refused with a message
  /// naming both versions, not silently reinterpreted.
  static const String knownSchema = 'pistisai.graph/1';

  /// The graph schema this build was written for. Older or newer graphs are
  /// refused by `load`, not silently reinterpreted — a builder change must not
  /// change the picture without saying so.
  final String? schema;

  final String generated;
  final String sourceSha;
  final Map<String, dynamic> meta;
  final List<SectionData> sections;
  final List<Tx> tx;
  final int claimCount;
  final List<Person> people;

  /// Person-to-person lines: two names in one claim, how many times, and which
  /// claims — so the page can show its own working instead of asking to be believed.
  final List<CoMention> coMentions;

  /// The reader the record names as the one holding parts of it, and which sections
  /// those are. Null when the record never says — the app must not assume a keeper.
  final AgentLine? agent;

  /// Whose record this is — the person the map is about. Drawn first in People, because
  /// a reader looks for themselves before anyone else.
  final String? subject;
  final int subjectMentions;
  bool isDemo = false;

  /// The resolved vocabulary embedded by the builder: entity kinds get hue and
  /// shape from here, not from the renderer. Null when a hand-written graph has none.
  final TypeRegistry? typeRegistry;

  /// Marked concepts (`<!-- entity: ... -->`) and the proposals the builder computed.
  final List<EntityNode> entities;
  final List<Proposal> proposals;

  /// Every edge the builder wrote, kept whole so a view can project over
  /// `nodes` + `edges` (the involvement lens) rather than a second copy.
  final List<GraphEdge> edges;

  /// Relation type -> its display word, resolved from the vocabulary: `owes` ->
  /// `owes`, `part_of` -> `part of`, `evidenced_by` -> `evidenced by`, and the
  /// co-occurrence reads `mentioned with`. A type the vocabulary does not name
  /// falls back to the token.
  final Map<String, String> relationLabels;

  /// The profiles present in the record, in document order: usually
  /// `personal` and `business`.
  List<String> get profiles {
    final seen = <String>[];
    for (final s in sections) {
      if (!seen.contains(s.profile)) seen.add(s.profile);
    }
    return seen;
  }

  List<SectionData> inProfile(String profile) =>
      [for (final s in sections) if (s.profile == profile) s];

  List<SectionData> inLens(String lens) =>
      [for (final s in sections) if (s.lens == lens) s];

  GraphData(this.generated, this.sourceSha, this.meta, this.sections, this.tx, this.claimCount,
      {this.schema,
      this.people = const [],
      this.coMentions = const [],
      this.agent,
      this.subject,
      this.subjectMentions = 0,
      this.typeRegistry,
      this.entities = const [],
      this.proposals = const [],
      this.edges = const [],
      this.relationLabels = const {}});

  /// `s2i5` is the sixth claim of the third section: the builder names them by
  /// position, so the id is enough to find both the claim and its section.
  Claim? claimById(String id) {
    final m = RegExp(r'^s(\d+)i(\d+)$').firstMatch(id);
    if (m == null) return null;
    final s = int.parse(m.group(1)!), i = int.parse(m.group(2)!);
    if (s >= sections.length || i >= sections[s].claims.length) return null;
    return sections[s].claims[i];
  }

  SectionData? sectionById(String id) {
    final m = RegExp(r'^s(\d+)$').firstMatch(id);
    if (m == null) return null;
    final s = int.parse(m.group(1)!);
    return s < sections.length ? sections[s] : null;
  }

  /// Every edge touching [id], grouped by relation type in first-seen order. A
  /// projection computed here, not a structure the builder serialised: the
  /// involvement lens reads `nodes` + `edges`, so nothing is a second copy.
  Map<String, List<GraphEdge>> linksFrom(String id) {
    final out = <String, List<GraphEdge>>{};
    for (final e in edges) {
      if (e.from == id || e.to == id) {
        out.putIfAbsent(e.type, () => []).add(e);
      }
    }
    return out;
  }

  /// A display label for any node id the graph carries, or null when it names
  /// nothing here: claims read as their text, and sections, entities, people, the
  /// subject and the agent read as their names.
  String? labelFor(String id) {
    if (id == 'me') return subject;
    final claim = claimById(id);
    if (claim != null) return claim.text;
    final section = sectionById(id);
    if (section != null) return section.label;
    for (final e in entities) {
      if (e.id == id) return e.label;
    }
    for (final p in people) {
      if (p.id == id) return p.name;
    }
    if (id == 'a0' && agent != null) return agent!.name;
    return null;
  }

  /// The vocabulary's word for a relation type, or the bare token when it does
  /// not know the type.
  String relationLabel(String type) => relationLabels[type] ?? type;

  /// `Uri.base` reads the process's working directory and throws when that
  /// directory no longer exists (a deleted folder, an unmounted volume). Startup
  /// must not die for that, so every read of the page URL goes through here.
  static Uri get pageUri {
    try {
      return Uri.base;
    } catch (_) {
      return Uri.parse('http://localhost/');
    }
  }

  static Map<String, String> get query => pageUri.queryParameters;

  static Uri get _liveUri => recordUri('graph.json') ?? pageUri.resolve('graph.json');

  /// `?demo=1` pins the invented record. Screenshots and the public demo then
  /// never depend on a host's graph.json being absent or unreadable.
  static bool get demoRequested => query['demo'] == '1';

  /// Thrown when no `graph.json` exists beside the app. The app shows an empty
  /// state; it never substitutes the invented record for someone's own.
  static Future<GraphData> load({bool forceDemo = false, Uri? record}) async {
    var demo = forceDemo || demoRequested;
    String? raw = demo ? null : await fetchText((record ?? _liveUri).toString());
    if (raw == null || raw.length < 200) {
      if (!demo) throw const NoRecordFound();
      raw = await rootBundle.loadString('data/graph.sample.json');
      demo = true;
    }
    final j = jsonDecode(raw) as Map<String, dynamic>;
    // A record built before the schema stamp exists is a legacy record, not a
    // wrong one: refusing it made every already-built map stop opening, which
    // looks exactly like a missing record. Only a schema that is present and
    // unknown is a refusal — that is a claim this build cannot honour.
    final foundSchema = j['schema']?.toString();
    if (foundSchema != null && foundSchema != knownSchema) {
      throw UnknownGraphSchema(found: foundSchema, expected: knownSchema);
    }
    final nodes = (j['nodes'] as List).cast<Map<String, dynamic>>();
    final declared = (j['sections'] as List).cast<Map<String, dynamic>>();

    final sections = <SectionData>[];
    for (var i = 0; i < declared.length; i++) {
      final sd = declared[i];
      final sid = 's$i';
      final claims = nodes
          .where((n) => n['type'] == 'claim' && (n['id'] as String).startsWith('${sid}i'))
          .map((n) => Claim(
                (n['detail'] ?? n['label']).toString(),
                (n['source'] ?? '').toString(),
                (n['depth'] as num?)?.toInt() ?? 0,
              ))
          .toList();
      final rawSources = (sd['sources'] as List? ?? const []);
      sections.add(SectionData(
        sd['n'].toString(),
        sd['title'].toString(),
        claims,
        rawSources
            .cast<Map<String, dynamic>>()
            .map((s) => {'label': s['label'].toString(), 'url': s['url'].toString()})
            .toList(),
        profile: (sd['profile'] ?? 'personal').toString(),
        lens: (sd['lens'] ?? 'map').toString(),
        kind: sd['kind']?.toString(),
        kindConfidence: sd['kind_confidence']?.toString(),
      ));
    }

    final b = j['budget'] as Map<String, dynamic>?;
    final tx = <Tx>[];
    if (b != null) {
      for (final t in (b['tx'] as List).cast<Map<String, dynamic>>()) {
        tx.add(Tx(
          t['d'].toString(),
          t['m'].toString(),
          (t['desc'] ?? '').toString(),
          (t['sub'] ?? '').toString(),
          (t['amt'] as num).toDouble(),
          (t['bal'] as num?)?.toDouble() ?? 0,
          (t['cat'] ?? 'Other').toString(),
        ));
      }
    }

    return GraphData(
      j['generated']?.toString() ?? '',
      j['source_sha256']?.toString() ?? '',
      (j['meta'] as Map?)?.cast<String, dynamic>() ?? const {},
      sections,
      tx,
      nodes.where((n) => n['type'] == 'claim').length,
      schema: foundSchema,
      people: [
        // Persons are ordinary entities; the People view reads them straight
        // off `nodes[]` (`type == "person"`) so there is no second copy of
        // person data in the graph.
        for (final raw in nodes.where((n) => n['type'] == 'person'))
          Person(
            raw['id'].toString(),
            raw['label'].toString(),
            (raw['role'] ?? raw['detail'] ?? '').toString(),
            (raw['profile'] ?? 'personal').toString(),
            [for (final a in (raw['aliases'] as List? ?? const [])) a.toString()],
            [for (final c in (raw['claim_ids'] as List? ?? const [])) c.toString()],
            [for (final s in (raw['sections'] as List? ?? const [])) s.toString()],
            (raw['line'] as num?)?.toInt() ?? 0,
            mentions: (raw['mentions'] as num?)?.toInt() ??
                (raw['claim_ids'] as List? ?? const []).length,
            firstSeen: raw['first_seen']?.toString(),
            lastSeen: raw['last_seen']?.toString(),
            confidence: (raw['kind_confidence'] ?? 'proposed').toString(),
          ),
      ],
      subject: (j['subject'] as Map?)?['name']?.toString(),
      subjectMentions: ((j['subject'] as Map?)?['mentions'] as num?)?.toInt() ?? 0,
      agent: j['agent'] is Map
          ? AgentLine(
              (j['agent']['name'] ?? '').toString(),
              [for (final k in (j['agent']['keeps'] as List? ?? const [])) k.toString()],
            )
          : null,
      coMentions: [
        for (final raw in (j['edges'] as List? ?? const []).cast<Map<String, dynamic>>())
          if (raw['type'] == 'co_mentions')
            CoMention(
              raw['from'].toString(),
              raw['to'].toString(),
              (raw['weight'] as num?)?.toInt() ?? 1,
              [for (final c in (raw['claims'] as List? ?? const [])) c.toString()],
              raw['last_cooccurred']?.toString(),
            ),
      ],
      typeRegistry: j['vocabulary'] is Map
          ? TypeRegistry.fromJson((j['vocabulary'] as Map).cast<String, dynamic>())
          : null,
      entities: [
        for (final n in nodes)
          if (n['type'] == 'entity')
            EntityNode(
              n['id'].toString(),
              (n['kind'] ?? '').toString(),
              n['label'].toString(),
              n['role']?.toString(),
              (n['profile'] ?? 'personal').toString(),
              (n['section'] ?? '').toString(),
              n['kind_confidence']?.toString(),
            ),
      ],
      proposals: [
        for (final raw in (j['proposals'] as List? ?? const []).cast<Map<String, dynamic>>())
          Proposal(
            raw['id'].toString(),
            raw['kind']?.toString(),
            raw['label'].toString(),
            (raw['evidence'] ?? '').toString(),
            (raw['status'] ?? 'proposed').toString(),
          ),
      ],
      edges: [
        for (final raw in (j['edges'] as List? ?? const []).cast<Map<String, dynamic>>())
          GraphEdge(
            (raw['from'] ?? '').toString(),
            (raw['to'] ?? '').toString(),
            (raw['type'] ?? '').toString(),
            weight: (raw['weight'] as num?)?.toDouble() ?? 1,
            claims: [for (final c in (raw['claims'] as List? ?? const [])) c.toString()],
            source: raw['source']?.toString(),
            confidence: raw['confidence']?.toString(),
          ),
      ],
      relationLabels: _relationLabels(j),
    )..isDemo = demo;
  }
}

/// Relation type -> display word, read off the resolved vocabulary rather than
/// hard-coded: the relation verbs and the one dashed co-occurrence both name
/// themselves there, so the involvement lens inherits the record's own words.
Map<String, String> _relationLabels(Map<String, dynamic> j) {
  final vocab =
      j['vocabulary'] is Map ? (j['vocabulary'] as Map).cast<String, dynamic>() : null;
  final out = <String, String>{};
  if (vocab == null) return out;
  for (final r in (vocab['relation_types'] as List? ?? const []).cast<Map<String, dynamic>>()) {
    final type = (r['type'] ?? '').toString();
    if (type.isEmpty) continue;
    out[type] = (r['label'] ?? type).toString();
  }
  final co = vocab['cooccurrence'];
  if (co is Map) {
    final type = (co['type'] ?? 'co_mentions').toString();
    out[type] = (co['label'] ?? 'mentioned with').toString();
  }
  return out;
}

String profileLabel(String p) => p == 'business' ? 'Work' : 'Personal';

/// Which tab a page URL asks for, or null when it names none. Map, People,
/// Budget and Untyped use `?tab=`; the involvement lens uses `?view=involves`
/// (its `?select=<id>` rides alongside). One place, so a new tab is one line.
int? tabFromQuery(Map<String, String> query) {
  if (query['view'] == 'involves') return 4;
  switch (query['tab']) {
    case 'budget':
      return 2;
    case 'people':
      return 1;
    case 'untyped':
      return 3;
  }
  return null;
}

/// A claim's source, as short as it can be while staying checkable: the line number.
/// The file is named once per panel instead of once per claim — forty repeats of the
/// same filename is a wall, not provenance.
String lineRef(String source) {
  if (source.isEmpty) return '';
  final parts = source.split(':');
  final name = parts.first.split('/').last;
  if (parts.length < 2 || parts.last.trim().isEmpty) return name;
  return '·${parts.last.trim()}';
}

String money(num v, {int dec = 2}) {
  final neg = v < 0;
  final s = v.abs().toStringAsFixed(dec);
  final p = s.split('.');
  final head = p[0];
  final b = StringBuffer();
  for (var i = 0; i < head.length; i++) {
    if (i > 0 && (head.length - i) % 3 == 0) b.write(',');
    b.write(head[i]);
  }
  final tail = p.length > 1 ? '.${p[1]}' : '';
  return '${neg ? '-' : ''}\$$b$tail';
}

// ── shell ────────────────────────────────────────────────────────────────────
class SourceDoc {
  final String url;
  final String title;
  final String kind;
  final String text;
  final String? error;
  SourceDoc({
    required this.url,
    required this.title,
    required this.kind,
    required this.text,
    required this.error,
  });

  bool get ok => error == null && text.trim().isNotEmpty;

  static Future<Map<String, SourceDoc>> load({bool demo = false, Uri? record}) async {
    String? raw;
    if (demo) {
      try {
        raw = await rootBundle.loadString('data/sources.sample.json');
      } catch (_) {
        return {};
      }
    } else {
      raw = await fetchText(
          (record ?? recordUri('sources.json') ?? GraphData.pageUri.resolve('sources.json')).toString());
      if (raw == null || raw.length < 40) return {};
    }
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final items = (j['items'] as Map?) ?? {};
      final out = <String, SourceDoc>{};
      items.forEach((k, v) {
        final m = (v as Map).cast<String, dynamic>();
        out['$k'] = SourceDoc(
          url: '$k',
          title: (m['title'] ?? '').toString(),
          kind: (m['kind'] ?? '').toString(),
          text: (m['text'] ?? '').toString(),
          error: m['error']?.toString(),
        );
      });
      return out;
    } catch (_) {
      return {};
    }
  }
}

class Shell extends StatefulWidget {
  /// `showSetup` exists for tests and for embedding: the real app asks for first-run
  /// setup, while a test asserts the map's own behaviour without writing settings.
  final bool showSetup;
  const Shell({super.key, this.showSetup = true});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  int _homeTick = 0;
  late Future<GraphData> _future;
  Map<String, SourceDoc> _sources = {};
  Timer? _poll;
  String? _sig;
  final bool _demo = GraphData.demoRequested;
  bool _sharing = false;
  bool _forceDemo = false;
  String _profile = 'personal';
  late bool _needSetup = widget.showSetup && setupNeeded();
  String? _recordDir;

  /// Built once per app run: the desktop build writes through `dart:io`, the
  /// web build reports unsupported. The store's identity never changes so the
  /// view tree can pass references down without rebuilding it.
  final DecisionStore _decisions = buildDecisionStore();

  @override
  void initState() {
    super.initState();
    final saved = readSettings();
    if (saved['record'] is String) _recordDir = saved['record'] as String;
    // The sources join the same await as the graph, so the first frame that has
    // data also has the sources. Loading them after it made the people view
    // re-lay itself out a moment later, which is a real flicker for a reader and
    // made two captures of the same screen differ.
    _future = () async {
      final graph = await GraphData.load(forceDemo: _forceDemo, record: _recordUri);
      try {
        _sources = await SourceDoc.load(demo: _demo);
      } catch (_) {
        _sources = const {}; // a missing sources file never hides the graph
      }
      return graph;
    }();
    final wantTab = tabFromQuery(GraphData.query);
    if (wantTab != null) {
      _tab = wantTab;
    }
    final wantProfile = GraphData.query['profile'];
    if (wantProfile != null && wantProfile.isNotEmpty) _profile = wantProfile;
    if (!_demo) _poll = Timer.periodic(const Duration(seconds: 30), (_) => _checkVersion());
    _restoreSharing();
  }

  /// The record the wizard chose, when it chose one; otherwise the app falls back
  /// to its normal lookup (env var, working directory, then the harness map).
  Uri? get _recordUri =>
      _recordDir == null ? null : Uri.file('$_recordDir/graph.json');

  /// The server is off unless the owner turned it on; when they did, that
  /// choice is remembered and the server comes back with the app.
  Future<void> _restoreSharing() async {
    try {
      final s = await localWebServer.settings();
      if (s['enabled'] == true) {
        await localWebServer.start();
      }
    } catch (_) {}
    if (mounted) setState(() => _sharing = localWebServer.running);
  }

  Future<void> _openShare() async {
    await showDialog<void>(context: context, builder: (_) => const ShareDialog());
    if (mounted) setState(() => _sharing = localWebServer.running);
  }

  /// Persist a decision and reload the graph so the next draw reflects it.
  /// The reload is what makes the decision "survive": a stale `graph.json`
  /// would still show the proposal, even though the decisions file already
  /// has the row.
  Future<DecisionWrite> _onDecision(Decision entry) async {
    final result = await _decisions.save(entry);
    if (result is DecisionSaved && mounted) {
      setState(() => _future = GraphData.load(forceDemo: _forceDemo, record: _recordUri));
    }
    return result;
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _checkVersion() async {
    final raw = await fetchText(GraphData.pageUri.resolve('app-version.json').toString());
    if (raw == null) return;
    try {
      final v = jsonDecode(raw) as Map<String, dynamic>;
      final sig = (v['views']?['map']?['data_sig'] ?? '').toString();
      if (_sig == null) {
        _sig = sig;
      } else if (_sig != sig) {
        _sig = sig;
        setState(() => _future = GraphData.load());
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_needSetup) {
      return SetupWizard(onDone: (recordDir) {
        setState(() {
          _needSetup = false;
          _recordDir = recordDir;
          _future = GraphData.load(forceDemo: _forceDemo, record: _recordUri);
        });
        SourceDoc.load(demo: _demo, record: _recordUri).then((v) {
          if (mounted) setState(() => _sources = v);
        });
      });
    }
    return FutureBuilder<GraphData>(
      future: _future,
      builder: (context, snap) {
        if (!snap.hasData) {
          return Scaffold(
            body: Center(
              child: snap.hasError
                  ? NoRecordView(
                      reason: snap.error is NoRecordFound ? null : '${snap.error}',
                      onSetup: () => setState(() => _needSetup = true),
                      onDemo: () {
                        setState(() {
                          _forceDemo = true;
                          _future = GraphData.load(forceDemo: true);
                        });
                      },
                    )
                  : const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 1.6, color: T.gold),
                    ),
            ),
          );
        }
        final g = snap.data!;
        final profiles = g.profiles;
        final profile = profiles.contains(_profile)
            ? _profile
            : (profiles.isEmpty ? 'personal' : profiles.first);
        return Scaffold(
          body: Column(
            children: [
              TopBar(
                tab: _tab,
                onTab: (i) => setState(() => _tab = i),
                profiles: profiles,
                profile: profile,
                onProfile: (p) {
                  setState(() {
                    _profile = p;
                    _tab = 0;
                    _homeTick++;
                  });
                  setUrl(p == 'personal' ? '.' : '?profile=$p');
                },
                onHome: () {
                  setState(() {
                    _tab = 0;
                    _homeTick++;
                  });
                  setUrl('.');
                },
                title: (g.meta['title'] ?? 'Mindmap').toString(),
                isDemo: g.isDemo,
                sharing: _sharing,
                onShare: _openShare,
                generated: g.generated,
                onReload: () => setState(() => _future = GraphData.load(forceDemo: _forceDemo)),
              ),
              Expanded(
                child: IndexedStack(
                  index: _tab,
                  children: [
                    MapLens(
                        key: ValueKey('map-$_homeTick'),
                        data: g,
                        profile: profile,
                        sources: _sources,
                        onDecision: _onDecision),
                    PeopleLens(data: g, profile: profile, onDecision: _onDecision),
                    BudgetLens(
                        tx: g.tx,
                        recordSections: [
                          ...g.inLens('budget').where((s) => s.profile == profile)
                        ]),
                    UntypedLens(data: g, profile: profile),
                    InvolvesLens(data: g, profile: profile),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class TopBar extends StatelessWidget {
  final int tab;
  final void Function(int) onTab;
  final VoidCallback onHome;
  final String title;
  final bool isDemo;
  final bool sharing;
  final VoidCallback onShare;
  final String generated;
  final VoidCallback onReload;
  final List<String> profiles;
  final String profile;
  final void Function(String) onProfile;

  const TopBar({
    super.key,
    required this.tab,
    required this.onTab,
    required this.onHome,
    required this.title,
    this.isDemo = false,
    this.sharing = false,
    required this.onShare,
    required this.generated,
    required this.onReload,
    this.profiles = const [],
    this.profile = 'personal',
    this.onProfile = _noProfile,
  });

  static void _noProfile(String _) {}

  @override
  Widget build(BuildContext context) {
    // `generated` is when the graph was built from the record — a property of the
    // data, not of the app. Labelling it "built" made a reader think it was the
    // build they were running; the version lives in the sidebar footer.
    final built = generated.isEmpty
        ? ''
        : 'map built ${generated.split('T').last.substring(0, 5)}';
    // On a narrow window the bar keeps the wordmark, the switch and the tabs; the
    // build time and the record title step aside instead of overflowing.
    final width = MediaQuery.maybeOf(context)?.size.width ?? 1200;
    final narrow = width < 980;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: T.card,
        border: Border(bottom: BorderSide(color: T.line)),
      ),
      child: Row(
        children: [
          // the wordmark is the way home
          InkWell(
            onTap: onHome,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Row(
                children: [
                  Container(
                    width: 16,
                    height: 16,
                    decoration:
                        BoxDecoration(color: T.gold, borderRadius: BorderRadius.circular(4)),
                    child: const Center(
                      child: SizedBox(
                        width: 6,
                        height: 6,
                        child: DecoratedBox(
                            decoration: BoxDecoration(color: T.ink, shape: BoxShape.circle)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text('Mindmap', style: ts(12.5, weight: 600, color: T.ink)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(width: 1, height: 14, color: T.line2),
          const SizedBox(width: 10),
          if (!narrow)
            Flexible(
              child: Text(title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, color: T.muted)),
            ),
          if (isDemo) ...[
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                border: Border.all(color: T.goldWarm.withValues(alpha: 0.45)),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text('demo data', style: ts(9.5, color: T.gold)),
            ),
          ],
          const Spacer(),
          if (profiles.length > 1) ...[
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Segmented(
                  labels: [for (final p in profiles) profileLabel(p)],
                  index: profiles.indexOf(profile).clamp(0, profiles.length - 1),
                  onChanged: (i) => onProfile(profiles[i]),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Segmented(labels: const ['Map', 'People', 'Budget', 'Untyped', 'Involves'], index: tab, onChanged: onTab),
            ),
          ),
          const Spacer(),
          if (sharing) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                border: Border.all(color: T.gold.withValues(alpha: 0.5)),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text('LAN', style: ts(9.5, color: T.gold)),
            ),
            const SizedBox(width: 8),
          ],
          if (!narrow && built.isNotEmpty) Text(built, style: ts(11.5, color: T.faint)),
          const SizedBox(width: 8),
          Builder(builder: (ctx) {
            return InkWell(
              onTap: onShare,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  border: Border.all(color: T.line),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(Icons.lan_outlined, size: 15, color: sharing ? T.gold : T.muted),
              ),
            );
          }),
          const SizedBox(width: 8),
          Builder(builder: (ctx) {
            return InkWell(
              onTap: onReload,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  border: Border.all(color: T.line),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(Icons.refresh_rounded, size: 15, color: T.muted),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class Segmented extends StatelessWidget {
  final List<String> labels;
  final int index;
  final void Function(int) onChanged;
  const Segmented({super.key, required this.labels, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: T.bg,
        border: Border.all(color: T.line),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < labels.length; i++)
            GestureDetector(
              onTap: () => onChanged(i),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == index ? T.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: i == index ? T.line2 : Colors.transparent),
                ),
                child: Text(labels[i],
                    style: ts(12, weight: i == index ? 600 : 500,
                        color: i == index ? T.ink : T.muted)),
              ),
            ),
        ],
      ),
    );
  }
}

// ── map lens ────────────────────────────────────────────────────────────────
class MapLens extends StatefulWidget {
  final GraphData data;
  final String profile;
  final Map<String, SourceDoc> sources;
  final Future<DecisionWrite> Function(Decision) onDecision;
  const MapLens({super.key, required this.data, required this.profile,
      this.sources = const {}, required this.onDecision});
  @override
  State<MapLens> createState() => _MapLensState();
}

class _MapLensState extends State<MapLens> {
  String _q = '';
  int _active = 0;
  int? _page;
  String? _sourceUrl;
  final Map<int, GlobalKey> _keys = {};


  /// Cards are for reading a section; the graph is for seeing which sections lean on
  /// the same document. Same data, two ways in.
  bool _graph = false;
  @override
  void initState() {
    super.initState();
    final want = int.tryParse(GraphData.query['section'] ?? '');
    if (want != null && want >= 0 && want < widget.data.sections.length) {
      _page = want;
      _active = want;
    }
    final src = GraphData.query['source'];
    if (src != null && src.isNotEmpty) _sourceUrl = src;
    _graph = GraphData.query['view'] == 'graph';
  }

  GlobalKey _keyFor(int i) => _keys.putIfAbsent(i, () => GlobalKey());

  void _open(int i) {
    setState(() {
      _page = i;
      _active = i;
    });
    setUrl('?section=$i');
  }

  void _back() {
    setState(() {
      _page = null;
      _sourceUrl = null;
    });
    setUrl('.');
  }

  void _openSource(String url) {
    setState(() => _sourceUrl = url);
    setUrl('?section=${_page ?? 0}&source=${Uri.encodeComponent(url)}');
  }

  void _closeSource() {
    setState(() => _sourceUrl = null);
    setUrl(_page == null ? '.' : '?section=$_page');
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final page = _page;
    final rows = <int>[
      for (var i = 0; i < widget.data.sections.length; i++)
        if (widget.data.sections[i].profile == widget.profile &&
            widget.data.sections[i].lens == 'map')
          i
    ];
    final active = rows.contains(_active) ? _active : (rows.isEmpty ? -1 : rows.first);
    final visible = <int>[
      for (var i = 0; i < widget.data.sections.length; i++)
        if (widget.data.sections[i].profile == widget.profile &&
            widget.data.sections[i].lens == 'map' &&
            (q.isEmpty ||
                widget.data.sections[i].title.toLowerCase().contains(q) ||
                widget.data.sections[i].claims.any((c) => c.text.toLowerCase().contains(q))))
          i
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 220,
          child: Sidebar(
            data: widget.data,
            onQ: (v) => setState(() => _q = v),
            visible: visible,
            rows: rows,
            active: active,
            onGo: _open,
          ),
        ),
        Container(width: 1, color: T.line),
        Expanded(
          child: _sourceUrl != null
              ? SourcePage(
                  url: _sourceUrl!,
                  doc: widget.sources[_sourceUrl!],
                  onBack: _closeSource,
                )
              : page != null
                  ? SectionPage(
                      section: widget.data.sections[page],
                      onBack: _back,
                      onOpenSource: _openSource,
                    )
              : widget.data.inProfile(widget.profile).where((s) => s.lens == 'map').isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.workspaces_outline, size: 22, color: T.faint),
                          const SizedBox(height: 10),
                          Text('Nothing in the ${profileLabel(widget.profile).toLowerCase()} profile yet',
                              style: ts(13, color: T.muted)),
                          const SizedBox(height: 4),
                          Text('Sections appear here once the record has them.',
                              style: ts(11.5, color: T.faint)),
                        ],
                      ),
                    )
                  : LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth > 1180
                  ? 3
                  : (constraints.maxWidth > 780 ? 2 : 1);
              if (_graph) {
                return Column(children: [
                  LensBar(
                    title: 'Map',
                    count: '${visible.length} sections',
                    right: viewChips(
                        cards: false,
                        onCards: () => setState(() => _graph = false),
                        onGraph: () {}),
                  ),
                  Expanded(
                    child: _MapGraph(
                  data: widget.data,
                  visible: visible,
                      onOpen: _open,
                      onCards: () => setState(() => _graph = false),
                    ),
                  ),
                ]);
              }
              return Column(children: [
                LensBar(
                  title: 'Map',
                  count: '${visible.length} sections',
                  right: viewChips(
                      cards: true,
                      onCards: () {},
                      onGraph: () => setState(() => _graph = true)),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 48),
                    children: [
                      _Masonry(
                    columns: cols,
                    gap: 12,
                    children: [
                      for (final i in visible)
                        SectionBlock(
                          key: _keyFor(i),
                          section: widget.data.sections[i],
                          onFocus: () => setState(() => _active = i),
                          onOpen: () => _open(i),
                          onOpenSource: _openSource,
                        ),
                    ],
                  ),
                      const SizedBox(height: 14),
                      Text(
                        'A view over records, never the register. Every claim carries the line it came from.',
                        style: ts(10.5, color: T.faint),
                      ),
                    ],
                  ),
                ),
              ]);
            },
          ),
        ),
      ],
    );
  }
}


/// The app's colours, handed to the cartography so that file stays generic.
CartoTheme get cartoTheme => CartoTheme(
      bg: T.bg,
      card: T.card,
      gold: T.gold,
      ink: T.ink,
      body: T.body,
      faint: T.faint,
      muted: T.muted,
      line: T.line,
      text: (size, {FontWeight? weight, Color? color}) => ts(
        size,
        weight: weight?.value ?? 400,
        color: color ?? T.body,
      ),
    );

/// People as a map: nodes sized by how often the record names them, lines where one
/// claim named two of them.
class _PeopleGraph extends StatelessWidget {
  final List<Person> people;
  final int total;
  final List<CoMention> links;
  final void Function(String) onOpen;
  final TypeRegistry? registry;
  final Future<DecisionWrite> Function(Decision) onDecision;
  const _PeopleGraph({
    required this.people,
    required this.total,
    required this.links,
    required this.onOpen,
    this.registry,
    required this.onDecision,
  });

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
        child: Row(children: [
          Text('$total people · node size = times named', style: ts(11, color: T.faint)),
          const Spacer(),
          Text(
            links.isEmpty
                ? 'no two people share a claim yet'
                : 'a line = two names in one claim; thicker = more claims',
            style: ts(10, color: T.faint),
          ),
        ]),
      ),
      Expanded(
        child: Cartography(
          registry: registry,
          nodes: [
            for (final p in people)
              CartoNode(
                id: p.id,
                label: p.name,
                sub: p.role.isEmpty ? '${p.mentions}× named' : p.shortRole,
                weight: p.mentions.toDouble(),
                kind: 'person',
                confidence: p.confidence,
              ),
          ],
          edges: [
            for (final l in links)
              if (people.any((p) => p.id == l.a) && people.any((p) => p.id == l.b))
                CartoEdge(l.a, l.b, weight: l.weight.toDouble()),
          ],
          theme: cartoTheme,
          onOpen: onOpen,
          caption: '',
          legend: [(kindLabel(registry, 'person'), 'person')],
          initialSelected: GraphData.query['select'],
          inspector: (node) {
            final p = people.firstWhere((x) => x.id == node.id, orElse: () => people.first);
            final lines = [
              for (final l in links)
                if (l.other(p.id) != null) l
            ]..sort((a, b) => b.weight.compareTo(a.weight));
            // The kind to confirm as defaults to "person" because that is the
            // heuristic's read. The owner can change it in the dialog.
            final slot = ProposalSlot(p.id, 'person', p.name);
            return NodeInspector(
              rows: [
                ('named', '${p.mentions} ${p.mentions == 1 ? 'time' : 'times'}'),
                ('last mentioned', p.lastSeen ?? 'no dated mention'),
                if (p.aliases.isNotEmpty) ('also', p.aliases.join(' · ')),
              ],
              note: p.shortRole,
              relations: [
                for (final l in lines)
                  (
                    people.firstWhere((x) => x.id == l.other(p.id), orElse: () => p).name,
                    '${l.weight} ${l.weight == 1 ? 'shared claim' : 'shared claims'}'
                  ),
              ],
              actions: [
                ('Open page', () => onOpen(p.id)),
                ('Copy link', () => _copy('?tab=people&person=${p.id}')),
              ],
              confidence: p.confidence,
              proposal: slot,
              onConfirm: (kind) async {
                final messenger = ScaffoldMessenger.maybeOf(context);
                final w = await onDecision(Decision(
                  id: p.id,
                  kind: kind,
                  decision: 'confirmed',
                  at: _nowIso(),
                ));
                return _showAfterMessenger(messenger, w, 'confirmed', kind ?? 'person');
              },
              onReject: () async {
                final messenger = ScaffoldMessenger.maybeOf(context);
                final w = await onDecision(Decision(
                  id: p.id,
                  kind: 'person',
                  decision: 'rejected',
                  at: _nowIso(),
                ));
                return _showAfterMessenger(messenger, w, 'rejected', null);
              },
            );
          },
          emptyNote: 'Nothing matches that filter',
        ),
      ),
    ]);
  }
}

/// Stamped in the decisions file at the moment the user tapped Confirm or
/// Reject; the builder does not parse it, but the file is auditable.
String _nowIso() {
  final d = DateTime.now().toUtc();
  return d.toIso8601String();
}

/// Surface the result of a decision without throwing — the inspector stays
/// open either way, and a failed write on the web build tells the owner where
/// the desktop build lives. The messenger is captured before the await so the
/// BuildContext is never read after the async gap; the analyzer trusts it.
Future<void> _showAfterMessenger(ScaffoldMessengerState? messenger,
    DecisionWrite w, String kind, String? pickedKind) async {
  if (messenger == null) return;
  final body = switch (w) {
    DecisionSaved() => switch (kind) {
        'confirmed' => 'Confirmed · next build will mark it as ${pickedKind ?? 'stated'}.',
        'rejected' => 'Rejected · next build will drop it.',
        _ => 'Saved.',
      },
    DecisionUnsupported(:final hint) => hint,
  };
  messenger.showSnackBar(SnackBar(
    content: Text(body, style: ts(12, color: T.ink)),
    backgroundColor: T.card,
    behavior: SnackBarBehavior.floating,
    duration: const Duration(seconds: 4),
  ));
}

/// Sections as a map: sized by claim count, joined where they cite the same document.
class _MapGraph extends StatelessWidget {
  final GraphData data;
  final List<int> visible;
  final void Function(int) onOpen;
  final VoidCallback onCards;
  const _MapGraph(
      {required this.data, required this.visible, required this.onOpen, required this.onCards});

  int _sectionIndex(String sectionId) =>
      int.tryParse(sectionId.replaceAll(RegExp(r'\D'), '')) ?? -1;

  /// Marked entities whose declared kind keeps them in the map; an entity the
  /// record leaves untyped belongs to the Untyped review, not to this drawing.
  List<EntityNode> get _entities => [
        for (final e in data.entities)
          if (e.kind.isNotEmpty && visible.contains(_sectionIndex(e.section))) e
      ];

  List<CartoEdge> get _links {
    final byUrl = <String, List<int>>{};
    for (final i in visible) {
      for (final src in data.sections[i].sources) {
        final url = src['url'] ?? '';
        if (url.isEmpty) continue;
        byUrl.putIfAbsent(url, () => []).add(i);
      }
    }
    final weight = <String, int>{};
    for (final rows in byUrl.values) {
      for (var a = 0; a < rows.length; a++) {
        for (var b = a + 1; b < rows.length; b++) {
          final key = '${rows[a]}|${rows[b]}';
          weight[key] = (weight[key] ?? 0) + 1;
        }
      }
    }
    return [
      for (final entry in weight.entries)
        CartoEdge(entry.key.split('|')[0], entry.key.split('|')[1],
            weight: entry.value.toDouble()),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final links = _links;
    final entities = _entities;
    final entityById = {for (final e in entities) e.id: e};

    final entityKinds = <String>{
      for (final i in visible)
        if (data.sections[i].kind != null && data.sections[i].kind!.isNotEmpty)
          data.sections[i].kind!,
      for (final e in entities) e.kind,
    };
    final legend = <(String, String)>[('section', 'section')];
    for (final k in entityKinds) {
      legend.add((kindLabel(data.typeRegistry, k), k));
    }

    final nodes = <CartoNode>[
      for (final i in visible)
        CartoNode(
          id: '$i',
          label: data.sections[i].label,
          sub: '${data.sections[i].claims.length} claims · §${data.sections[i].n}',
          weight: data.sections[i].claims.length.toDouble(),
          kind: data.sections[i].kind ?? 'section',
          confidence: data.sections[i].kindConfidence,
        ),
      for (final e in entities)
        CartoNode(
          id: e.id,
          label: e.label,
          sub: e.role != null ? '${kindLabel(data.typeRegistry, e.kind)} · ${e.role}' : kindLabel(data.typeRegistry, e.kind),
          weight: 1,
          kind: e.kind,
          confidence: e.confidence,
        ),
    ];
    final edges = <CartoEdge>[
      ...links,
      for (final e in entities)
        CartoEdge(e.id, '${_sectionIndex(e.section)}', weight: 1),
    ];

    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
        child: Row(children: [
          Text('${visible.length} sections${entities.isEmpty ? '' : ' · ${entities.length} entities'} · node size = claims',
              style: ts(11, color: T.faint)),
          const Spacer(),
          Text(
            links.isEmpty
                ? 'no two sections cite the same document'
                : 'a line = both sections cite the same document',
            style: ts(10, color: T.faint),
          ),
          const SizedBox(width: 12),
          viewChips(cards: false, onCards: onCards, onGraph: () {}),
        ]),
      ),
      Expanded(
        child: Cartography(
          registry: data.typeRegistry,
          nodes: nodes,
          edges: edges,
          theme: cartoTheme,
          onOpen: (id) {
            final i = int.tryParse(id);
            if (i != null) onOpen(i);
          },
          caption: '',
          legend: legend,
          initialSelected: GraphData.query['select'],
          inspector: (node) {
            final i = int.tryParse(node.id);
            if (i != null) {
              final sec = data.sections[i];
              final kept = data.agent != null && data.agent!.keepsSection(sec.n);
              return NodeInspector(
                rows: [
                  ('section', '§${sec.n} · ${sec.lens}'),
                  ('claims', '${sec.claims.length}'),
                  ('documents', '${sec.sources.length} cited'),
                  if (kept) ('kept by', data.agent!.name),
                ],
                note: '',
                confidence: sec.kindConfidence,
                relations: [
                  for (final src in sec.sources) (src['label'] ?? 'source', 'cited'),
                ],
                actions: [
                  ('Open section', () => onOpen(i)),
                  ('Copy link', () => _copy('?section=${sec.n}')),
                ],
              );
            }
            final e = entityById[node.id]!;
            return NodeInspector(
              rows: [
                ('kind', kindLabel(data.typeRegistry, e.kind)),
                ('in section', '§${data.sectionById(e.section)?.n ?? ''}'),
                if (e.role != null) ('role', e.role!),
              ],
              note: e.label,
              confidence: e.confidence,
              relations: const [],
              actions: [
                ('Open section', () => onOpen(_sectionIndex(e.section))),
                ('Copy link', () => _copy('?section=${data.sectionById(e.section)?.n ?? ''}')),
              ],
            );
          },
          emptyNote: 'Nothing in this profile yet',
        ),
      ),
    ]);
  }
}

void _copy(String text) {
  Clipboard.setData(ClipboardData(text: text));
}

/// What a clicked node expands into: the facts the record holds about it, the things it
/// is tied to, and the few actions that make sense on it.
/// One confirm/reject-able proposal attached to a node. Both fields are the
/// proposal's own: a person detected heuristically has `kind: "person"`, an
/// unmarked entity marker has `kind: null`. The dialog reuses the same kind
/// selector either way.
class ProposalSlot {
  final String id;
  final String? proposedKind;
  final String label;
  const ProposalSlot(this.id, this.proposedKind, this.label);
}

class NodeInspector extends StatefulWidget {
  final List<(String, String)> rows;
  final String note;
  final List<(String, String)> relations;
  final List<(String, VoidCallback)> actions;

  /// The typing confidence, shown as a badge above the rows when the node is
  /// typed (or proposed). Null for structural nodes the view types itself.
  final String? confidence;

  /// When set and the node is `proposed`, the inspector renders Confirm and
  /// Reject buttons. The callbacks do the actual persistence; the dialog is
  /// only the picker for the kind to confirm as.
  final ProposalSlot? proposal;

  /// Called with the chosen kind (or the proposal's original kind when the
  /// user just taps Confirm with the default). The parent persists, then
  /// reloads the graph so the next draw reflects the new state.
  final Future<void> Function(String? kind)? onConfirm;

  /// Called when the user rejects the proposal. Same contract: persist, then
  /// reload. A rejection does not need a kind.
  final Future<void> Function()? onReject;

  const NodeInspector({
    super.key,
    required this.rows,
    required this.relations,
    required this.actions,
    this.note = '',
    this.confidence,
    this.proposal,
    this.onConfirm,
    this.onReject,
  });

  @override
  State<NodeInspector> createState() => NodeInspectorState();
}

class NodeInspectorState extends State<NodeInspector> {
  bool _busy = false;
  String? _lastResult;

  Future<void> _confirm() async {
    final proposal = widget.proposal;
    final onConfirm = widget.onConfirm;
    if (proposal == null || onConfirm == null) return;
    final picked = await _pickKind(context, proposal.proposedKind);
    if (picked == null) return; // cancelled
    setState(() => _busy = true);
    try {
      await onConfirm(picked.kind);
      if (!mounted) return;
      setState(() => _lastResult = 'confirmed · ${picked.kind}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() async {
    final onReject = widget.onReject;
    if (onReject == null) return;
    setState(() => _busy = true);
    try {
      await onReject();
      if (!mounted) return;
      setState(() => _lastResult = 'rejected · saved locally');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showDecision = widget.proposal != null && widget.confidence == 'proposed';
    final allActions = <(String, VoidCallback)>[
      ...widget.actions,
      if (showDecision && !_busy && widget.onConfirm != null)
        ('Confirm', _confirm),
      if (showDecision && !_busy && widget.onReject != null)
        ('Reject', _reject),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (widget.confidence != null) ...[
          ConfidenceBadge(confidence: widget.confidence!),
          const SizedBox(height: 8),
        ],
        if (widget.note.isNotEmpty) ...[
          Text(widget.note, style: ts(11.5, color: T.muted, height: 1.4)),
          const SizedBox(height: 10),
        ],
        for (final (k, v) in widget.rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [
              SizedBox(width: 92, child: Text(k, style: ts(10, color: T.faint))),
              Expanded(child: Text(v, style: ts(11.5, color: T.body))),
            ]),
          ),
        if (widget.relations.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('TIED TO', style: ts(9.5, weight: 600, color: T.faint, track: 0.8)),
          const SizedBox(height: 5),
          for (final (label, how) in widget.relations)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(children: [
                Container(width: 3, height: 3, color: T.gold),
                const SizedBox(width: 7),
                Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(11.5, color: T.body))),
                Text(how, style: ts(9.5, color: T.faint)),
              ]),
            ),
        ],
        if (_lastResult != null) ...[
          const SizedBox(height: 10),
          Text(_lastResult!, style: ts(10.5, color: T.muted)),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (label, tap) in allActions)
            InkWell(
              onTap: tap,
              borderRadius: BorderRadius.circular(4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: T.gold.withValues(alpha: 0.14),
                  border: Border.all(color: T.gold.withValues(alpha: 0.55)),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(label, style: ts(10.5, weight: 600, color: T.gold)),
              ),
            ),
        ]),
      ]),
    );
  }
}

/// Open a dialog asking which kind to confirm as. Returns the chosen kind, or
/// null when the user cancels. The dialog defaults to the kind the heuristic
/// proposed (a person stays a person unless the owner says otherwise).
Future<_PickedKind?> _pickKind(BuildContext context, String? proposed) async {
  final controller = TextEditingController(text: proposed ?? '');
  final kinds = <String>{'person', 'organisation', 'obligation', 'money',
                          'asset', 'place'};
  return showDialog<_PickedKind>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Confirm the type'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('The kind to confirm as. Pick one, or type your own.'),
        const SizedBox(height: 12),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final k in kinds)
            ChoiceChip(
              label: Text(k),
              selected: controller.text == k,
              onSelected: (sel) {
                if (sel) controller.text = k;
              },
            ),
        ]),
        const SizedBox(height: 12),
        TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'kind'),
          autofocus: true,
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(null), child: const Text('Cancel')),
        TextButton(
          onPressed: () {
            final v = controller.text.trim();
            if (v.isEmpty) return;
            Navigator.of(ctx).pop(_PickedKind(v));
          },
          child: const Text('Confirm'),
        ),
      ],
    ),
  );
}

class _PickedKind {
  final String kind;
  const _PickedKind(this.kind);
}

/// Balanced columns: each block goes to the currently shortest column, so a tall
/// card does not leave a gap under it. No package, no fixed row heights.
class _Masonry extends StatelessWidget {
  final int columns;
  final double gap;
  final List<Widget> children;
  const _Masonry({required this.columns, required this.gap, required this.children});

  static double _weight(Widget w) {
    if (w is! SectionBlock) return 1;
    final sec = w.section;
    var lines = 0.0;
    for (final c in sec.claims) {
      lines += 1 + (c.text.length / 74).ceil();
    }
    return 3.4 + lines + (sec.sources.isEmpty ? 0 : 1.6);
  }

  @override
  Widget build(BuildContext context) {
    if (columns <= 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final c in children) Padding(padding: EdgeInsets.only(bottom: gap), child: c),
        ],
      );
    }
    final cols = List.generate(columns, (_) => <Widget>[]);
    final heights = List<double>.filled(columns, 0);
    for (final child in children) {
      var shortest = 0;
      for (var i = 1; i < columns; i++) {
        if (heights[i] < heights[shortest]) shortest = i;
      }
      cols[shortest].add(child);
      heights[shortest] += _weight(child);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < columns; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final c in cols[i]) Padding(padding: EdgeInsets.only(bottom: gap), child: c),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class Sidebar extends StatelessWidget {
  final GraphData data;
  final void Function(String) onQ;
  final List<int> visible;
  final List<int> rows;
  final int active;
  final void Function(int) onGo;

  const Sidebar({
    super.key,
    required this.data,
    required this.onQ,
    required this.visible,
    required this.rows,
    required this.active,
    required this.onGo,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: T.card,
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: TextField(
              onChanged: onQ,
              style: ts(12.5, color: T.ink),
              cursorHeight: 14,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: T.bg,
                hintText: 'Filter',
                hintStyle: ts(12.5, color: T.faint),
                prefixIcon: const Icon(Icons.search_rounded, size: 14, color: T.faint),
                prefixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 0),
                contentPadding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: T.line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: T.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: const BorderSide(color: T.gold),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                Text('SECTIONS', style: ts(10, weight: 600, color: T.faint, track: 0.7)),
                const Spacer(),
                if (visible.length != rows.length)
                  Text('${visible.length} of ${rows.length}',
                      style: ts(9.5, color: T.gold)),
                if (data.agent != null && data.agent!.keeps.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text('${data.agent!.name} keeps ${data.agent!.keepsLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: ts(9, color: T.faint)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, k) {
                final i = rows[k];
                final s = data.sections[i];
                final on = i == active;
                final dim = !visible.contains(i);
                return Opacity(
                  opacity: dim ? 0.32 : 1,
                  child: InkWell(
                    onTap: () => onGo(i),
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(5, 4, 5, 4),
                      margin: const EdgeInsets.symmetric(vertical: 1),
                      decoration: BoxDecoration(
                        color: on ? T.surface : Colors.transparent,
                        borderRadius: BorderRadius.circular(5),
                        border: data.agent != null && data.agent!.keepsSection(s.n)
                            ? Border(left: BorderSide(color: T.gold.withValues(alpha: 0.8), width: 2))
                            : null,
                      ),
                      child: Text(
                        s.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(12, color: on ? T.ink : T.body,
                            weight: on ? 500 : 400),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
            // the build that is running, not a hash of the record: the hash told
            // nobody which version of the app they were looking at
            child: Tooltip(
              message: 'record $appVersion+$appBuild',
              child: Text('v$appVersion+$appBuild',
                  style: ts(9.5, color: T.faint, track: 0.3)),
            ),
          ),
        ],
      ),
    );
  }
}

/// One section, full record. Cards are summaries; this is the thing they point at.
class SectionPage extends StatelessWidget {
  final SectionData section;
  final VoidCallback onBack;
  final void Function(String) onOpenSource;
  const SectionPage({
    super.key,
    required this.section,
    required this.onBack,
    required this.onOpenSource,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 18, 28, 64),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: InkWell(
            onTap: onBack,
            child: Text('Back to the map', style: ts(11.5, color: T.gold)),
          ),
        ),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(section.label,
                  style: ts(23, weight: 600, color: T.gold, height: 1.25)),
              const SizedBox(height: 10),
              if (section.sources.isNotEmpty)
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    for (final src in section.sources)
                      InkWell(
                        onTap: () => onOpenSource(src['url']!),
                        child: Text(src['label']!.replaceAll('**', ''),
                            style: ts(11.5, color: T.gold)),
                      ),
                  ],
                ),
              const SizedBox(height: 14),
              Container(height: 1, color: T.line2),
              for (final c in section.claims)
                Padding(
                  padding: EdgeInsets.fromLTRB(c.depth > 0 ? 20 : 0, 9, 0, 9),
                  child: SelectableText(
                    c.text,
                    style: ts(c.depth > 0 ? 12.5 : 13.5,
                        color: c.depth > 0 ? T.muted : T.body, height: 1.5),
                  ),
                ),
              const SizedBox(height: 14),
              InkWell(
                onTap: onBack,
                child: Text('Back to the map', style: ts(11.5, color: T.gold)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}


/// The source itself, read inside the app. The original stays one click away,
/// but it is not the only way in — private Notion pages refuse framing, so the
/// text is fetched server-side and rendered here.
class SourcePage extends StatelessWidget {
  final String url;
  final SourceDoc? doc;
  final VoidCallback onBack;
  const SourcePage({super.key, required this.url, required this.doc, required this.onBack});

  String get _kindLabel {
    if (url.contains('notion')) return 'Notion page';
    if (url.contains('docs.google.com')) return 'Google Doc';
    return 'Source';
  }

  List<Widget> _body(BuildContext context, String text) {
    final out = <Widget>[];
    var inCode = false;
    for (final raw in text.split('\n')) {
      final line = raw.trimRight();
      if (line.trimLeft().startsWith('```')) {
        inCode = !inCode;
        continue;
      }
      if (inCode) {
        out.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: SelectableText(line,
              style: ts(11, color: T.body, height: 1.5, mono: true)),
        ));
        continue;
      }
      if (line.isEmpty) {
        out.add(const SizedBox(height: 8));
        continue;
      }
      if (line.startsWith('| ')) {
        out.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(line, style: ts(11, color: T.muted, mono: true)),
          ),
        ));
        continue;
      }
      final heading = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(line);
      if (heading != null) {
        final level = heading.group(1)!.length;
        out.add(Padding(
          padding: EdgeInsets.only(top: level == 1 ? 16 : 12, bottom: 4),
          child: Text(heading.group(2)!,
              style: ts(level == 1 ? 17 : (level == 2 ? 14.5 : 13),
                  weight: 600, color: T.gold, height: 1.3)),
        ));
        continue;
      }
      if (line.startsWith('- ') || line.startsWith('[ ] ') || line.startsWith('[x] ')) {
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 0, 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('•  ', style: ts(13, color: T.faint)),
              Expanded(
                child: SelectableText(line.length > 2 ? line.substring(2) : line,
                    style: ts(13, color: T.body, height: 1.55)),
              ),
            ],
          ),
        ));
        continue;
      }
      final num = RegExp(r'^(\d+)\.\s+(.*)$').firstMatch(line);
      if (num != null) {
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 0, 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 20, child: Text('${num.group(1)}.', style: ts(12, color: T.faint))),
              Expanded(
                child: SelectableText(num.group(2)!,
                    style: ts(13, color: T.body, height: 1.55)),
              ),
            ],
          ),
        ));
        continue;
      }
      out.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: SelectableText(line, style: ts(13, color: T.body, height: 1.55)),
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final d = doc;
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 18, 28, 64),
      children: [
        Row(
          children: [
            InkWell(
              onTap: onBack,
              child: Text('Back', style: ts(11.5, color: T.gold)),
            ),
            const SizedBox(width: 14),
            Text(_kindLabel, style: ts(10, weight: 600, color: T.faint, track: 0.7)),
            const Spacer(),
            InkWell(
              onTap: () => openExternal(url),
              child: Text(url.contains('notion') ? 'Open in Notion' : 'Open original',
                  style: ts(11, color: T.muted)),
            ),
          ],
        ),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d == null ? _kindLabel : (d.title.isEmpty ? _kindLabel : d.title),
                  style: ts(21, weight: 600, color: T.ink, height: 1.3)),
              const SizedBox(height: 6),
              SelectableText(url, style: ts(9.5, color: T.faint)),
              const SizedBox(height: 14),
              Container(height: 1, color: T.line2),
              const SizedBox(height: 10),
              if (d == null)
                Text('Source text not fetched yet.', style: ts(12.5, color: T.muted))
              else if (!d.ok)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.error == null
                            ? 'This source returned no text.'
                            : 'Could not fetch this source: ${d.error}',
                        style: ts(12.5, color: T.neg)),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () => openExternal(url),
                      child: Text('Open the original instead', style: ts(12, color: T.gold)),
                    ),
                  ],
                )
              else
                ..._body(context, d.text),
            ],
          ),
        ),
      ],
    );
  }
}

/// A card is a summary: the first claims, then the way into the page.
class SectionBlock extends StatelessWidget {
  final SectionData section;
  final VoidCallback onFocus;
  final VoidCallback onOpen;
  final void Function(String) onOpenSource;
  const SectionBlock({
    super.key,
    required this.section,
    required this.onFocus,
    required this.onOpen,
    required this.onOpenSource,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(T.rS),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        decoration: BoxDecoration(
          color: T.card,
          borderRadius: BorderRadius.circular(T.rS),
          border: Border.all(color: T.goldWarm.withValues(alpha: 0.22)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(section.label,
                style: ts(14.5, weight: 600, color: T.gold)),
            const SizedBox(height: 8),
            for (final c in section.claims.take(3))
              Padding(
                padding: EdgeInsets.fromLTRB(c.depth > 0 ? 16 : 0, 5, 0, 5),
                child: Text(
                  c.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ts(c.depth > 0 ? 11.5 : 12.5,
                      color: c.depth > 0 ? T.muted : T.body, height: 1.45),
                ),
              ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final src in section.sources)
                  InkWell(
                    onTap: () => onOpenSource(src['url']!),
                    child: Text(src['label']!.replaceAll('**', ''),
                        style: ts(10.5, color: T.gold)),
                  ),
                Text(section.claims.length > 3 ? 'View more' : 'Open page',
                    style: ts(10.5, color: T.muted)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── first-run setup ─────────────────────────────────────────────────────────
/// First use asks three things about the *skill*, not the app: where the record
/// lives, which harness keeps it in step, and how it should behave. It writes the
/// skill and builders into that harness and remembers the answers; it never
/// invents a record, and it never asks about the owner's life.
class SetupWizard extends StatefulWidget {
  final void Function(String recordDir) onDone;
  const SetupWizard({super.key, required this.onDone});
  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  late final SetupPlan _defaults = defaultPlan();
  late final TextEditingController _record = TextEditingController(text: _defaults.recordDir);
  late final TextEditingController _harness = TextEditingController(text: _defaults.harnessDir);
  late bool _installSkill = _defaults.installSkill;
  late String _bank = _defaults.bank;
  late bool _rebuild = _defaults.rebuildOnOpen;
  late bool _lan = _defaults.serveLan;
  bool _busy = false;
  String? _error;
  String? _prompt;

  @override
  void dispose() {
    _record.dispose();
    _harness.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await applySetup(SetupPlan(
      recordDir: _record.text.trim(),
      harnessDir: _harness.text.trim(),
      installSkill: _installSkill,
      rebuildOnOpen: _rebuild,
      serveLan: _lan,
      bank: _bank,
    ));
    if (!mounted) return;
    if (result.ok) {
      // The last step is not "done": it is the message the person sends their
      // agent, so setup ends in a conversation rather than an empty map.
      setState(() {
        _busy = false;
        _prompt = setupPrompt(
          recordDir: _record.text.trim(),
          harnessDir: _harness.text.trim(),
          money: _bank == 'on',
        );
      });
    } else {
      setState(() {
        _busy = false;
        _error = result.error;
      });
    }
  }

  Widget _promptPage() {
    final text = _prompt!;
    return Scaffold(
      backgroundColor: T.bg,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('One more step — set up with your agent',
                    style: ts(20, weight: 600, color: T.ink)),
                const SizedBox(height: 8),
                Text(
                  'The map starts as a conversation, not an empty page. Send this to your '
                  'agent: it already holds what it knows about you, drafts the first version, '
                  'and asks you what is wrong before anything is drawn.',
                  style: ts(12.5, color: T.muted, height: 1.5),
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: T.card,
                    border: Border.all(color: T.border),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SelectableText(text,
                      style: ts(12, color: T.ink, height: 1.5, mono: true)),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  FilledButton(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (mounted) {
                        setState(() => _error = 'Copied — paste it to your agent');
                      }
                    },
                    child: Text('Copy the message', style: ts(12.5)),
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: () => widget.onDone(_record.text.trim()),
                    child: Text('Open the map', style: ts(12.5, color: T.gold)),
                  ),
                ]),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: ts(12, color: T.muted)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_prompt != null) return _promptPage();
    return Scaffold(
      backgroundColor: T.bg,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Container(
                    width: 18,
                    height: 18,
                    decoration:
                        BoxDecoration(color: T.gold, borderRadius: BorderRadius.circular(4)),
                  ),
                  const SizedBox(width: 10),
                  Text('Mindmap', style: ts(13, weight: 600, color: T.ink)),
                ]),
                const SizedBox(height: 18),
                Text('Set up your map', style: ts(22, weight: 600, color: T.ink)),
                const SizedBox(height: 6),
                Text(
                  'Four answers about the skill that keeps this map in step. The app reads the '
                  'map; the agent writes it. Nothing here is about your records themselves.',
                  style: ts(12.5, color: T.muted, height: 1.5),
                ),
                const SizedBox(height: 20),
                _field(
                  label: 'WHERE THE RECORD LIVES',
                  hint: 'folder holding record.md and graph.json',
                  controller: _record,
                ),
                const SizedBox(height: 14),
                _field(
                  label: 'WHICH HARNESS KEEPS IT',
                  hint: 'agent home holding skills/ and scripts/',
                  controller: _harness,
                ),
                const SizedBox(height: 16),
                Text('MONEY IN THE MAP', style: ts(10.5, weight: 600, color: T.muted)),
                const SizedBox(height: 6),
                Segmented(
                  labels: const ['No bank', 'Money in the map'],
                  index: _bank == 'on' ? 1 : 0,
                  onChanged: (i) => setState(() => _bank = i == 1 ? 'on' : 'off'),
                ),
                const SizedBox(height: 6),
                Text(
                  _bank == 'on'
                      ? 'Your agent gets the transactions however it can — a statement export, '
                          'a signed-in session, an aggregator — and writes one ledger. This app '
                          'reads that ledger and holds no bank credentials. Nothing is '
                          'estimated: a missing figure stays blank.'
                      : 'Off. The Budget tab says no bank is connected, and no money data is '
                          'collected or drawn. Turn it on only if you want it.',
                  style: ts(11, color: T.faint, height: 1.45),
                ),
                const SizedBox(height: 14),
                _toggle(
                  'Install the skill and builder in that harness',
                  _installSkill,
                  (v) => setState(() => _installSkill = v),
                ),
                _toggle(
                  'Build the map when the app opens',
                  _rebuild,
                  (v) => setState(() => _rebuild = v),
                ),
                _toggle(
                  'Serve the map on the local network (off by default)',
                  _lan,
                  (v) => setState(() => _lan = v),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(_error!, style: ts(12, color: T.warn)),
                ],
                const SizedBox(height: 20),
                Row(children: [
                  InkWell(
                    onTap: _busy ? null : _apply,
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      decoration: BoxDecoration(
                        color: T.gold,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(_busy ? 'Setting up…' : 'Continue',
                          style: ts(12.5, weight: 600, color: T.ink)),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    child: Text('Settings are kept beside the app, never in the record.',
                        style: ts(10.5, color: T.faint)),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field({
    required String label,
    required String hint,
    required TextEditingController controller,
  }) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: ts(9.5, weight: 600, color: T.faint, track: 0.8)),
      const SizedBox(height: 6),
      TextField(
        controller: controller,
        style: ts(12.5, color: T.ink),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: T.card,
          hintText: hint,
          hintStyle: ts(12, color: T.faint),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: T.line2)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: T.line2)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: T.gold)),
        ),
      ),
    ]);
  }

  Widget _toggle(String label, bool value, void Function(bool) onChanged) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: value ? T.gold : Colors.transparent,
              border: Border.all(color: value ? T.gold : T.line2),
              borderRadius: BorderRadius.circular(3),
            ),
            child: value ? const Icon(Icons.check, size: 11, color: T.ink) : null,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: ts(12, color: T.body))),
        ]),
      ),
    );
  }
}


/// One page per person, built only from claims that name them. The record gives
/// the name and the role; every line under it is a claim with its own source.
class PeopleLens extends StatefulWidget {
  final GraphData data;
  final String profile;
  final Future<DecisionWrite> Function(Decision) onDecision;
  const PeopleLens({super.key, required this.data, required this.profile,
      required this.onDecision});
  @override
  State<PeopleLens> createState() => _PeopleLensState();
}

class _PeopleLensState extends State<PeopleLens> {
  String _q = '';
  String? _open;
  /// The same people, drawn two ways: cards for reading, a cartography for seeing
  /// who keeps appearing beside whom.
  bool _graph = false;

  @override
  void initState() {
    super.initState();
    final want = GraphData.query['person'];
    if (want != null && want.isNotEmpty) _open = want;
    _graph = GraphData.query['view'] == 'graph';
  }

  List<Person> get _people => [
        if (widget.data.subject != null)
          Person(
            'me',
            widget.data.subject!,
            "the record's subject",
            'personal',
            const [],
            const [],
            const [],
            0,
            mentions: widget.data.subjectMentions,
          ),
        for (final p in widget.data.people)
          if (p.profile == widget.profile) p
      ];

  @override
  Widget build(BuildContext context) {
    final all = _people;
    final q = _q.toLowerCase();
    final shown = [
      for (final p in all)
        if (q.isEmpty ||
            p.name.toLowerCase().contains(q) ||
            p.role.toLowerCase().contains(q) ||
            p.aliases.any((a) => a.toLowerCase().contains(q)))
          p
    ];
    final selected = all.where((p) => p.id == _open).firstOrNull;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 230,
          child: Container(
            color: T.card,
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  onChanged: (v) => setState(() => _q = v),
                  style: ts(12.5, color: T.ink),
                  cursorHeight: 14,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: T.bg,
                    hintText: 'Filter',
                    hintStyle: ts(12.5, color: T.faint),
                    prefixIcon: const Icon(Icons.search_rounded, size: 14, color: T.faint),
                    prefixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 0),
                    contentPadding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: T.line2)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: T.line2)),
                    focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: T.gold)),
                  ),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Text('PEOPLE', style: ts(10, weight: 600, color: T.faint, track: 0.7)),
                  const Spacer(),
                  Text('${shown.length} of ${all.length}', style: ts(9.5, color: T.gold)),
                ]),
                const SizedBox(height: 7),
                const SizedBox(height: 6),
                Expanded(
                  child: ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final p = shown[i];
                      final on = p.id == _open;
                      return InkWell(
                        onTap: () => setState(() => _open = on ? null : p.id),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
                          margin: const EdgeInsets.symmetric(vertical: 1),
                          decoration: BoxDecoration(
                            color: on ? T.surface : Colors.transparent,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Row(children: [
                            Expanded(
                              child: Text(p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ts(12, color: on ? T.ink : T.body,
                                      weight: on ? 500 : 400)),
                            ),
                            Text('${p.claimIds.length}', style: ts(9.5, color: T.faint)),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(width: 1, color: T.line),
        Expanded(
          child: Column(children: [
            LensBar(
              title: 'People',
              count: '${all.length} ${all.length == 1 ? 'person' : 'people'}',
              right: viewChips(
                cards: !_graph,
                onCards: () => setState(() {
                  _graph = false;
                  _open = null;
                }),
                onGraph: () => setState(() {
                  _graph = true;
                  _open = null;
                }),
              ),
              onBack: selected == null ? null : () => setState(() => _open = null),
            ),
            Expanded(
              child: selected == null
              ? (all.isEmpty
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.people_outline, size: 22, color: T.faint),
                        const SizedBox(height: 10),
                        Text('No people in this profile yet', style: ts(13, color: T.muted)),
                        const SizedBox(height: 4),
                        Text('A person appears when the record names one at the head of a line.',
                            style: ts(11.5, color: T.faint)),
                      ]),
                    )
                  : _graph
                      ? _PeopleGraph(
                          people: shown,
                          total: all.length,
                          links: widget.data.coMentions,
                          onOpen: (id) => setState(() => _open = id),
                          registry: widget.data.typeRegistry,
                          onDecision: widget.onDecision,
                        )
                      : _PeopleGrid(
                          people: shown, total: all.length, onOpen: (id) => setState(() => _open = id)))
              : selected.id == 'me'
                  ? _SelfPage(data: widget.data)
                  : _PersonPage(
                  data: widget.data,
                  person: selected,
                  onBack: () => setState(() => _open = null),
                  onOpen: (id) => setState(() => _open = id),
                ),
            ),
          ]),
        ),
      ],
    );
  }
}

/// The lens bar: one band at the top of the content column in every lens. Left: what you
/// are looking at and how much of it. Right: the way to see it, when there is more than one.
/// It is the same height and the same edges everywhere, so the eye learns one place.
class LensBar extends StatelessWidget {
  final String title;
  final String count;
  final Widget? right;
  final VoidCallback? onBack;
  const LensBar({super.key, required this.title, this.count = '', this.right, this.onBack});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: T.line)),
      ),
      child: Row(children: [
        if (onBack != null) ...[
          InkWell(
            onTap: onBack,
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.only(right: 10, top: 4, bottom: 4),
              child: Text('←', style: ts(14, color: T.muted)),
            ),
          ),
        ],
        Text(title, style: ts(12.5, weight: 600, color: T.ink)),
        if (count.isNotEmpty) ...[
          const SizedBox(width: 8),
          Text(count, style: ts(11, color: T.faint)),
        ],
        const Spacer(),
        ?right,
      ]),
    );
  }
}

Widget viewChips({required bool cards, required VoidCallback onCards, required VoidCallback onGraph}) {
  return Row(mainAxisSize: MainAxisSize.min, children: [
    _chip('Cards', cards, onCards),
    const SizedBox(width: 6),
    _chip('Graph', !cards, onGraph),
  ]);
}

Widget _chip(String label, bool on, VoidCallback tap) {
    return InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: on ? T.gold.withValues(alpha: 0.14) : Colors.transparent,
          border: Border.all(color: on ? T.gold.withValues(alpha: 0.6) : T.line2),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(label, style: ts(10, weight: on ? 600 : 400, color: on ? T.gold : T.muted)),
      ),
    );
}

/// The one view that reads proposals: everything the builder computed but nobody
/// confirmed, each with its evidence line. Every other lens ignores proposals, so
/// the queue of open questions lives in exactly one place instead of leaking into
/// the map.
class UntypedLens extends StatelessWidget {
  final GraphData data;
  final String profile;
  const UntypedLens({super.key, required this.data, required this.profile});

  @override
  Widget build(BuildContext context) {
    final props = data.proposals;
    return Column(children: [
      LensBar(title: 'Untyped', count: '${props.length} open'),
      Expanded(
        child: props.isEmpty
            ? Center(
                child: Text('Nothing left untyped in the record',
                    style: ts(12.5, color: T.muted)),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 48),
                children: [
                  Text('What the record left open — proposed, never assumed. Confirm a type by '
                      'editing the record.',
                      style: ts(10.5, color: T.faint)),
                  const SizedBox(height: 10),
                  for (final p in props) _ProposalCard(proposal: p, registry: data.typeRegistry),
                ],
              ),
      ),
    ]);
  }
}

class _ProposalCard extends StatelessWidget {
  final Proposal proposal;
  final TypeRegistry? registry;
  const _ProposalCard({required this.proposal, required this.registry});

  @override
  Widget build(BuildContext context) {
    final p = proposal;
    final kindText = p.kind == null ? 'untyped' : kindLabel(registry, p.kind!);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: T.card,
        borderRadius: BorderRadius.circular(T.rS),
        border: Border.all(color: T.goldWarm.withValues(alpha: 0.22)),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.label, style: ts(13, weight: 600, color: T.ink)),
            const SizedBox(height: 3),
            Text(kindText == 'untyped' ? 'untyped' : 'type · $kindText',
                style: ts(10.5, color: T.faint)),
            if (p.evidence.isNotEmpty)
              Text(p.evidence, style: ts(9.5, color: T.faint)),
          ]),
        ),
        ConfidenceBadge(confidence: p.status),
      ]),
    );
  }
}

// ── involvement lens ────────────────────────────────────────────────────────
/// One thing the record can answer "who and what is involved" about: an entity, a
/// person, the subject, the agent, or a section the record declared as an entity.
class _Thing {
  final String id;
  final String label;
  const _Thing(this.id, this.label);
}

/// The involvement lens: pick one thing and see every link out of it, grouped by
/// relation, each with its weight and the claim that supports it. A pure projection
/// over `nodes` + `edges` — nothing here was serialised for it, and a thing with no
/// links says so in one honest line instead of drawing a phantom edge.
class InvolvesLens extends StatefulWidget {
  final GraphData data;
  final String profile;
  const InvolvesLens({super.key, required this.data, required this.profile});
  @override
  State<InvolvesLens> createState() => _InvolvesLensState();
}

class _InvolvesLensState extends State<InvolvesLens> {
  String _q = '';
  String? _selected;

  List<_Thing> get _things {
    final out = <_Thing>[];
    // the subject first: a reader looks for themselves before anyone else
    if (widget.data.subject != null) out.add(_Thing('me', widget.data.subject!));
    for (final p in widget.data.people) {
      if (p.profile == widget.profile) out.add(_Thing(p.id, p.name));
    }
    if (widget.data.agent != null) out.add(_Thing('a0', widget.data.agent!.name));
    for (final e in widget.data.entities) {
      if (e.profile == widget.profile) out.add(_Thing(e.id, e.label));
    }
    for (var i = 0; i < widget.data.sections.length; i++) {
      final s = widget.data.sections[i];
      if (s.profile == widget.profile && s.kind != null && s.kind!.isNotEmpty) {
        out.add(_Thing('s$i', s.label));
      }
    }
    return out;
  }

  @override
  void initState() {
    super.initState();
    final want = GraphData.query['select'];
    if (want != null && want.isNotEmpty) _selected = want;
  }

  /// The claims that support one link: the `co_mentions` claim ids, plus a claim at
  /// either end when that end is not the thing being shown as the link's far side.
  List<Claim> _supports(GraphEdge e, String otherId) {
    final out = <Claim>[];
    for (final cid in e.claims) {
      final c = widget.data.claimById(cid);
      if (c != null) out.add(c);
    }
    for (final end in [e.from, e.to]) {
      if (end == otherId) continue;
      final c = widget.data.claimById(end);
      if (c != null) out.add(c);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final things = _things;
    final q = _q.toLowerCase();
    final shown = [
      for (final t in things)
        if (q.isEmpty || t.label.toLowerCase().contains(q)) t
    ];
    // a `?select=` that names nothing falls back to "nothing selected", not a phantom
    final selected = things.where((t) => t.id == _selected).firstOrNull;
    final links =
        selected == null ? const <String, List<GraphEdge>>{} : widget.data.linksFrom(selected.id);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 230, child: _sidebar(shown, selected)),
        Container(width: 1, color: T.line),
        Expanded(
          child: Column(children: [
            LensBar(
              title: 'Involves',
              count: selected == null
                  ? '${things.length} ${things.length == 1 ? 'thing' : 'things'}'
                  : '${links.values.fold<int>(0, (a, l) => a + l.length)} links',
              onBack: selected == null ? null : () => setState(() => _selected = null),
            ),
            Expanded(child: _body(selected, links)),
          ]),
        ),
      ],
    );
  }

  Widget _sidebar(List<_Thing> shown, _Thing? selected) {
    return Container(
      color: T.card,
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            onChanged: (v) => setState(() => _q = v),
            style: ts(12.5, color: T.ink),
            cursorHeight: 14,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: T.bg,
              hintText: 'Filter',
              hintStyle: ts(12.5, color: T.faint),
              prefixIcon: const Icon(Icons.search_rounded, size: 14, color: T.faint),
              prefixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 0),
              contentPadding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: T.line2)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: T.line2)),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: T.gold)),
            ),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Text('THINGS', style: ts(10, weight: 600, color: T.faint, track: 0.7)),
            const Spacer(),
            Text('${shown.length}', style: ts(9.5, color: T.gold)),
          ]),
          const SizedBox(height: 6),
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (_, i) {
                final t = shown[i];
                final on = t.id == selected?.id;
                return InkWell(
                  onTap: () => setState(() => _selected = t.id),
                  borderRadius: BorderRadius.circular(5),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
                    margin: const EdgeInsets.symmetric(vertical: 1),
                    decoration: BoxDecoration(
                      color: on ? T.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(t.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(12, color: on ? T.ink : T.body, weight: on ? 500 : 400)),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(_Thing? selected, Map<String, List<GraphEdge>> links) {
    if (selected == null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.hub_outlined, size: 22, color: T.faint),
          const SizedBox(height: 10),
          Text('Pick a thing to see who and what is involved in it',
              style: ts(13, color: T.muted)),
          const SizedBox(height: 4),
          Text('Every link below is read from the record — none are invented.',
              style: ts(11.5, color: T.faint)),
        ]),
      );
    }
    if (links.isEmpty) {
      // A graph with no lines is a true answer: one honest line, never a drawn edge.
      return Center(
        child:
            Text('${selected.label} has no links in the record.', style: ts(13, color: T.muted)),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 48),
      children: [
        for (final entry in links.entries) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Text(widget.data.relationLabel(entry.key).toUpperCase(),
                  style: ts(9.5, weight: 600, color: T.faint, track: 0.8)),
              const SizedBox(width: 8),
              Text('${entry.value.length} ${entry.value.length == 1 ? 'link' : 'links'}',
                  style: ts(9.5, color: T.faint)),
            ]),
          ),
          for (final e in entry.value) _link(selected, e),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _link(_Thing selected, GraphEdge e) {
    final otherId = e.other(selected.id)!;
    final otherLabel = widget.data.labelFor(otherId) ?? otherId;
    final supports = _supports(e, otherId);
    final weight = e.weight > 1 ? '×${e.weight.toInt()}' : '';
    String? provenance;
    if (supports.isEmpty) {
      final otherClaim = widget.data.claimById(otherId);
      if (otherClaim != null) {
        provenance = otherClaim.source.isEmpty ? null : lineRef(otherClaim.source);
      } else if (e.source != null && e.source!.isNotEmpty) {
        provenance = lineRef(e.source!);
      }
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: T.card,
        border: Border.all(color: T.line),
        borderRadius: BorderRadius.circular(T.rS),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(otherLabel,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ts(12.5, weight: 600, color: T.ink)),
          ),
          if (weight.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(weight, style: ts(9.5, color: T.gold)),
          ],
          if (provenance != null) ...[
            const SizedBox(width: 8),
            Text(provenance, style: ts(9.5, color: T.faint)),
          ],
        ]),
        for (final c in supports)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 5, right: 7),
                child: Container(width: 3, height: 3, color: T.gold),
              ),
              Expanded(child: Text(c.text, style: ts(11.5, color: T.body, height: 1.4))),
              const SizedBox(width: 8),
              if (c.source.isNotEmpty) Text(lineRef(c.source), style: ts(9, color: T.faint)),
            ]),
          ),
      ]),
    );
  }
}

/// The people as a cartography: a ring of nodes sized by how often the record names
/// them, and a line wherever one claim named two of them. The cards stay for reading;
/// this is for seeing. Nothing is drawn that the record does not say.
class _PeopleGrid extends StatelessWidget {
  final List<Person> people;
  final int total;
  final void Function(String) onOpen;
  const _PeopleGrid({required this.people, required this.total, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    if (people.isEmpty) {
      return Center(child: Text('Nothing matches that filter', style: ts(12.5, color: T.muted)));
    }
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth > 1180 ? 3 : (c.maxWidth > 780 ? 2 : 1);
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 48),
        children: [
          Text('$total people named in the record', style: ts(11, color: T.faint)),
          const SizedBox(height: 10),
          _Masonry(
            columns: cols,
            gap: 12,
            children: [
              for (final p in people)
                InkWell(
                  onTap: () => onOpen(p.id),
                  borderRadius: BorderRadius.circular(T.rS),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    decoration: BoxDecoration(
                      color: T.card,
                      border: Border.all(color: T.line),
                      borderRadius: BorderRadius.circular(T.rS),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(p.name, style: ts(13, weight: 600, color: T.gold))),
                        Text('named ${p.mentions}×', style: ts(9.5, color: T.faint)),
                      ]),
                      const SizedBox(height: 6),
                      Text(p.shortRole, style: ts(11.5, color: T.body, height: 1.4)),
                      const SizedBox(height: 6),
                      Text('open page →', style: ts(10, color: T.muted)),
                    ]),
                  ),
                ),
            ],
          ),
        ],
      );
    });
  }
}

/// The subject's own page: the record is about them, so instead of claims that name
/// them it lists what the record covers — every section, and how much sits in it.
class _SelfPage extends StatelessWidget {
  final GraphData data;
  const _SelfPage({required this.data});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 48),
      children: [
        Text(data.subject ?? 'This record', style: ts(19, weight: 600, color: T.ink)),
        const SizedBox(height: 4),
        Text(
            "the record's subject · ${data.sections.length} sections, "
            '${data.claimCount} claims${data.subjectMentions == 0 ? '' : ' · named ${data.subjectMentions} times'}',
            style: ts(11.5, color: T.muted)),
        const SizedBox(height: 14),
        for (final sec in data.sections)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
              decoration: BoxDecoration(
                color: T.card,
                border: Border.all(color: T.line),
                borderRadius: BorderRadius.circular(T.rS),
              ),
              child: Row(children: [
                Expanded(child: Text(sec.label, style: ts(12.5, color: T.ink))),
                Text('${sec.claims.length} ${sec.claims.length == 1 ? 'claim' : 'claims'}',
                    style: ts(10, color: T.faint)),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        Text('Everyone else the record introduces is in the list on the left.',
            style: ts(10.5, color: T.faint)),
      ],
    );
  }
}

class _PersonPage extends StatelessWidget {
  final GraphData data;
  final Person person;
  final VoidCallback onBack;
  final void Function(String id)? onOpen;
  const _PersonPage(
      {required this.data, required this.person, required this.onBack, this.onOpen});

  /// The lines out of this person, heaviest first, with the names the record used.
  List<CoMention> get _lines => (data.coMentions.where((m) => m.other(person.id) != null).toList()
    ..sort((x, y) => y.weight.compareTo(x.weight)));
  String _nameOf(String id) =>
      data.people.where((p) => p.id == id).map((p) => p.name).firstOrNull ?? id;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Claim>>{};
    for (final id in person.claimIds) {
      final claim = data.claimById(id);
      final sec = data.sectionById(id.replaceAll(RegExp(r'i\d+$'), ''));
      if (claim == null || sec == null) continue;
      groups.putIfAbsent(sec.title, () => []).add(claim);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 48),
      children: [
        Row(children: [
          InkWell(
            onTap: onBack,
            child: Text('← People', style: ts(11.5, color: T.muted)),
          ),
        ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          decoration: BoxDecoration(
            color: T.card,
            border: Border.all(color: T.gold.withValues(alpha: 0.45)),
            borderRadius: BorderRadius.circular(T.rS),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(person.name, style: ts(19, weight: 600, color: T.ink)),
            if (person.aliases.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text('also: ${person.aliases.join(' · ')}', style: ts(11, color: T.muted)),
            ],
            const SizedBox(height: 6),
            Text(person.shortRole, style: ts(12, color: T.body, height: 1.45)),
            const SizedBox(height: 8),
            Row(children: [
              Text('read from ${data.meta['title'] ?? 'the record'}', style: ts(9.5, color: T.faint)),
              const SizedBox(width: 10),
              Text('line ${person.line}', style: ts(9.5, color: T.faint)),
              const SizedBox(width: 10),
              Text('named ${person.mentions} ${person.mentions == 1 ? 'time' : 'times'}',
                  style: ts(9.5, color: T.faint)),
              const SizedBox(width: 10),
              Text(
                  person.lastSeen == null
                      ? 'no dated mention'
                      : 'last mentioned ${person.lastSeen}',
                  style: ts(9.5, color: T.faint)),
              const SizedBox(width: 10),
              Text('${person.claimIds.length} claims · ${groups.length} sections',
                  style: ts(9.5, color: T.faint)),
            ]),
          ]),
        ),
        if (_lines.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
            decoration: BoxDecoration(
              color: T.card,
              border: Border.all(color: T.line),
              borderRadius: BorderRadius.circular(T.rS),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('IN THE SAME CLAIMS', style: ts(9.5, weight: 600, color: T.faint, track: 0.8)),
              const SizedBox(height: 7),
              for (final line in _lines)
                InkWell(
                  onTap: onOpen == null ? null : () => onOpen!(line.other(person.id)!),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(children: [
                      Container(width: 3, height: 3, color: T.gold),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_nameOf(line.other(person.id)!),
                            style: ts(12, color: T.body)),
                      ),
                      Text(
                          '${line.weight} ${line.weight == 1 ? 'claim' : 'claims'}'
                          '${line.lastCooccurred == null ? '' : ' · ${line.lastCooccurred}'}',
                          style: ts(9.5, color: T.faint)),
                    ]),
                  ),
                ),
              const SizedBox(height: 4),
              Text('Two names in one line; the record says they were mentioned together, not what they are to each other.',
                  style: ts(9.5, color: T.faint, height: 1.4)),
            ]),
          ),
        ],
        const SizedBox(height: 14),
        for (final entry in groups.entries) ...[
          _Panel(
            title: entry.key.toUpperCase(),
            note: '${entry.value.length} ${entry.value.length == 1 ? 'claim' : 'claims'}',
            children: [
              for (final c in entry.value)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 5, right: 7),
                      child: Container(width: 3, height: 3, color: T.gold),
                    ),
                    Expanded(child: Text(c.text, style: ts(12, color: T.body, height: 1.45))),
                    const SizedBox(width: 8),
                    Text(lineRef(c.source), style: ts(9, color: T.faint)),
                  ]),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        Text('Every line here is a claim naming ${person.name.split(' ').first}; each carries its own source.',
            style: ts(10.5, color: T.faint)),
      ],
    );
  }
}

// ── budget lens ─────────────────────────────────────────────────────────────
class BudgetLens extends StatefulWidget {
  final List<Tx> tx;
  final List<SectionData> recordSections;
  const BudgetLens({super.key, required this.tx, this.recordSections = const []});
  @override
  State<BudgetLens> createState() => _BudgetLensState();
}

class _BudgetLensState extends State<BudgetLens> {
  String _period = 'all';
  String _month = '';
  String _q = '';
  final Set<String> _cats = {};
  int _limit = 120;

  List<String> get _months => (widget.tx.map((t) => t.m).toSet().toList()..sort());

  static String _peakLabel(List<Tx> rows) {
    final byMonth = <String, List<double>>{};
    for (final t in rows) {
      final e = byMonth.putIfAbsent(t.m, () => <double>[0, 0]);
      if (t.amt > 0) {
        e[0] += t.amt;
      } else {
        e[1] -= t.amt;
      }
    }
    if (byMonth.isEmpty) return '';
    var maxIn = 0.0, maxOut = 0.0;
    for (final e in byMonth.values) {
      if (e[0] > maxIn) maxIn = e[0];
      if (e[1] > maxOut) maxOut = e[1];
    }
    return 'peak month · in ${money(maxIn, dec: 0)} · out ${money(maxOut, dec: 0)}';
  }

  List<Tx> get _filtered {
    final ms = _months;
    Set<String>? keep;
    if (_month.isNotEmpty) {
      keep = {_month};
    } else if (_period == 'cur') {
      keep = {ms.last};
    } else if (_period != 'all') {
      final n = int.parse(_period);
      keep = ms.sublist(ms.length - n < 0 ? 0 : ms.length - n).toSet();
    }
    final q = _q.toLowerCase();
    final rows = widget.tx.where((t) {
      if (keep != null && !keep.contains(t.m)) return false;
      if (_cats.isNotEmpty && !_cats.contains(t.cat)) return false;
      if (q.isNotEmpty && !'${t.desc} ${t.sub} ${t.cat}'.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
    rows.sort((a, b) => b.d.compareTo(a.d));
    return rows;
  }

  // ---- at-a-glance aggregates over the filtered rows ----
  Map<String, List<double>> _byCat(List<Tx> rows) {
    final m = <String, List<double>>{};
    for (final t in rows) {
      if (t.amt >= 0) continue;
      final e = m.putIfAbsent(t.cat, () => [0, 0]);
      e[0] += -t.amt;
      e[1] += 1;
    }
    return m;
  }

  Map<String, List<double>> _byPayee(List<Tx> rows) {
    final m = <String, List<double>>{};
    for (final t in rows) {
      final key = (t.sub.trim().isNotEmpty ? t.sub : t.desc).trim();
      final e = m.putIfAbsent(key, () => [0, 0, 0]);
      if (t.amt < 0) {
        e[0] += -t.amt;
      } else {
        e[1] += t.amt;
      }
      e[2] += 1; // transaction count, rendered as "txns"
    }
    return m;
  }

  static List<MapEntry<String, List<double>>> _top(Map<String, List<double>> m, int n) {
    final l = m.entries.toList()..sort((a, b) => b.value[0].compareTo(a.value[0]));
    return l.take(n).toList();
  }

  @override
  Widget build(BuildContext context) {
    // No money data is not a zero balance. Drawing $0.00 when nothing was ever
    // read would be the most confident lie in the app.
    // A record can hold money claims without any bank attached; then the note
    // belongs above them, not instead of them.
    final noBank = widget.tx.isEmpty;
    if (noBank && widget.recordSections.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('No bank connected', style: ts(15, weight: 600, color: T.ink)),
              const SizedBox(height: 8),
              Text(
                'Money is off in setup, or no ledger has been written yet. Ask your agent to '
                'connect it — it can read a statement export, a signed-in session, or an '
                'aggregator, and it should ask you which you prefer. Nothing is estimated '
                'and no balance is assumed.',
                textAlign: TextAlign.center,
                style: ts(12, color: T.muted, height: 1.45),
              ),
            ],
          ),
        ),
      );
    }
    final rows = _filtered;
    final inSum = rows.where((t) => t.amt > 0).fold<double>(0, (a, t) => a + t.amt);
    final outSum = rows.where((t) => t.amt < 0).fold<double>(0, (a, t) => a - t.amt);
    final net = inSum - outSum;
    final cats = (widget.tx.map((t) => t.cat).toSet().toList()..sort());
    final balance = widget.tx.isEmpty ? 0.0 : widget.tx.last.bal;
    final asOf = widget.tx.isEmpty ? '' : widget.tx.last.d;
    final months = rows.map((t) => t.m).toSet().length;
    final avgOut = months == 0 ? 0.0 : outSum / months;
    final avgIn = months == 0 ? 0.0 : inSum / months;

    final catTotals = _byCat(rows);
    final payees = _byPayee(rows);
    final largest = rows.where((t) => t.amt < 0).toList()
      ..sort((a, b) => a.amt.compareTo(b.amt));

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 1040;
        final shown = rows.take(_limit).toList();
        final left = _CatsPanel(totals: catTotals, outSum: outSum);
        final right = _TrendPanel(rows: rows, inSum: inSum, outSum: outSum, avgIn: avgIn, avgOut: avgOut);
        final note = noBank
            ? Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Text(
                  'No money ledger yet — money is off in setup, or the agent has not written '
                  'one. Ask it to connect your bank; it will ask you how. Nothing is '
                  'estimated and no balance is assumed.',
                  style: ts(11.5, color: T.muted, height: 1.45),
                ),
              )
            : null;
        final band1 = wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 5, child: left),
                const SizedBox(width: 12),
                Expanded(flex: 4, child: right),
              ])
            : Column(children: [left, const SizedBox(height: 12), right]);
        final band2 = wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 5, child: _PayeePanel(payees: _top(payees, 8))),
                const SizedBox(width: 12),
                Expanded(flex: 4, child: _LargestPanel(rows: largest.take(8).toList())),
              ])
            : Column(children: [
                _PayeePanel(payees: _top(payees, 8)),
                const SizedBox(height: 12),
                _LargestPanel(rows: largest.take(8).toList()),
              ]);

        return Column(children: [
          LensBar(
            title: 'Budget',
            count: '${rows.length} ${rows.length == 1 ? 'transaction' : 'transactions'}',
          ),
          Expanded(
            child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 48),
          children: [
            if (noBank)
              note!
            else ...[
              _KpiStrip(
                balance: balance,
                asOf: asOf,
                inSum: inSum,
                outSum: outSum,
                net: net,
                count: rows.length,
                months: months,
              ),
              const SizedBox(height: 10),
              _Filters(
                period: _period,
                month: _month,
                months: _months,
                cats: cats,
                selected: _cats,
                onPeriod: (v) => setState(() { _period = v; _month = ''; _limit = 120; }),
                onMonth: (v) => setState(() { _month = v; _limit = 120; }),
                onQuery: (v) => setState(() { _q = v; _limit = 120; }),
                onCat: (c) => setState(() {
                  if (_cats.contains(c)) {
                    _cats.remove(c);
                  } else {
                    _cats.add(c);
                  }
                  _limit = 120;
                }),
                onReset: () => setState(() {
                  _period = 'all';
                  _month = '';
                  _q = '';
                  _cats.clear();
                  _limit = 120;
                }),
              ),
              const SizedBox(height: 12),
              band1,
              const SizedBox(height: 12),
              band2,
            ],
            if (widget.recordSections.isNotEmpty) ...[
              const SizedBox(height: 12),
              _RecordPanel(sections: widget.recordSections),
            ],
            const SizedBox(height: 14),
            Container(height: 1, color: T.line2),
            _Head(),
            for (final t in shown) TxRow(tx: t),
            if (rows.length > shown.length)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Text('${shown.length} of ${rows.length} rows',
                        style: ts(10.5, color: T.faint)),
                    const SizedBox(width: 14),
                    TextButton(
                      onPressed: () => setState(() => _limit += 250),
                      child: Text(
                          'Show ${rows.length - shown.length > 250 ? 250 : rows.length - shown.length} more',
                          style: ts(12, color: T.gold)),
                    ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('${rows.length} rows', style: ts(10.5, color: T.faint)),
              ),
          ],
            ),
          ),
        ]);
      },
    );
  }
}

/// Buxfer-style glance strip: every figure that matters, one line, no scrolling.
class _KpiStrip extends StatelessWidget {
  final double balance, inSum, outSum, net;
  final String asOf;
  final int count, months;
  const _KpiStrip({
    required this.balance,
    required this.asOf,
    required this.inSum,
    required this.outSum,
    required this.net,
    required this.count,
    required this.months,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: T.card,
        border: Border.all(color: T.line),
        borderRadius: BorderRadius.circular(T.rS),
      ),
      child: Wrap(
        spacing: 26,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          _Kpi(label: 'BALANCE', value: money(balance), color: T.ink, sub: asOf, big: true),
          _Kpi(label: 'IN', value: money(inSum, dec: 0), color: T.pos,
              sub: months == 0 ? '' : '${money(inSum / months, dec: 0)}/mo'),
          _Kpi(label: 'OUT', value: money(-outSum, dec: 0), color: T.neg,
              sub: months == 0 ? '' : '${money(outSum / months, dec: 0)}/mo'),
          _Kpi(label: 'NET', value: money(net, dec: 0),
              color: net >= 0 ? T.pos : T.neg, sub: months == 0 ? '' : '$months mo'),
          _Kpi(label: 'SAVE RATE', value: inSum == 0 ? '—' : '${(net / inSum * 100).toStringAsFixed(0)}%',
              color: net >= 0 ? T.pos : T.neg),
          _Kpi(label: 'TRANSACTIONS', value: '$count', color: T.body),
        ],
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  final String label, value, sub;
  final Color color;
  final bool big;
  const _Kpi({
    required this.label,
    required this.value,
    required this.color,
    this.sub = '',
    this.big = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: ts(9, weight: 600, color: T.faint, track: 0.8)),
        const SizedBox(height: 2),
        Text(value,
            style: ts(big ? 21 : 14,
                weight: 600,
                color: color,
                track: big ? -0.4 : 0,
                height: 1.15)),
        if (sub.isNotEmpty) Text(sub, style: ts(9, color: T.faint)),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  final String title;
  final String? note;
  final List<Widget> children;
  const _Panel({required this.title, this.note, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: T.card,
        border: Border.all(color: T.line),
        borderRadius: BorderRadius.circular(T.rS),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: ts(9, weight: 600, color: T.faint, track: 0.8)),
              ),
              if (note != null) Text(note!, style: ts(9, color: T.faint)),
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

/// What the record itself says about money: the claims of every section the
/// record marks `lens: budget`, each with the line it came from. The budget tab
/// owns money, so those sections no longer appear as map cards.
class _RecordPanel extends StatelessWidget {
  final List<SectionData> sections;
  const _RecordPanel({required this.sections});

  @override
  Widget build(BuildContext context) {
    return _Panel(
      title: 'WHAT THE RECORD SAYS',
      // the file is named once here; each claim then carries only its line
      note: () {
        for (final sec in sections) {
          for (final c in sec.claims) {
            if (c.source.contains(':')) {
              return '${c.source.split(':').first.split('/').last} · lines below point into it';
            }
          }
        }
        return sections.isEmpty
            ? ''
            : (sections.length == 1 ? sections.single.label : '${sections.length} sections');
      }(),
      children: [
        for (final s in sections) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(s.label, style: ts(11, weight: 600, color: T.muted)),
          ),
          for (final c in s.claims)
            Padding(
              padding: EdgeInsets.only(left: c.depth * 12.0, bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 5, right: 7),
                    child: Container(
                        width: 3, height: 3, color: c.depth > 0 ? T.faint : T.gold),
                  ),
                  Expanded(child: Text(c.text, style: ts(12, color: T.body, height: 1.45))),
                  const SizedBox(width: 8),
                  if (c.source.isNotEmpty)
                    Text(lineRef(c.source), style: ts(9, color: T.faint)),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _CatsPanel extends StatelessWidget {
  final Map<String, List<double>> totals;
  final double outSum;
  const _CatsPanel({required this.totals, required this.outSum});

  @override
  Widget build(BuildContext context) {
    final list = _BudgetLensState._top(totals, 9);
    return _Panel(
      title: 'SPENDING BY CATEGORY',
      note: 'top ${list.length} of ${totals.length}',
      children: [
        for (final e in list)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 132,
                  child: Text(e.key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ts(11, color: T.body)),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      Container(height: 5, color: T.line),
                      FractionallySizedBox(
                        widthFactor: outSum == 0
                            ? 0
                            : (e.value[0] / list.first.value[0]).clamp(0.0, 1.0),
                        child: Container(height: 5, color: T.goldWarm),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 74,
                  child: Text(money(e.value[0], dec: 0),
                      textAlign: TextAlign.right,
                      style: ts(10.5, color: T.body)),
                ),
                SizedBox(
                  width: 40,
                  child: Text(
                      outSum == 0 ? '' : '${(e.value[0] / outSum * 100).toStringAsFixed(0)}%',
                      textAlign: TextAlign.right,
                      style: ts(10, color: T.faint)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _TrendPanel extends StatelessWidget {
  final List<Tx> rows;
  final double inSum, outSum, avgIn, avgOut;
  const _TrendPanel({
    required this.rows,
    required this.inSum,
    required this.outSum,
    required this.avgIn,
    required this.avgOut,
  });

  double _monthMax() {
    final m = <String, List<double>>{};
    for (final t in rows) {
      final e = m.putIfAbsent(t.m, () => [0, 0]);
      if (t.amt > 0) {
        e[0] += t.amt;
      } else {
        e[1] -= t.amt;
      }
    }
    var maxV = 0.0;
    for (final e in m.values) {
      if (e[0] > maxV) maxV = e[0];
      if (e[1] > maxV) maxV = e[1];
    }
    return maxV;
  }

  @override
  Widget build(BuildContext context) {
    return _Panel(
      title: 'IN / OUT BY MONTH',
      note: 'avg in ${money(avgIn, dec: 0)} · out ${money(avgOut, dec: 0)} · scale 0–${money(_monthMax(), dec: 0)}',
      children: [
        Row(
          children: [
            _LegendDot(color: T.pos, label: 'in'),
            const SizedBox(width: 10),
            _LegendDot(color: T.neg, label: 'out'),
            const Spacer(),
            Text(_BudgetLensState._peakLabel(rows), style: ts(9, color: T.faint)),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(height: 128, child: CustomPaint(painter: MonthBars(rows), size: Size.infinite)),
      ],
    );
  }
}

class _PayeePanel extends StatelessWidget {
  final List<MapEntry<String, List<double>>> payees;
  const _PayeePanel({required this.payees});

  @override
  Widget build(BuildContext context) {
    return _Panel(
      title: 'TOP PAYEES',
      note: '${payees.length} shown',
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              Expanded(child: Text('payee', style: ts(8.5, color: T.faint))),
              SizedBox(
                  width: 30,
                  child: Text('txns', textAlign: TextAlign.right, style: ts(8.5, color: T.faint))),
              const SizedBox(width: 8),
              SizedBox(
                  width: 70,
                  child: Text('out', textAlign: TextAlign.right, style: ts(8.5, color: T.faint))),
              const SizedBox(width: 8),
              SizedBox(
                  width: 62,
                  child: Text('in', textAlign: TextAlign.right, style: ts(8.5, color: T.faint))),
            ],
          ),
        ),
        for (final e in payees)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: Text(e.key,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ts(11, color: T.body)),
                ),
                SizedBox(
                  width: 30,
                  child: Text('${e.value[2].toInt()}',
                      textAlign: TextAlign.right, style: ts(9.5, color: T.faint)),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 70,
                  child: Text(money(e.value[0], dec: 0),
                      textAlign: TextAlign.right, style: ts(10.5, color: T.neg)),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 62,
                  child: Text(e.value[1] == 0 ? '' : money(e.value[1], dec: 0),
                      textAlign: TextAlign.right, style: ts(10.5, color: T.pos)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _LargestPanel extends StatelessWidget {
  final List<Tx> rows;
  const _LargestPanel({required this.rows});

  @override
  Widget build(BuildContext context) {
    return _Panel(
      title: 'LARGEST EXPENSES',
      note: 'top ${rows.length}',
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              SizedBox(width: 56, child: Text('date', style: ts(8.5, color: T.faint))),
              Expanded(child: Text('what', style: ts(8.5, color: T.faint))),
              Text('amount', style: ts(8.5, color: T.faint)),
            ],
          ),
        ),
        for (final t in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 56,
                  child: Text(t.d, style: ts(9.5, color: T.faint)),
                ),
                Expanded(
                  child: Text(t.desc,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ts(11, color: T.body)),
                ),
                const SizedBox(width: 8),
                Text(money(t.amt, dec: 0), style: ts(10.5, color: T.neg)),
              ],
            ),
          ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});
  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1.5)),
          ),
          const SizedBox(width: 4),
          Text(label, style: ts(9.5, color: T.faint)),
        ],
      );
}





class _Filters extends StatelessWidget {
  final String period;
  final String month;
  final List<String> months;
  final List<String> cats;
  final Set<String> selected;
  final void Function(String) onPeriod;
  final void Function(String) onMonth;
  final void Function(String) onQuery;
  final void Function(String) onCat;
  final VoidCallback onReset;

  const _Filters({
    required this.period,
    required this.month,
    required this.months,
    required this.cats,
    required this.selected,
    required this.onPeriod,
    required this.onMonth,
    required this.onQuery,
    required this.onCat,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    const periods = {'all': 'All', '12': '12m', '6': '6m', '3': '3m', 'cur': 'This month'};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              height: 26,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: T.card,
                border: Border.all(color: T.line),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final e in periods.entries)
                    GestureDetector(
                      onTap: () => onPeriod(e.key),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: period == e.key ? T.surface : Colors.transparent,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(e.value,
                            style: ts(11, weight: period == e.key ? 600 : 400,
                                color: period == e.key ? T.gold : T.muted)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _MiniDropdown(
              value: month,
              items: {'': 'Month', for (final m in months) m: m},
              onChanged: onMonth,
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 200,
              height: 26,
              child: TextField(
                onChanged: onQuery,
                style: ts(11.5, color: T.body),
                cursorHeight: 12,
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  hintText: 'Search',
                ),
              ),
            ),
            const Spacer(),
            if (selected.isNotEmpty || period != 'all' || month.isNotEmpty)
              GestureDetector(
                onTap: onReset,
                child: Text('Clear', style: ts(11, color: T.gold)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Text('CATEGORY', style: ts(9, weight: 600, color: T.faint, track: 0.8)),
              const SizedBox(width: 10),
              for (final c in cats) ...[
                GestureDetector(
                  onTap: () => onCat(c),
                  child: Container(
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected.contains(c) ? T.goldSoft : Colors.transparent,
                      border: Border.all(
                          color: selected.contains(c) ? T.gold : T.line2),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(c,
                        style: ts(10.5,
                            color: selected.contains(c) ? T.gold : T.muted,
                            weight: selected.contains(c) ? 600 : 400)),
                  ),
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _MiniDropdown extends StatelessWidget {
  final String value;
  final Map<String, String> items;
  final void Function(String) onChanged;
  const _MiniDropdown({required this.value, required this.items, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: T.card,
        border: Border.all(color: T.line),
        borderRadius: BorderRadius.circular(6),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: items.containsKey(value) ? value : items.keys.first,
          dropdownColor: T.surface,
          isDense: true,
          icon: const Icon(Icons.expand_more_rounded, size: 15, color: T.faint),
          style: ts(11.5, color: T.body),
          items: [
            for (final e in items.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value, style: ts(12, color: T.body))),
          ],
          onChanged: (v) => onChanged(v ?? ''),
        ),
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head();

  @override
  Widget build(BuildContext context) {
    Widget th(String t, {bool right = false, int flex = 1}) => Expanded(
          flex: flex,
          child: Text(t,
              textAlign: right ? TextAlign.right : TextAlign.left,
              style: ts(10, weight: 600, color: T.faint, track: 0.7)),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          th('DATE', flex: 2),
          th('DESCRIPTION', flex: 6),
          th('CATEGORY', flex: 3),
          th('AMOUNT', right: true, flex: 2),
          th('BALANCE', right: true, flex: 2),
        ],
      ),
    );
  }
}

class TxRow extends StatefulWidget {
  final Tx tx;
  const TxRow({super.key, required this.tx});
  @override
  State<TxRow> createState() => _TxRowState();
}

class _TxRowState extends State<TxRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.tx;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        color: _hover ? T.surface : Colors.transparent,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 2, child: Text(t.d, style: ts(12, color: T.muted))),
            Expanded(
              flex: 6,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.desc, style: ts(12.5, color: T.body)),
                  if (t.sub.isNotEmpty) Text(t.sub, style: ts(11, color: T.faint)),
                ],
              ),
            ),
            Expanded(flex: 3, child: Text(t.cat, style: ts(12, color: T.muted))),
            Expanded(
              flex: 2,
              child: Text(money(t.amt),
                  textAlign: TextAlign.right,
                  style: ts(12.5, color: t.amt < 0 ? T.neg : T.pos)),
            ),
            Expanded(
              flex: 2,
              child: Text(money(t.bal),
                  textAlign: TextAlign.right, style: ts(12.5, color: T.muted)),
            ),
          ],
        ),
      ),
    );
  }
}

class MonthBars extends CustomPainter {
  final List<Tx> rows;
  MonthBars(this.rows);

  @override
  void paint(Canvas canvas, Size size) {
    final byMonth = <String, List<double>>{};
    for (final t in rows) {
      final e = byMonth.putIfAbsent(t.m, () => <double>[0, 0]);
      if (t.amt > 0) {
        e[0] += t.amt;
      } else {
        e[1] -= t.amt;
      }
    }
    final months = byMonth.keys.toList()..sort();
    if (months.isEmpty) return;

    var maxV = 1.0;
    for (final m in months) {
      for (final v in byMonth[m]!) {
        if (v > maxV) maxV = v;
      }
    }

    const padB = 20.0;
    final baseY = size.height - padB;
    const top = 4.0;
    final slot = size.width / months.length;
    final bw = (slot * 0.22).clamp(3.0, 18.0);

    final grid = Paint()..color = T.line2;
    for (final f in [0.33, 0.66]) {
      final y = baseY - (baseY - top) * f;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final axis = Paint()..color = T.line2;
    canvas.drawLine(Offset(0, baseY), Offset(size.width, baseY), axis);

    final maxLabel = TextPainter(
      text: TextSpan(text: money(maxV, dec: 0), style: ts(9, color: T.faint)),
      textDirection: TextDirection.ltr,
    )..layout();
    maxLabel.paint(canvas, Offset(0, 0));

    final pIn = Paint()..color = T.pos.withValues(alpha: 0.85);
    final pOut = Paint()..color = T.neg.withValues(alpha: 0.85);

    for (var i = 0; i < months.length; i++) {
      final m = months[i];
      final x = i * slot;
      final inH = (baseY - top) * (byMonth[m]![0] / maxV);
      final outH = (baseY - top) * (byMonth[m]![1] / maxV);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(x + slot * 0.28, baseY - inH, bw, inH), const Radius.circular(1.5)),
        pIn,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(x + slot * 0.28 + bw + 2, baseY - outH, bw, outH),
            const Radius.circular(1.5)),
        pOut,
      );
      if (months.length <= 13 || i % 2 == 0) {
        final tp = TextPainter(
          text: TextSpan(text: m.substring(2), style: ts(9.5, color: T.faint, track: 0.2)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + slot / 2 - tp.width / 2, baseY + 5));
      }
    }
  }

  @override
  bool shouldRepaint(covariant MonthBars old) => old.rows.length != rows.length;
}

// ── empty state ──────────────────────────────────────────────────────────────
/// Shown when there is no `graph.json` beside the app. Deliberately says so
/// instead of drawing the invented record as if it were the owner's.
class NoRecordView extends StatelessWidget {
  final VoidCallback onDemo;
  final VoidCallback onSetup;

  /// Set when the record exists but this build could not read it. Without it
  /// every failure looked like an empty folder, which is a lie about the file.
  final String? reason;
  const NoRecordView({
    super.key,
    required this.onDemo,
    required this.onSetup,
    this.reason,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.description_outlined, size: 26, color: T.muted),
          const SizedBox(height: 12),
          Text(reason == null ? 'No record yet' : 'This record cannot be read',
              style: ts(16, weight: 600, color: T.ink)),
          const SizedBox(height: 8),
          Text(
            reason ??
                'Mindmap draws a record that already exists on this machine. Put graph.json '
                    'beside the app — the file the host writes — and reload. Nothing is '
                    'invented or fetched from elsewhere.',
            textAlign: TextAlign.center,
            style: ts(12.5, color: T.muted),
          ),
          const SizedBox(height: 14),
          Wrap(alignment: WrapAlignment.center, spacing: 10, children: [
            FilledButton(
              onPressed: onSetup,
              child: Text('Set up this app', style: ts(12.5)),
            ),
            TextButton(
              onPressed: onDemo,
              child: Text('Show the demo record', style: ts(12.5, color: T.gold)),
            ),
          ]),
        ],
      ),
    );
  }
}

// ── share over the local network ─────────────────────────────────────────────
/// Off by default. Turning it on starts the in-process server that serves this
/// app's own web build and the record it draws, reachable only from private
/// addresses and only through the token in the link shown here.
class ShareDialog extends StatefulWidget {
  const ShareDialog({super.key});
  @override
  State<ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends State<ShareDialog> {
  bool _enabled = false;
  bool _busy = false;
  String? _error;
  late final TextEditingController _port =
      TextEditingController(text: '${LocalWebServer.defaultPort}');
  List<String> _urls = const [];

  @override
  void initState() {
    super.initState();
    localWebServer.settings().then((s) {
      if (!mounted) return;
      setState(() {
        _enabled = localWebServer.running || s['enabled'] == true;
        _port.text = '${s['port'] ?? LocalWebServer.defaultPort}';
        _urls = localWebServer.urls;
      });
    });
  }

  @override
  void dispose() {
    _port.dispose();
    super.dispose();
  }

  Future<void> _apply(bool on) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final wanted = int.tryParse(_port.text.trim()) ?? LocalWebServer.defaultPort;
    try {
      if (on) {
        if (localWebServer.running) await localWebServer.stop();
        await localWebServer.start(port: wanted);
        _enabled = true;
      } else {
        await localWebServer.stop();
        _enabled = false;
      }
      await localWebServer.saveSettings(enabled: _enabled, port: wanted);
    } catch (e) {
      _error = '$e';
      _enabled = localWebServer.running;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _urls = localWebServer.urls;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: T.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(T.rM)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Serve on your network', style: ts(16, weight: 600, color: T.ink)),
              const SizedBox(height: 6),
              Text(
                'Serves this app, and the record it is drawing, read-only to other devices on '
                'your network. Off by default. The link is regenerated every time you start it, '
                'and it stops when you turn it off or quit.',
                style: ts(12, color: T.muted),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Switch(
                    value: _enabled,
                    onChanged: _busy ? null : _apply,
                    activeThumbColor: T.gold,
                  ),
                  const SizedBox(width: 8),
                  Text(_enabled ? 'Serving' : 'Off', style: ts(12.5, color: T.body)),
                  const Spacer(),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: _port,
                      enabled: !_enabled && !_busy,
                      keyboardType: TextInputType.number,
                      style: ts(12.5, color: T.body),
                      decoration: const InputDecoration(
                        labelText: 'port',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: ts(11.5, color: T.neg)),
              ],
              if (_urls.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('LINKS', style: ts(9.5, color: T.faint)),
                const SizedBox(height: 6),
                for (final u in _urls)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: SelectableText(u, style: ts(11.5, color: T.gold, mono: true)),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: u));
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Link copied', style: ts(12, color: T.ink)),
                                backgroundColor: T.surface,
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          },
                          child: const Icon(Icons.copy_rounded, size: 14, color: T.muted),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 18),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text('Close', style: ts(12.5, color: T.muted)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
