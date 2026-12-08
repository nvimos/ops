<!-- vim: set nowrap fdm=marker: -->

# Plan: Decisions

Part of [PLAN.md](../PLAN.md). This file owns early decisions and what porting Purrage settled (not strictly normative).

## Decisions

_not strictly normative_

Initial one shot vibe code decisions (this section will disappear, it serves as notes, or running ideas).

| Topic       | Choice                                                                             |
|-------------|------------------------------------------------------------------------------------|
| Platform    | native Windows app; Flutter in `C:/tools/flutter`, Visual Studio 2022 C++ tools          |
| Connection  | TCP 127.0.0.1:6666 (`nvim --listen` or `:NvimosServe`); Dart can't open named pipes; supported remote is SSH port forwarding (see SECURITY.md); non-loopback is marked `remote, unencrypted` and not saved in Recent |
| Git         | the app runs no git itself; everything goes through the backend's `git.*`          |
| Editing     | Primarily in Neovim if it's open as a non-headless instance |
| Reference   | Purrage (`C:/Users/jazzo/ws/Purrage`) is the app Ops ports Add and Ignore and Repos from: its views, its `Prefs` and its `PLAN.md` are the reference when the two disagree about those modes |

### Porting Purrage (2026-11-19)

_not strictly normative_ — what the port settled, so it is not decided again by accident.

- The two ported modes keep Purrage's look where the user asked for it, and the app's own look
  elsewhere: folder/name columns and the folder amber from Purrage; the app's type scale, tints and
  icons
- no hover-only row buttons in either mode: Add and Ignore's buttons are always there, Repos has
  none, and every row action lives in the right-click menu (`HoverRow.onContextMenu` → `showMenu`,
  32 px items with a tooltip each)
  - exception, by the user (2026-11-19): the lines of the Ignore panes keep their hover buttons
    (Dirname, Delete) and also get a right-click menu (`ops-ignore-pane`)
- hover is input-modality-aware (Zed's GPUI rule): a key press suppresses the hover look, and the
  hover-only controls, until the pointer moves or a button goes down; a row scrolled under a resting
  mouse must not light up
- the side pane is one view at a time, remembered, with a remembered width — two independent toggles
  (rules _and_ preview open at once) were tried and dropped
- Add and Ignore's list steps with the wheel like every list, as in Purrage: Shift + wheel moves
  Settings' `wheelStep` (5 rows), the plain wheel the small move (a scroll, or one row in the wheel
  mode)
- the Ignore dialog writes only inside the repository: the folder's `.gitignore` (for a folder row,
  one inside it, whose rule is `*`), the project `.gitignore`, and `.git/info/exclude`
  - the global ignore file is real git (`core.excludesFile`) but is not offered: on this machine it
    is a `.txt` outside the repository, and the user does not want the dialog writing it
  - "root" means the repository root everywhere in the code and paths, but the dialog says _project_
    for the rule file at that root (`IgnoreTargetKind.projectGitignore`)
- Settings: Purrage's eight settings all exist here, and the delete pair (trash or for good, and
  whether to ask) is Purrage's default: the trash, and no question
- what the local backend lists: `git status --porcelain --untracked-files=all`, so untracked files
  come one by one and a folder row only arrives from the Neovim backend
  - a test repository with an empty `src/gen/` shows `?? src/` (git collapses it); to get
    `?? src/gen/` a test tracks a file in `src/` first
