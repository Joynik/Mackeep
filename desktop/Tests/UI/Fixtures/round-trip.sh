#!/bin/sh
# Exercise the repository CLI in the test app's disposable HOME. The sandboxed
# XCTest runner cannot read that directory, so check the bytes here.
set -eu
case "$HOME" in
    /private/tmp/mackeep-ui-*/*) exit 64 ;;
    /private/tmp/mackeep-ui-*) ;;
    *) exit 64 ;;
esac
root=$(cd "$(dirname "$0")/../../../.." && pwd)
cli="$root/.venv/bin/mackeep-cli"
file="$HOME/example.txt"
saved="$HOME/storage/Mackeep/example.txt"
if [ ! -e "$HOME" ]; then
    umask 077
    mkdir "$HOME"
    mkdir -p "$HOME/.mackeep" "$HOME/storage/Mackeep"
    printf '[storage]\nengine = file_system\npath = %s/storage\n[applications_to_sync]\ndemo\n' "$HOME" > "$HOME/.mackeep.cfg"
    printf '[application]\nname = Demo\n[configuration_files]\nexample.txt\n' > "$HOME/.mackeep/demo.cfg"
    if [ "${TEST_TEMPLATES:-}" = 1 ]; then
        printf '\n[projects]\nenabled = true\n' >> "$HOME/.mackeep.cfg"
        for name in Alpha Bravo Charlie Delta; do
            mkdir "$HOME/$name"
            data=$(printf '{"name":"%s","root":"%s/%s"}' "$name" "$HOME" "$name")
            "$cli" --json projects save --project-data="$data" >/dev/null
        done
    fi
    printf original > "$file"
fi
case "$*" in
    "--json backup")
        "$cli" "$@"
        [ "$(cat "$saved")" = original ]
        printf changed > "$file"
        ;;
    "--json restore --dry-run"|"--json restore --selection --dry-run"|"--json restore --dry-run --selection")
        [ "$(cat "$file")" = changed ]
        exec "$cli" "$@"
        ;;
    "--json restore --force"|"--json restore --selection --force")
        [ "$(cat "$file")" = changed ]
        "$cli" "$@"
        [ "$(cat "$file")" = original ]
        ;;
    *) exec "$cli" "$@" ;;
esac
