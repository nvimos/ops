/// One failed user action, with everything a person needs to see why.
///
/// Built where the failure is caught (the action knows its own parameters) and
/// handed to the notice bar and the Log, so both say the same thing.
class ActionFailure {
  const ActionFailure({required this.summary, required this.detail});

  /// One line, for the notice and the Log row.
  final String summary;

  /// The full story: origin, parameters, the command line, the tool's own text.
  final String detail;

  /// Wrap the text a backend returned, keeping git's own words.
  factory ActionFailure.fromText(
    String text, {
    required String origin,
    Map<String, Object?> params = const {},
    String? command,
  }) {
    final lines = <String>['origin: $origin'];
    if (params.isNotEmpty) {
      lines.addAll(params.entries.map((entry) => '${entry.key}: ${entry.value}'));
    }
    if (command != null) lines.add('command: $command');
    lines.add('error: $text');
    return ActionFailure(summary: _firstLine(text), detail: lines.join('\n'));
  }

  static String _firstLine(String text) {
    final line = text.split(RegExp(r'\r?\n')).firstWhere((line) => line.trim().isNotEmpty, orElse: () => text);
    return line.length > 200 ? '${line.substring(0, 197)}…' : line;
  }
}
