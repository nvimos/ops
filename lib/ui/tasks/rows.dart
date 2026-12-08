import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../tasks/browser.dart';
import '../../tasks/deadlines.dart';
import '../../tasks/inbox.dart';
import '../../tasks/markdown.dart';
import '../../tasks/model.dart';
import '../../tasks/sorter.dart';
import '../../tasks/workspace.dart';
import '../theme.dart';
import '../widgets.dart';
import 'deadline_row.dart';
import 'detail_parts.dart';
import 'due_label.dart';
import 'icons.dart';
import 'rich.dart';
import '../pointer_tooltip.dart';

/// The main list's rows: group headers and items, fixed height so J/K can scroll to an index.
class TaskRows extends StatefulWidget {
  const TaskRows({
    super.key,
    required this.rows,
    required this.ws,
    required this.selected,
    required this.current,
    required this.isCurrent,
    required this.scroll,
    this.scrolls = true,
    required this.headerIcons,
    required this.onTap,
    required this.today,
    this.empty = 'Nothing here.',
  });

  /// For the colours of the due dates.
  final DateTime today;

  /// What a list with no rows says.
  final String empty;

  static const rowHeight = 36.0;

  final List<ListRow> rows;
  final Workspace ws;

  /// The selected item; only the rows' highlight listens to it, their content stays.
  final ValueListenable<Object?> selected;

  /// The row the selected item was picked on, and whether row `i` is the one current row (an item
  /// grouped by label shows twice; only one of them is lit).
  final Listenable current;
  final bool Function(int row) isCurrent;
  final ScrollController scroll;

  /// False while the wheel steps through the rows instead (see `WheelMode`): no scrolling by it.
  final bool scrolls;

  /// Group titles are statuses or stages: show their icon.
  final bool headerIcons;
  final void Function(Object? key, int row) onTap;

  @override
  State<TaskRows> createState() => _TaskRowsState();
}

/// What a row shows besides its item: a task's change and branch, a change's task. While the item
/// is the same object and these are equal to the last build's, the row's content widget is handed
/// on as it was and Flutter skips its subtree: a planning reload of one file replaces one `Task`,
/// the other rows keep their widgets (TASK-266). `null`: no cache for this kind of row.
(Object?, Object?)? _rowDeps(Object data, Workspace ws) => switch (data) {
  Task t => (ws.changeFor(t), ws.branchFor(t)),
  Change c => (ws.taskFor(c), null),
  _ => null,
};

typedef _Kept = ({Object data, (Object?, Object?) deps, Widget content});

class _TaskRowsState extends State<TaskRows> {
  var _kept = <Object, _Kept>{};
  var _used = <Object, _Kept>{};

  Widget _row(Object data) => SizedBox(height: TaskRows.rowHeight, child: rowContent(data, widget.ws, widget.today));

  /// The content of the row for [data]; the same instance as last time while nothing it shows changed.
  Widget _content(Object key, Object data) {
    final deps = _rowDeps(data, widget.ws);
    if (deps == null) return _row(data);
    final old = _used[key] ?? _kept[key];
    if (old != null && identical(old.data, data) && old.deps == deps) return (_used[key] = old).content;
    final content = _row(data);
    _used[key] = (data: data, deps: deps, content: content);
    return content;
  }

  /// A new day recolours the due dates: no row may be kept over it.
  @override
  void didUpdateWidget(TaskRows old) {
    super.didUpdateWidget(old);
    if (old.today == widget.today) return;
    _kept = {};
    _used = {};
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    if (rows.isEmpty) return Empty(widget.empty);
    // A new build of the list: what the last one used is what may be kept.
    _kept = _used;
    _used = {};
    return ListView.builder(
      controller: widget.scroll,
      physics: widget.scrolls ? null : const NeverScrollableScrollPhysics(),
      itemExtent: TaskRows.rowHeight,
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final r = rows[i];
        if (r.isHeader) return GroupHeader(title: r.title!, count: r.count!, icon: widget.headerIcons);
        return ListenableBuilder(
          listenable: Listenable.merge([widget.selected, widget.current]),
          builder: (context, content) => HoverRow(
            selected: widget.selected.value == r.key && widget.isCurrent(i),
            onTap: () => widget.onTap(r.key, i),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: content!,
          ),
          child: _content(r.key!, r.data!),
        );
      },
    );
  }
}

/// The row widget for what a list item holds.
Widget rowContent(Object data, Workspace ws, DateTime today) => switch (data) {
  Deadline d => DeadlineRow(d, today),
  Task t => TaskRow(t, ws, today),
  Change c => ChangeRow(c, ws, today),
  InboxItem i => InboxRow(i, today),
  LegacyItem l => LegacyRow(l, ws.promotedAs(l)),
  Requirement r => SpecRow(r, ws),
  String name => MilestoneRow(name, ws),
  _ => const SizedBox(),
};

/// One column of a list: its label, the sort a click on it picks, and the room its cells take
/// in the rows ([width] null: the column that takes the rest).
class ColumnLabel {
  const ColumnLabel(this.label, {this.mode, this.width, this.indent = 0, this.right = false, this.tip});

  final String label;
  final SortMode<dynamic>? mode;
  final double? width;

  /// The gap the rows leave before the cell's text (a `_Trailing`'s left padding).
  final double indent;
  final bool right;

  /// The column's full name, for a short label (`Pri`).
  final String? tip;
}

/// The labels above a list, each over the cells it names; no dividers, the rows stay as they are.
/// A click on a label sorts by its column, a second click turns the order round.
class ListColumns extends StatelessWidget {
  const ListColumns({super.key, required this.sorter, required this.columns});

  static const height = 22.0;

  final Sorter<dynamic> sorter;

  /// The labels for the width the rows get (rows drop columns when narrow; so do the labels).
  final List<ColumnLabel> Function(double width) columns;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: LayoutBuilder(
      builder: (context, box) => ListenableBuilder(
        listenable: sorter,
        builder: (context, _) => Row(children: [for (final c in columns(box.maxWidth)) _cell(c)]),
      ),
    ),
  );

  Widget _cell(ColumnLabel c) {
    final label = Padding(
      padding: EdgeInsets.only(left: c.indent),
      child: Align(
        alignment: c.right ? Alignment.centerRight : Alignment.centerLeft,
        child: c.label.isEmpty || c.mode == null
            ? Text(c.label, style: T.tiny, maxLines: 1, softWrap: false, overflow: TextOverflow.visible)
            : _SortLabel(c, sorter),
      ),
    );
    return c.width == null ? Expanded(child: label) : SizedBox(width: c.width, child: label);
  }
}

class _SortLabel extends StatelessWidget {
  const _SortLabel(this.c, this.sorter);

  final ColumnLabel c;
  final Sorter<dynamic> sorter;

  @override
  Widget build(BuildContext context) {
    final on = identical(sorter.mode, c.mode);
    final name = (c.tip ?? c.label).toLowerCase();
    final tip = on
        ? 'Sorted by $name, ${sorter.descending ? 'descending' : 'ascending'}; click to reverse'
        : 'Sort by $name';
    // Narrow columns (an icon's width) let the label run past their edge instead of failing layout.
    return OverflowBox(
      maxWidth: double.infinity,
      alignment: c.right ? Alignment.centerRight : Alignment.centerLeft,
      child: Tip(
        tip,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => sorter.sortBy(c.mode!),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(c.label, style: on ? T.tiny.copyWith(color: C.text, fontWeight: FontWeight.w600) : T.tiny),
                if (on) Icon(sorter.descending ? Icons.arrow_downward : Icons.arrow_upward, size: 11, color: C.text),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The column labels of a view, matching the cells its rows lay out (see each row below).
Widget listColumns(TaskBrowser b) => switch (b.view) {
  TView.deadlines => ListColumns(
    sorter: b.deadlineSort,
    columns: (w) => [
      const ColumnLabel('', width: DeadlineRow.iconWidth),
      ColumnLabel('ID', mode: b.deadlineCols.id, width: DeadlineRow.idWidth),
      ColumnLabel('Title', mode: b.deadlineCols.title),
      ColumnLabel('Due', mode: b.deadlineCols.due, width: DueLabel.width, right: true),
    ],
  ),
  TView.tasks => ListColumns(
    sorter: b.taskSort,
    columns: (w) => [
      ColumnLabel('Pri', mode: b.taskCols.priority, width: 24, tip: 'Priority'),
      ColumnLabel('ID', mode: b.taskCols.id, width: 62),
      ColumnLabel('St', mode: b.taskCols.status, width: 24, tip: 'Status'),
      ColumnLabel('Title', mode: b.taskCols.title),
      if (w > 420) ColumnLabel('Checks', mode: b.taskCols.checks, width: _Checks.width, indent: _Checks.gap),
    ],
  ),
  TView.changes => ListColumns(
    sorter: b.changeSort,
    columns: (w) => [
      ColumnLabel('St', mode: b.changeCols.stage, width: 24, tip: 'Stage'),
      ColumnLabel('Title', mode: b.changeCols.title),
      if (w > ChangeRow.wideAt) ...[
        ColumnLabel('Task', mode: b.changeCols.task, width: ChangeRow.taskWidth, indent: 8),
        ColumnLabel('Archived', mode: b.changeCols.archived, width: ChangeRow.dateWidth, indent: 8),
        ColumnLabel('Checks', mode: b.changeCols.checks, width: _Checks.width, indent: _Checks.gap),
      ],
    ],
  ),
  TView.inbox => ListColumns(
    sorter: b.inboxSort,
    columns: (w) => [
      const ColumnLabel('', width: 24),
      ColumnLabel('ID', mode: b.inboxCols.id, width: 62),
      ColumnLabel('Title', mode: b.inboxCols.title),
      ColumnLabel('Reason', mode: b.inboxCols.why, width: 80, right: true),
    ],
  ),
  TView.specs => ListColumns(
    sorter: b.specSort,
    columns: (w) => [
      const ColumnLabel('', width: 25),
      ColumnLabel('Requirement', mode: b.specCols.name),
      ColumnLabel('Scenarios', mode: b.specCols.scenarios, width: SpecRow.countWidth, right: true),
      ColumnLabel('Changes', mode: b.specCols.changes, width: SpecRow.countWidth, right: true),
    ],
  ),
  TView.legacy => ListColumns(
    sorter: b.legacySort,
    columns: (w) => [
      ColumnLabel('Done', mode: b.legacyCols.done, width: 25),
      ColumnLabel('Text', mode: b.legacyCols.text),
      if (w > LegacyRow.wideAt) ColumnLabel('Section', mode: b.legacyCols.section, width: _Section.width, right: true),
    ],
  ),
  TView.milestones => ListColumns(
    sorter: b.milestoneSort,
    columns: (w) => [
      const ColumnLabel('', width: 25),
      ColumnLabel('Milestone', mode: b.milestoneCols.name),
      ColumnLabel('Date', mode: b.milestoneCols.due, width: MilestoneRow.dateWidth, right: true),
      ColumnLabel('Changes', mode: b.milestoneCols.changes, width: MilestoneRow.countWidth, right: true),
      ColumnLabel('Done', mode: b.milestoneCols.done, width: MilestoneRow.doneWidth, right: true),
    ],
  ),
};

class GroupHeader extends StatelessWidget {
  const GroupHeader({super.key, required this.title, required this.count, required this.icon});

  final String title;
  final int count;
  final bool icon;

  @override
  Widget build(BuildContext context) => Container(
    color: C.surface,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Row(
      children: [
        if (icon) ...[StatusIcon(title, size: 13), const SizedBox(width: 8)],
        Text(title, style: T.body.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(width: 8),
        Text('$count', style: T.tiny),
      ],
    ),
  );
}

/// A fixed-width monospace id column.
class IdText extends StatelessWidget {
  const IdText(this.id, {super.key});

  final String id;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 62,
    child: Text(
      id,
      style: const TextStyle(fontSize: 12, fontFamily: mono, color: C.faint),
      overflow: TextOverflow.ellipsis,
    ),
  );
}

/// An icon with a tooltip, after a small gap.
class HintIcon extends StatelessWidget {
  const HintIcon(this.icon, this.tip, {super.key, this.color = C.muted});

  final IconData icon;
  final String tip;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 8),
    child: Tooltip(positionDelegate: pointerTooltipPosition, message: tip, child: Icon(icon, size: 14, color: color)),
  );
}

/// The date of a dated task or proposal, before the row's last columns; nothing without one.
class _Due extends StatelessWidget {
  const _Due(this.day, this.today, {required this.open});

  final DateTime? day;
  final DateTime today;
  final bool open;

  @override
  Widget build(BuildContext context) => day == null
      ? const SizedBox.shrink()
      : Padding(padding: const EdgeInsets.only(left: 6), child: DueLabel(day!, today: today, open: open));
}

class TaskRow extends StatelessWidget {
  const TaskRow(this.t, this.ws, this.today, {super.key});

  final Task t;
  final Workspace ws;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final checks = [...t.acceptance, ...t.verify];
    final change = ws.changeFor(t);
    final branch = ws.branchFor(t);
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          PriorityIcon(t.priority),
          const SizedBox(width: 10),
          IdText(t.id),
          StatusIcon(t.status),
          const SizedBox(width: 10),
          Expanded(child: RichLine(t.title, maxLines: 1)),
          if (branch != null) HintIcon(Icons.call_split, branch, color: C.green),
          if (change != null) HintIcon(Icons.description_outlined, change.title, color: statusColor(change.stage)),
          if (box.maxWidth > 640)
            for (final l in t.labels.take(2)) Padding(padding: const EdgeInsets.only(left: 6), child: labelPill(l)),
          _Due(t.due, today, open: TaskBrowser.isOpen(t)),
          if (box.maxWidth > 420) _Checks(checks),
        ],
      ),
    );
  }
}

/// The progress column of a row: the same width in every row, empty when there are no checks,
/// so the bars and counts line up like columns.
class _Checks extends StatelessWidget {
  const _Checks(this.checks);

  static const double bar = 30, count = 38, gap = 10;

  /// The whole cell, the gap included (the column label takes the same).
  static const double width = gap + bar + 6 + count;

  final List<Check> checks;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: gap),
    child: SizedBox(
      width: bar + 6 + count,
      child: Progress(checks.where((c) => c.done).length, checks.length, width: bar, countWidth: count),
    ),
  );
}

class ChangeRow extends StatelessWidget {
  const ChangeRow(this.c, this.ws, this.today, {super.key});

  final Change c;
  final Workspace ws;
  final DateTime today;

  /// From this width the task, date and checks show; each in a cell of its own width, so they line
  /// up under their column labels.
  static const double wideAt = 560, taskWidth = 72, dateWidth = 78;

  @override
  Widget build(BuildContext context) {
    final t = ws.taskFor(c);
    final date = c.archiveDate;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > wideAt;
        return Row(
          children: [
            StatusIcon(c.stage),
            const SizedBox(width: 10),
            Expanded(child: RichLine(c.title, maxLines: 1)),
            if (c.deltas.isNotEmpty) ...[const SizedBox(width: 8), Pill('${c.deltas.length} req', color: C.purple)],
            _Due(c.due, today, open: proposalOpen(c)),
            if (wide) SizedBox(width: taskWidth, child: t == null ? null : _Trailing(t.id, code: true)),
            if (wide) SizedBox(width: dateWidth, child: date == null ? null : _Trailing(fmtDate(date))),
            if (wide) _Checks(c.allChecks),
          ],
        );
      },
    );
  }
}

/// Small text at the end of a row.
class _Trailing extends StatelessWidget {
  const _Trailing(this.text, {this.code = false});

  final String text;
  final bool code;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 8),
    child: Text(text, style: code ? const TextStyle(fontSize: 11, fontFamily: mono, color: C.faint) : T.tiny),
  );
}

class InboxRow extends StatelessWidget {
  const InboxRow(this.i, this.today, {super.key});

  final InboxItem i;
  final DateTime today;

  /// The date of the task or proposal the line is about.
  Widget _due() => switch (i) {
    InboxItem(task: final t?) => _Due(t.due, today, open: TaskBrowser.isOpen(t)),
    InboxItem(change: final c?) => _Due(c.due, today, open: proposalOpen(c)),
    _ => const SizedBox.shrink(),
  };

  @override
  Widget build(BuildContext context) {
    final (Widget icon, String id, String title) = switch (i) {
      InboxItem(task: final t?) => (StatusIcon(t.status), t.id, t.title),
      InboxItem(change: final c?) => (StatusIcon(c.stage), 'change', c.title),
      InboxItem(legacy: final l?) => (const Icon(Icons.history, size: 15, color: C.yellow), l.group, l.text),
      InboxItem(branch: final b?) => (const Icon(Icons.call_split, size: 15, color: C.green), 'branch', b.subject),
      _ => (const SizedBox(width: 14), '', ''),
    };
    return Row(
      children: [
        icon,
        const SizedBox(width: 10),
        IdText(id),
        Expanded(child: RichLine(title, maxLines: 1)),
        _due(),
        const SizedBox(width: 10),
        Flexible(child: Text(i.why, style: T.tiny, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right)),
      ],
    );
  }
}

class SpecRow extends StatelessWidget {
  const SpecRow(this.r, this.ws, {super.key});

  final Requirement r;
  final Workspace ws;

  /// The scenario and change counts each take a cell this wide, right-aligned under their labels.
  static const double countWidth = 90;

  @override
  Widget build(BuildContext context) {
    final n = ws.changesTouching(r.name).length;
    final s = r.scenarios.length;
    return Row(
      children: [
        const Icon(Icons.rule, size: 15, color: C.muted),
        const SizedBox(width: 10),
        Expanded(child: RichLine(r.name, maxLines: 1)),
        _count(s > 0 ? '$s scenario${s == 1 ? '' : 's'}' : null),
        _count(n > 0 ? '$n change${n == 1 ? '' : 's'}' : null),
      ],
    );
  }

  Widget _count(String? text) =>
      SizedBox(width: countWidth, child: text == null ? null : Align(alignment: Alignment.centerRight, child: _Trailing(text)));
}

class LegacyRow extends StatelessWidget {
  const LegacyRow(this.l, this.promoted, {super.key});

  final LegacyItem l;
  final String? promoted;

  /// From this width the section shows.
  static const double wideAt = 560;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Row(
      children: [
        Icon(
          l.done ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
          size: 15,
          color: l.done ? C.faint : C.muted,
        ),
        const SizedBox(width: 10),
        Expanded(child: RichLine(l.text, maxLines: 1, style: T.body.copyWith(color: l.done ? C.muted : C.text))),
        if (l.untested) ...[const SizedBox(width: 8), const Pill('untested', color: C.yellow)],
        if (promoted != null) _Promoted(promoted!),
        if (box.maxWidth > wideAt) _Section(l.section),
      ],
    ),
  );
}

class _Promoted extends StatelessWidget {
  const _Promoted(this.id);

  final String id;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 8),
    child: Text(id, style: const TextStyle(fontSize: 11, fontFamily: mono, color: C.accent)),
  );
}

class _Section extends StatelessWidget {
  const _Section(this.text);

  final String text;

  /// The cell with its gap.
  static const double width = 170;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 10),
    child: SizedBox(
      width: width - 10,
      child: Text(text, style: T.tiny, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right),
    ),
  );
}

class MilestoneRow extends StatelessWidget {
  const MilestoneRow(this.name, this.ws, {super.key});

  final String name;
  final Workspace ws;

  /// The date, the count and the progress each in a cell of a fixed width, under their labels.
  static const double dateWidth = 80, countWidth = 130, doneWidth = 10 + 50 + 6 + doneCount;

  /// The "done/total" text of the progress, fixed so the bars line up.
  static const double doneCount = 38;

  @override
  Widget build(BuildContext context) {
    final list = milestoneChanges(ws, name);
    final tasks = ws.tasksOf(name);
    final date = ws.milestones.where((m) => m.name == name).firstOrNull?.date;
    final open = name == openMilestone;
    return Row(
      children: [
        Icon(open ? Icons.outlined_flag : Icons.flag, size: 15, color: open ? C.yellow : C.accent),
        const SizedBox(width: 10),
        Expanded(child: Text(name, style: T.body)),
        _cell(dateWidth, date == null ? null : Text(fmtDate(date), style: T.tiny)),
        _cell(
          countWidth,
          Text(
            '${list.length} changes${tasks.isEmpty ? '' : ' · ${tasks.length} tasks'}',
            style: T.tiny,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        _cell(
          doneWidth,
          Progress(
            list.where((c) => c.stage == 'Completed').length + tasks.where(taskDone).length,
            list.length + tasks.length,
            width: 50,
            countWidth: doneCount,
          ),
        ),
      ],
    );
  }

  static Widget _cell(double width, Widget? child) =>
      SizedBox(width: width, child: child == null ? null : Align(alignment: Alignment.centerRight, child: child));
}
