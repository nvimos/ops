; Send a key sequence to the Ops window (pid from argv).
; Args: <pid> <sequence>
; sequence tokens separated by spaces, e.g.:
;   alt+6 enter down down gi
;   shift+c escape escape alt+]
;   cc type:why? ctrl+enter      (type: sends each character as its own key)
; Nothing is sent unless the window is the active one, so keys never land elsewhere.
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent false

if A_Args.Length < 2 {
  FileAppend "usage: keys.ahk <pid> <token>...`n", "*"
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
; The mouse tokens below take x,y relative to the window's client area, as UIA reports it after
; ScreenToClient; keys stay on the window that won the foreground.
CoordMode "Mouse", "Client"

; Stop at once when another window took the foreground. "nothing sent yet" tells the harness a
; retry of the whole sequence cannot send a key twice.
sentAny := false
CheckActive(upcoming) {
  global pid, sentAny
  if !WinActive("ahk_pid " pid) {
    FileAppend "the window lost the foreground before: " upcoming (sentAny ? "" : " (nothing sent yet)") "`n", "*"
    ExitApp 1
  }
}

for token in tokens {
  CheckActive(token)
  if SubStr(token, 1, 5) = "type:" {
    for ch in StrSplit(SubStr(token, 6)) {
      CheckActive(token)
      sentAny := true
      Send "{" ch "}"
      Sleep 60
    }
    Sleep 120
    continue
  }
  sentAny := true
  if RegExMatch(token, "^click:(-?\d+),(-?\d+)$", &m) {
    MouseClick "Left", Integer(m[1]), Integer(m[2])
    Sleep 150
    continue
  }
  if RegExMatch(token, "^rclick:(-?\d+),(-?\d+)$", &m) {
    MouseClick "Right", Integer(m[1]), Integer(m[2])
    Sleep 150
    continue
  }
  if RegExMatch(token, "^dclick:(-?\d+),(-?\d+)$", &m) {
    MouseClick "Left", Integer(m[1]), Integer(m[2]), 2
    Sleep 150
    continue
  }
  if RegExMatch(token, "^move:(-?\d+),(-?\d+)$", &m) {
    MouseMove Integer(m[1]), Integer(m[2]), 0
    Sleep 150
    continue
  }
  if RegExMatch(token, "^drag:(-?\d+),(-?\d+),(-?\d+),(-?\d+)$", &m) {
    MouseMove Integer(m[1]), Integer(m[2]), 0
    Send "{LButton down}"
    MouseMove Integer(m[3]), Integer(m[4]), 20
    Send "{LButton up}"
    Sleep 200
    continue
  }
  t := StrLower(token)
  switch t {
    case "enter": Send "{Enter}"
    case "escape": Send "{Escape}"
    case "down": Send "{Down}"
    case "up": Send "{Up}"
    case "left": Send "{Left}"
    case "right": Send "{Right}"
    case "home": Send "{Home}"
    case "end": Send "{End}"
    case "pageup": Send "{PgUp}"
    case "pagedown": Send "{PgDn}"
    case "delete": Send "{Delete}"
    case "f5": Send "{F5}"
    case "tab": Send "{Tab}"
    case "shift+tab": Send "+{Tab}"
    case "space": Send "{Space}"
    case "ctrl+enter": Send "^{Enter}"
    case "ctrl+a": Send "^a"
    case "ctrl+c": Send "^c"
    case "shift+i": Send "+i"
    case "gi":
      Send "g"
      Sleep 40
      Send "i"
    case "alt+]": Send "!]"
    case "alt+[": Send "!["
    case "shift+c": Send "+c"
    case "shift+x": Send "+x"
    case "shift+p": Send "+p"
    default:
      if RegExMatch(t, "^alt\+([0-9a-z])$", &m) {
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
