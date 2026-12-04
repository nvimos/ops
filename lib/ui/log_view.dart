import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/log_state.dart';
import 'page_step.dart';
import 'reveal.dart' show builtRowExtent;
import 'theme.dart';
import 'widgets.dart';
import 'pointer_tooltip.dart';

/// The Log mode: action reports and repository scans, newest first. Each row
/// opens to its full detail; the text is selectable.
class LogView extends StatefulWidget {
  const LogView({super.key, required this.log, this.focusNode, this.onOpenTask});

  final LogState log;
  final FocusNode? focusNode;

  /// Open a task in Tasks (an entry about a task offers it).
  final void Function(String id)? onOpenTask;

  @override
  State<LogView> createState() => LogViewState();
}

class LogViewState extends State<LogView> {
  final Set<int> _open = {};
  int _cursor = 0;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Page Up / Page Down (TASK-254): the list a view less one row, so the last row seen stays.
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final page = e is KeyUpEvent ? null : pageKey(e);
    if (page == null) return KeyEventResult.ignored;
    pagePane(_scroll, page, builtRowExtent(_scroll) ?? 24);
    return KeyEventResult.handled;
  }

  void _copySession() => Clipboard.setData(ClipboardData(text: widget.log.sessionText()));

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      onKeyEvent: _onKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PaneHeader(
            title: const Text('LOG'),
            trailing: [
              Semantics(
                container: true,
                child: IconButton(
                  icon: const Icon(Icons.copy, size: 16),
                  tooltip: 'Copy session: the log lines of this session to the clipboard',
                  mouseCursor: SystemMouseCursors.click,
                  onPressed: _copySession,
                ),
              ),
            ],
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.log,
              builder: (context, _) {
                final entries = widget.log.entries;
                if (entries.isEmpty) {
                  return const Center(child: Text('No actions yet.', style: T.small));
                }
                _cursor = _cursor.clamp(0, entries.length - 1);
                return ListView.builder(
                  controller: _scroll,
                  itemCount: entries.length,
                  itemBuilder: (context, i) => _row(entries[i], i),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(LogEntry entry, int index) {
    final open = _open.contains(index);
    return Tooltip(positionDelegate: pointerTooltipPosition, 
      message: open ? 'Fold this report' : 'Open the full report',
      child: HoverRow(
        selected: index == _cursor,
        onTap: () => setState(() {
          _cursor = index;
          _open.remove(index) || _open.add(index);
        }),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(width: 64, child: Text(entry.time, style: T.tiny)),
                Expanded(
                  child: Text(
                    entry.title,
                    style: entry.error
                        ? const TextStyle(fontSize: 12, color: C.red)
                        : T.body,
                  ),
                ),
                Icon(open ? Icons.expand_less : Icons.expand_more, size: 16, color: C.muted),
              ],
            ),
            if (open) _detail(entry),
          ],
        ),
      ),
    );
  }

  Widget _detail(LogEntry entry) {
    final id = entry.taskId;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectionArea(child: Text(entry.detail, style: T.code)),
          if (id != null && widget.onOpenTask != null)
            Semantics(
              container: true,
              child: Tooltip(positionDelegate: pointerTooltipPosition, 
                message: 'Open $id in Tasks',
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: TextButton(
                    onPressed: () => widget.onOpenTask!(id),
                    child: SelectionContainer.disabled(child: Text('Open $id')),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
