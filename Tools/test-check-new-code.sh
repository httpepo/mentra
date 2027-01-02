#!/bin/sh
cd "$(dirname "$0")/.." || exit 1
check=$PWD/Tools/check-new-code.py
scratch=$(mktemp -d) || exit 1
trap 'rm -rf "$scratch"' EXIT
failures=0
changes=0

expect() {
  want=$1 what=$2
  shift 2
  found=$("$check" "$@" 2>&1)
  code=$?
  case $want,$code,$found in
    nothing,0,) return ;;
    nothing,*) ;;
    *,1,*": error: $want"*) return ;;
  esac
  printf 'Tools/check-new-code.py should report %s in %s, but it exited with %s:\n%s\n\n' "$want" "$what" "$code" "$found" >&2
  failures=$((failures + 1))
}

expect_change() {
  changes=$((changes + 1))
  repository=$scratch/$changes
  mkdir -p "$repository/$(dirname "$3")" && cd "$repository" && git init -q . || exit 1
  printf '%b\n' "$4" > "$3"
  git add . && git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm before || exit 1
  printf '%b\n' "$5" > "$3"
  expect "$1" "$2" HEAD
}

comment='new or reworded comment'
expect "$comment" 'the AutoMix commit of 1.2.0' a392010^ a392010
expect "$comment" 'the header of Tools/make-icon.swift in 1.4.0' 2710182^ 2710182
expect nothing 'the commit of 1.2.0 that only cut comments' 11ac16a^ 11ac16a
expect nothing 'a commit of 1.3.0 without comments' 508ef02^ 508ef02

animation='SwiftUI animation that never ends'
expect "$animation" 'the AutoMix commit of 1.2.0' a392010^ a392010
expect "$animation" 'the Up Next commit of 1.2.0' 23e0cb8^ 23e0cb8
expect "$animation" 'the agent commit of 1.0.0' 371d001^ 371d001

permission='permission handled outside Core/Permissions'
expect "$permission" 'the location row of 1.0.0' 662efd7^ 662efd7
expect "$permission" 'the Apple Music button of 1.0.0' ee806a3^ ee806a3
expect "$permission" 'the calendar access row of 1.5.0' 5e14dc6^ 5e14dc6
expect "$permission" 'the Grant Access button of 1.0.0' 49031c8^ 49031c8
expect "$permission" 'the camera row of 1.0.0' 383d9e3^ 383d9e3

canvas='/// The window canvas: room for the largest island'
expect_change "$comment" 'an old comment with new words' Metrics.swift \
  "$canvas, its top curves and its shadow." "$canvas, its top curves and the overshoot as it opens."
expect_change nothing 'an old comment without its false part' Metrics.swift \
  "$canvas, its top curves and its shadow." "$canvas and its top curves."
expect_change "$comment" 'a heading in a script without an extension' tool '#!/bin/zsh\nrun' '#!/bin/zsh\n# MARK: Tools\nrun'
expect_change "$comment" 'a TO-DO after code' Size.swift 'let size = 3' 'let size = 3 // TODO: measure it'
expect_change "$comment" 'code turned into a comment' Size.swift 'let size = 3' '// let size = 3'
expect_change nothing 'slashes in a string' Page.swift 'let page = ""' 'let page = "https://example.com"'
expect_change nothing 'a comment that moves with its code' Size.swift \
  '/// Points.\nlet size = 3\nlet gap = 1' 'let gap = 1\n/// Points.\nlet size = 3'

view=Mentra/Features/Calendar/NowLine.swift
expect_change "$animation" 'a pulse that repeats' $view 'line' 'line.animation(.easeInOut.repeatForever(), value: on)'
expect_change nothing 'animations that end' $view 'Image(systemName: "bolt")' \
  'Image(systemName: "bolt").symbolEffect(.bounce, value: count)\nTimelineView(.everyMinute) { _ in }'
expect_change nothing 'an old animation with another pace' $view \
  'TimelineView(.animation(minimumInterval: 0.25)) { _ in }' 'TimelineView(.animation(minimumInterval: 1.0 / 3)) { _ in }'

pane=Mentra/Features/Dictation/DictationPane.swift
expect_change "$permission" 'a new permission asked for in its own pane' $pane 'Form { }' \
  'Form { Button("Turn On") { AVCaptureDevice.requestAccess(for: .audio) { _ in } } }'
expect_change "$permission" 'a status with words of its own' $pane 'Form { }' 'Form { LabeledContent("Microphone") { Text("Not Allowed") } }'
expect_change "$permission" 'a button with words of its own' $pane 'Form { }' 'Form { Button("Allow Microphone…") { service.ask() } }'
expect_change "$permission" 'a page of System Settings opened by hand' $pane 'Form { }' \
  'Form { Link("Settings", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!) }'
for call in 'CBCentralManager.authorization' 'AVAudioApplication.shared.recordPermission' 'CLServiceSession(authorization: .whenInUse)' \
  'store.requestAccess(to: .event) { _, _ in }' 'store.requestAccess(\n  for: .contacts) { _, _ in }' 'INPreferences.requestSiriAuthorization { _ in }'; do
  expect_change "$permission" "$call" $pane 'Form { }' "Form { }\nlet answer = $call"
done
expect_change nothing 'a new permission in the shared row' $pane 'Form { }' 'Form { PermissionRow(.microphone) }'
expect_change nothing 'a new permission declared in its place' Mentra/Core/Permissions/KnownPermissions.swift 'extension Permission { }' \
  'extension Permission { static let microphone = Permission("Microphone", page: "Privacy_Microphone", read: { .notAsked }, ask: { }) }'

expect_change nothing 'an approved text about something else' $pane 'Form { }' \
  'Form { Text("Denied") } // owner-approved: the login failed, until 2999-12-31, by Pepo'

approval='let size = 3 // owner-approved: a linter reads this line, until'
expect_change nothing 'an approval that still holds' Size.swift 'let size = 3' "$approval 2999-12-31, by Pepo"
expect_change nothing 'an approved animation' $view 'line' \
  'TimelineView(.animation) { _ in } // owner-approved: it leaves with the scan, until 2999-12-31, by Pepo'
expect_change 'approval ran out' 'an old approval' Size.swift "$approval 2020-01-01, by Pepo" "$approval 2020-01-01, by Pepo"

[ "$failures" -eq 0 ] || exit 1
echo "Tools/check-new-code.py reports what it should, and nothing else."
