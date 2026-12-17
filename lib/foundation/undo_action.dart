/// A completed change and optional cleanup that must wait for the undo window.
class UndoAction {
  const UndoAction(this.restore, {this.expire});

  final void Function() restore;
  final void Function()? expire;
}
