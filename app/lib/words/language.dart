import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tr.dart' as words;

export 'tr.dart' show Language;

const _key = 'language';

/// Before the first text. Without a screen too: for notifications.
Future<void> loadLanguage() async {
  final code = (await SharedPreferences.getInstance()).getString(_key);
  words.language = words.Language.values.where((l) => l.code == code).firstOrNull;
  _chosen = code == null ? null : words.language;
}

words.Language? _chosen;

/// What the user chose, on this device. Null: the language of the device.
class ChosenLanguage extends Notifier<words.Language?> {
  @override
  words.Language? build() => _chosen;

  Future<void> choose(words.Language? to) async {
    words.language = _chosen = to;
    state = to;
    final prefs = await SharedPreferences.getInstance();
    to == null ? await prefs.remove(_key) : await prefs.setString(_key, to.code);
  }
}

final languageProvider = NotifierProvider<ChosenLanguage, words.Language?>(ChosenLanguage.new);

/// Builds all below it again when the language changes, for texts are not
/// something that widgets depend on.
class InLanguage extends ConsumerStatefulWidget {
  const InLanguage({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<InLanguage> createState() => _InLanguageState();
}

class _InLanguageState extends ConsumerState<InLanguage> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) => _again();

  void _again() {
    void visit(Element e) {
      e.markNeedsBuild();
      e.visitChildren(visit);
    }

    if (mounted) context.visitChildElements(visit);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(languageProvider, (_, _) => _again());
    return widget.child;
  }
}
