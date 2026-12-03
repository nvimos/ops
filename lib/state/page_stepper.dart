/// Page Up / Page Down of a list whose rows and scroll position live in a widget (TASK-254): the
/// state calls [page], the list attached to it scrolls a page less one row and moves its selection.
/// False when no list is attached (the list isn't shown).
class PageStepper {
  void Function(int dir)? _target;

  void attach(void Function(int dir) target) => _target = target;

  void detach(void Function(int dir) target) {
    if (_target == target) _target = null; // a tear-off of the same method compares equal
  }

  bool page(int dir) {
    final t = _target;
    if (t == null) return false;
    t(dir);
    return true;
  }
}
