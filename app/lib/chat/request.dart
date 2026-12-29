/// What a permission prompt asks for, from its text (`promptText`).
class Request {
  const Request({this.tool = '', this.detail = '', this.about = ''});

  /// Claude Code's name of it, such as Bash. Empty for any other question.
  final String tool;

  /// The command, the file or the address.
  final String detail;

  /// In the agent's own words, or the whole question. May be empty.
  final String about;

  // As the hook writes it (agents/workspace/hooks/dispatch-prompts.sh).
  static final _agent = RegExp(r'^\S+ needs permission for ([^\n]+):\n(.*)$', dotAll: true);
  static final _words = RegExp(r'^(.*)\n\(([^\n]+)\)$', dotAll: true);
  // As Quinn does.
  static final _run = RegExp(r"^I'd like to run this:\n```bash\n(.*)\n```$", dotAll: true);

  static Request parse(String text) {
    text = text.trim();
    if (_run.firstMatch(text) case final m?) return Request(tool: 'Bash', detail: m[1]!);
    final m = _agent.firstMatch(text);
    if (m == null) return Request(about: text);
    final tool = m[1]!, detail = m[2]!.trim();
    final words = tool == 'Bash' ? _words.firstMatch(detail) : null;
    return words == null ? Request(tool: tool, detail: detail) : Request(tool: tool, detail: words[1]!, about: words[2]!);
  }

  /// mcp__linear__save_issue is "linear: save issue".
  String get toolName => switch (RegExp(r'^mcp__(.+?)__(.+)$').firstMatch(tool)) {
        null => tool,
        final m => '${m[1]}: ${m[2]!.replaceAll('_', ' ')}',
      };
}
