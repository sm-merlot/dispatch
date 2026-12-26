import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../games/questions_french.dart';
import '../../chat/client.dart';
import '../../games/game.dart';
import '../../games/know.dart';
import '../../games/play.dart';
import '../../games/questions.dart';
import '../../words/tr.dart';

/// The sets that were written on this device.
class OwnQuestions extends AsyncNotifier<List<QuestionSet>> {
  static const _key = 'question_sets';

  @override
  Future<List<QuestionSet>> build() async => [
        for (final text in (await SharedPreferences.getInstance()).getStringList(_key) ?? const <String>[]) ?QuestionSet.read(text),
      ];

  /// Puts [now] in the place of [old]. Without one of them it is new, or gone.
  Future<void> put(QuestionSet? old, QuestionSet? now) async {
    final all = [...await future];
    final at = old == null ? -1 : all.indexOf(old);
    if (at >= 0) all.removeAt(at);
    if (now != null) all.insert(at < 0 ? all.length : at, now);
    await (await SharedPreferences.getInstance()).setStringList(_key, [for (final s in all) s.text]);
    state = AsyncData(all);
  }
}

final ownQuestionsProvider = AsyncNotifierProvider<OwnQuestions, List<QuestionSet>>(OwnQuestions.new);

/// Asks for a set of questions, and begins a game with some that were not asked
/// in [chat] before. Returns its id, or null.
Future<String?> newKnow(BuildContext context, ChatClient client, String chat) async {
  final set = await Navigator.of(context).push(MaterialPageRoute<QuestionSet>(fullscreenDialog: true, builder: (_) => const QuestionSetsPage()));
  if (set == null) return null;
  final before = {
    for (final g in client.games(chat).values) ...?g.know?.set.questions.map((q) => q.ask),
  };
  return client.startGame(chat, GameKind.know, word: set.some(before).text);
}

class QuestionSetsPage extends ConsumerWidget {
  const QuestionSetsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = ref.watch(ownQuestionsProvider).value ?? const [];
    void edit(QuestionSet? set) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _EditPage(set)));
    Widget tile(QuestionSet set, IconData icon, {bool mine = false}) => ListTile(
          leading: Icon(icon),
          title: Text(trQuestion(set.title)),
          subtitle: Text(tr('{0} questions', [set.questions.length])),
          trailing: mine ? IconButton(onPressed: () => edit(set), tooltip: tr('Edit'), icon: const Icon(Icons.edit_outlined)) : null,
          onTap: () => Navigator.of(context).pop(set),
        );
    return Scaffold(
      appBar: AppBar(title: Text(tr('How well do you know me?'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(tr('You both get the same questions, {0} at most. Say what you think, and guess what the other one says.', [QuestionSet.asked])),
                ),
                for (final (i, set) in questionSets.indexed)
                  tile(set, const [Icons.home_outlined, Icons.alt_route, Icons.star_outline, Icons.bolt_outlined, Icons.cloud_outlined, Icons.favorite_outline][i]),
                const Divider(),
                for (final set in own) tile(set, Icons.edit_note, mine: true),
                ListTile(
                  leading: const Icon(Icons.add),
                  title: Text(tr('Write your own')),
                  subtitle: Text(tr('You know the stories')),
                  onTap: () => edit(null),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One question while it is written.
class _Draft {
  _Draft([Question? q])
      : ask = TextEditingController(text: q?.ask),
        us = q == null || q.options.contains(Question.by),
        options = [for (final o in q == null || q.options.contains(Question.by) ? const ['', ''] : q.options) TextEditingController(text: o)];
  final TextEditingController ask;
  bool us;
  final List<TextEditingController> options;

  bool get empty => ask.text.trim().isEmpty && (us || options.every((o) => o.text.trim().isEmpty));
  Question? get question => Question.read(Question(
        ask.text.trim(),
        us ? Question.us : [for (final o in options) if (o.text.trim().isNotEmpty) o.text.trim()],
      ).line);

  void dispose() {
    ask.dispose();
    for (final o in options) {
      o.dispose();
    }
  }
}

class _EditPage extends ConsumerStatefulWidget {
  const _EditPage(this.set);
  final QuestionSet? set;

  @override
  ConsumerState<_EditPage> createState() => _EditPageState();
}

class _EditPageState extends ConsumerState<_EditPage> {
  static const _least = 3;
  late final _title = TextEditingController(text: widget.set?.title);
  late final _drafts = [for (final q in widget.set?.questions ?? const <Question>[]) _Draft(q), if (widget.set == null) _Draft()];
  final _gone = <_Draft>[];

  @override
  void dispose() {
    _title.dispose();
    for (final d in [..._drafts, ..._gone]) {
      d.dispose();
    }
    super.dispose();
  }

  Future<void> _put(QuestionSet? now) async {
    final navigator = Navigator.of(context);
    await ref.read(ownQuestionsProvider.notifier).put(widget.set, now);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final written = [for (final d in _drafts) if (!d.empty) d.question];
    final ready = _title.text.trim().isNotEmpty && written.length >= _least && !written.contains(null);
    InputDecoration field(String label) => InputDecoration(labelText: label, counterText: '', isDense: true, border: const OutlineInputBorder());
    void changed(String _) => setState(() {});
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.set == null ? tr('Your questions') : tr('Edit questions')),
        actions: [
          if (widget.set != null) IconButton(onPressed: () => _put(null), tooltip: tr('Delete'), icon: const Icon(Icons.delete_outline)),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: ready ? () => _put(QuestionSet(_title.text.trim(), [for (final q in written) q!])) : null,
              child: Text(tr('Save')),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(controller: _title, maxLength: 40, onChanged: changed, textCapitalization: TextCapitalization.sentences, decoration: field(tr('Name of the set'))),
                for (final (n, d) in _drafts.indexed)
                  Card(
                    key: ObjectKey(d),
                    margin: const EdgeInsets.only(top: 12),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          TextField(controller: d.ask, maxLength: Question.longest, onChanged: changed, textCapitalization: TextCapitalization.sentences, decoration: field(tr('Question {0}', [n + 1]))),
                          Row(
                            children: [
                              Expanded(
                                child: Wrap(
                                  spacing: 8,
                                  children: [
                                    ChoiceChip(label: Text(tr('One of us two')), selected: d.us, onSelected: (_) => setState(() => d.us = true)),
                                    ChoiceChip(label: Text(tr('Answers')), selected: !d.us, onSelected: (_) => setState(() => d.us = false)),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: () => setState(() => _gone.add(_drafts.removeAt(n))),
                                tooltip: tr('Remove question {0}', [n + 1]),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                          if (!d.us) ...[
                            for (final (i, o) in d.options.indexed)
                              TextField(controller: o, maxLength: 60, onChanged: changed, textCapitalization: TextCapitalization.sentences, decoration: field(tr('Answer {0}', [i + 1]))),
                            if (d.options.length < Question.most)
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: TextButton(onPressed: () => setState(() => d.options.add(TextEditingController())), child: Text(tr('Another answer'))),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: OutlinedButton.icon(onPressed: () => setState(() => _drafts.add(_Draft())), icon: const Icon(Icons.add), label: Text(tr('Another question'))),
                ),
                if (!ready) Text(tr('It needs a name, and {0} questions with two different answers or more.', [_least]), style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
