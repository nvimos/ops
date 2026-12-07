; Send a key sequence to the Ops window (pid from argv).
; Args: <pid> <sequence>
; sequence tokens separated by spaces, e.g.:
;   alt+6 enter down down gi
;   shift+c escape escape alt+]
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent false

if A_Args.Length < 2 {
  MsgBox "usage: keys.ahk <pid> <token>..."
  ExitApp 2
}

pid := Integer(A_Args[1])
tokens := []
Loop A_Args.Length - 1
  tokens.Push(A_Args[A_Index + 1])

if !WinExist("ahk_pid " pid) {
  FileAppend "no window for pid " pid "`n", "*"
  ExitApp 1
}

WinActivate "ahk_pid " pid
if !WinWaitActive("ahk_pid " pid, , 5) {
  FileAppend "WinWaitActive failed`n", "*"
  ExitApp 1
}
Sleep 200

for token in tokens {
  t := StrLower(token)
  switch t {
    case "enter": Send "{Enter}"
    case "escape": Send "{Escape}"
    case "down": Send "{Down}"
    case "up": Send "{Up}"
    case "tab": Send "{Tab}"
    case "gi":
      Send "g"
      Sleep 40
      Send "i"
    case "alt+]": Send "!]"
    case "alt+[": Send "!["
    case "shift+c": Send "+c"
    case "shift+p": Send "+p"
    default:
      if RegExMatch(t, "^alt\+(\d)$", &m) {
        Send "!" m[1]
      } else if RegExMatch(t, "^[a-z0-9]$") {
        Send t
      } else {
        FileAppend "unknown token: " token "`n", "*"
        ExitApp 2
      }
  }
  Sleep 120
}
ExitApp 0
