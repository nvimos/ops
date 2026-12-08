// What is due (OpenSpec change `ops-deadlines`): every open task, proposal and milestone with a date,
// soonest first, and the groups the Deadlines view shows them in.

import 'browser.dart' show ChangeKey, MilestoneKey, TaskBrowser;
import 'model.dart';
import 'workspace.dart';

enum DueKind { task, proposal, milestone }

/// One dated thing: [key] is its selection key (what the detail panel shows).
class Deadline {
  Deadline(this.kind, this.key, this.id, this.title, this.day) : searchText = '$id $title'.toLowerCase();

  final DueKind kind;
  final Object key;
  final String id;
  final String title;
  final DateTime day;

  /// What the filter matches.
  final String searchText;
}

/// The calendar day of [t], without a time.
DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// Days from [today] to [day], negative when past. Counted in UTC: a day with a clock change in it is
/// still one day.
int daysUntil(DateTime day, DateTime today) =>
    DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;

const dueGroups = ['Overdue', 'Today', 'Next 7 days', 'Next 30 days', 'Later'];

String dueGroup(int days) => switch (days) {
  < 0 => dueGroups[0],
  0 => dueGroups[1],
  <= 7 => dueGroups[2],
  <= 30 => dueGroups[3],
  _ => dueGroups[4],
};

/// Overdue or due within a week: what the sidebar counts.
bool dueSoon(int days) => days <= 7;

/// A proposal that is still to be done: not archived, and its status neither Done nor Dropped
/// (setting a task Done writes `Status: Done` into its proposal, which is archived only later).
bool proposalOpen(Change c) => !c.archived && c.status != 'Done' && c.status != 'Dropped';

/// Everything open that has a date, soonest first; on one day tasks, then proposals, then
/// milestones. Tasks and proposals follow the project filter; milestones belong to every project.
List<Deadline> deadlinesOf(Workspace ws) {
  final out = [
    for (final t in ws.tasks)
      if (t.due case final day? when TaskBrowser.isOpen(t)) Deadline(DueKind.task, t.id, t.id, t.title, day),
    for (final c in ws.changes)
      if (c.due case final day? when proposalOpen(c)) Deadline(DueKind.proposal, ChangeKey(c.dir), c.id, c.title, day),
    for (final m in ws.milestoneFiles)
      if (m.date case final day? when !m.completed)
        Deadline(DueKind.milestone, MilestoneKey(m.name), m.id, m.name, day),
  ];
  // Stable by position: the sources are in id order already.
  final order = [for (var i = 0; i < out.length; i++) i]
    ..sort((a, b) {
      final byDay = out[a].day.compareTo(out[b].day);
      return byDay != 0 ? byDay : a.compareTo(b);
    });
  return [for (final i in order) out[i]];
}
