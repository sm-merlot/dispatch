import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../usage/usage.dart';
import '../words/tr.dart';

class SearchNotifier extends Notifier<String> {
  @override
  String build() => '';
  void set(String text) {
    if (state.isEmpty && text.isNotEmpty) used(Feature.search);
    state = text;
  }
}

/// Filters the list it is in, as one types.
class SearchField extends ConsumerStatefulWidget {
  const SearchField(this.provider, this.hint, {super.key});
  final NotifierProvider<SearchNotifier, String> provider;
  final String hint;

  @override
  ConsumerState<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<SearchField> {
  late final _text = TextEditingController(text: ref.read(widget.provider));

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _clear() {
    _text.clear();
    ref.read(widget.provider.notifier).set('');
  }

  @override
  Widget build(BuildContext context) {
    final empty = ref.watch(widget.provider).isEmpty;
    return TextField(
      controller: _text,
      onChanged: ref.read(widget.provider.notifier).set,
      onTapOutside: (_) => FocusScope.of(context).unfocus(),
      textInputAction: TextInputAction.search,
      autocorrect: false,
      decoration: InputDecoration(
        hintText: widget.hint,
        isDense: true,
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainer,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        prefixIcon: const Icon(Icons.search),
        suffixIcon: empty ? null : IconButton(onPressed: _clear, tooltip: tr('Clear'), icon: const Icon(Icons.close)),
      ),
    );
  }
}
