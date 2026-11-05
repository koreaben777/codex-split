#!/bin/sh
set -eu
[ "$#" -eq 0 ] || { echo "Usage: sh scripts/check.sh" >&2; exit 64; }
cd "$(dirname "$0")/.."
test ! -L .build
test ! -L .test-data
test ! -L .build/module-cache
mkdir -p .build/module-cache .test-data
. scripts/sources.sh
swift_check() { # name, test entry, extra sources...
    name=$1; entry=$2; shift 2
    xcrun swiftc -whole-module-optimization -Onone -module-cache-path "$PWD/.build/module-cache" -import-objc-header Sources/Native.h .build/Native.o $SWIFT_LIBRARY "$@" "$entry" -o ".build/$name"
}
python3 Tests/harness_ownership_test.py
python3 Tests/install_work.py
xcrun clang -Wall -Wextra -Werror -c Sources/Native.c -o .build/Native.o
# Independent compiles run in parallel; every check below still runs alone, in the same order, after all builds finish.
build_pids=""
for suite in app-opening app-approval app-runtime app-trial work-adoption; do
    swift_check "$suite-check" "Tests/$suite/main.swift" & build_pids="$build_pids $!"
done
swift_check check Tests/main.swift & build_pids="$build_pids $!"
swift_check readiness-check Tests/readiness/main.swift & build_pids="$build_pids $!"
xcrun swiftc -module-cache-path "$PWD/.build/module-cache" Tests/FakeCLI.swift -o .build/fake-cli & build_pids="$build_pids $!"
for pid in $build_pids; do wait "$pid"; done
xcrun clang -Wall -Wextra -Werror Tests/NativeObserver.c .build/Native.o -o .build/native-observer-check
.build/native-observer-check "$PWD/.test-data/native-observer-$$.marker"
xcrun clang -Wall -Wextra -Werror Tests/NativePreparation.c .build/Native.o -o .build/native-preparation-check
.build/native-preparation-check
for suite in app-opening app-approval app-runtime app-trial work-adoption; do
    ".build/$suite-check"
done
python3 Tests/terminal_eof.py
.build/readiness-check
xcrun clang -Wall -Wextra -Werror Tests/NativeSignalRace.c -o .build/native-signal-race
python3 Tests/terminal.py
.build/check
sh scripts/build.sh
sh Tests/cli.sh
sh scripts/build-shortcuts.sh
sh Tests/shortcuts.sh
sh Tests/work_update.sh
python3 Tests/work_update_automation.py
sh Tests/work_update_transition.sh
python3 Tests/launcher_replacement_test.py
python3 Tests/work_backup_prune.py
python3 Tests/work_update_install.py
python3 Tests/work_update_candidate_stage.py
sh Tests/work_daily.sh
sh Tests/gui_dispatch.sh
sh scripts/build-work-daily.sh
python3 Tests/work_entry.py
python3 Tests/work_entry_install.py
python3 Tests/work_entry_build.py
sh scripts/build-work-entry.sh
