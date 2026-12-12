/// Which tags of a task name a project, in a planning folder several repositories share. A project
/// tag is `project:<name>`, or a plain tag listed in `projects:` of backlog/config.yml; any other
/// tag is a topic. `project_aliases: [other=name]` there gives a project another name.
class Projects {
  const Projects({this.listed = const {}, this.aliases = const {}, this.tagged = const {}});

  static const prefix = 'project:';

  /// `projects:` in config.yml.
  final Set<String> listed;

  /// Another name → the project it means.
  final Map<String, String> aliases;

  /// The names some task uses in a `project:` tag.
  final Set<String> tagged;

  /// The name a project goes by, for any of its names.
  String canonical(String name) => aliases[name] ?? name;

  /// The projects [labels] name.
  Set<String> of(List<String> labels) => {
    for (final l in labels)
      if (l.startsWith(prefix))
        canonical(l.substring(prefix.length))
      else if (listed.contains(canonical(l)))
        canonical(l),
  };

  /// Whether a task with [labels] shows in [project]: it names it, or no project at all (shared).
  /// In a folder that marks no projects, only a task with the tag belongs.
  bool shows(List<String> labels, String project) {
    final want = canonical(project);
    if (labels.any((l) => canonical(l) == want)) return true;
    final own = of(labels);
    return own.contains(want) || (own.isEmpty && (listed.isNotEmpty || tagged.isNotEmpty));
  }

  /// What to say when [project] is a name the planning folder knows nothing of, else null.
  String? unknown(String? project) {
    if (project == null || (listed.isEmpty && tagged.isEmpty)) return null;
    final name = canonical(project);
    if (listed.contains(name) || tagged.contains(name)) return null;
    return '"$project" is not a project in backlog/config.yml';
  }
}

/// `project_aliases: [away-team=away]` in backlog/config.yml.
Map<String, String> parseProjectAliases(List<String> lines) {
  for (final l in lines) {
    final m = RegExp(r'^project_aliases:\s*\[(.*)\]').firstMatch(l);
    if (m == null) continue;
    return {
      for (final e in m.group(1)!.split(','))
        if (e.replaceAll(RegExp('["\']'), '').split('=') case [final from, final to]) from.trim(): to.trim(),
    };
  }
  return {};
}
