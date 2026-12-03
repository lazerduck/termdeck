#!/usr/bin/env bash

set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export PATH="$(go env GOPATH 2>/dev/null)/bin:$PATH"
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT

mkdir -p "$fixture/home" "$fixture/project" "$fixture/config/termdeck"
export HOME="$fixture/home" XDG_CONFIG_HOME="$fixture/config"
export TERMDECK_GLOBAL_COMMANDS="$fixture/config/termdeck/commands.yaml"
export TERMDECK_LOCAL_COMMANDS="$fixture/project/.termdeck.yaml"
export TERMDECK_GLOBAL_TASKFILE="$fixture/config/termdeck/Taskfile.yml"
cd "$fixture/project"

fail() { printf 'edit test: %s\n' "$*" >&2; exit 1; }
assert_same() { cmp -s "$1" "$2" || fail "unexpected change: $1"; }

reset_files() {
  cat > "$TERMDECK_GLOBAL_COMMANDS" <<'YAML'
version: 3
metadata:
  keep: [one, two]
commands:
  - name: Before
    command: echo before
    description: Keep me
  - name: Target
    command: echo target
    description: Original target
  - name: Survivor
    command: echo survivor
YAML
  cat > "$TERMDECK_LOCAL_COMMANDS" <<'YAML'
version: 4
commands:
  - name: Local Target
    command: echo local-target
YAML
  cat > Taskfile.yml <<'YAML'
version: '3'
tasks:
  demo:
    desc: Fixture task
    cmds:
      - echo task-ran
YAML
  cp "$TERMDECK_GLOBAL_COMMANDS" "$fixture/global-before"
  cp "$TERMDECK_LOCAL_COMMANDS" "$fixture/local-before"
  cp Taskfile.yml "$fixture/task-before"
}

assert_unchanged() {
  assert_same "$TERMDECK_GLOBAL_COMMANDS" "$fixture/global-before"
  assert_same "$TERMDECK_LOCAL_COMMANDS" "$fixture/local-before"
}

# $1=file $2=name $3=expected command ($'-' to skip) $4=expected description ($'-' to skip)
assert_entry() {
  python3 - "$1" "$2" "$3" "$4" <<'PY' || fail "entry assertion failed: $2"
import sys
import yaml
path, name, expected_command, expected_description = sys.argv[1:]
with open(path, encoding="utf-8") as handle:
    document = yaml.safe_load(handle)
entry = next(
    e for e in document["commands"]
    if isinstance(e, dict) and e.get("name") == name
)
if expected_command != "-" and entry.get("command") != expected_command:
    sys.exit("command mismatch for %s: %r != %r" % (name, entry.get("command"), expected_command))
if expected_description != "-" and entry.get("description") != expected_description:
    sys.exit("description mismatch for %s: %r != %r" % (name, entry.get("description"), expected_description))
PY
}

# $1=file $2+=expected names in order
assert_order() {
  python3 - "$1" "${@:2}" <<'PY' || fail "entry order mismatch"
import sys
import yaml
path = sys.argv[1]
expected = sys.argv[2:]
with open(path, encoding="utf-8") as handle:
    document = yaml.safe_load(handle)
actual = [e.get("name") for e in document["commands"] if isinstance(e, dict)]
if actual != list(expected):
    sys.exit("order %r != %r" % (actual, list(expected)))
PY
}

expect_error() {
  local expected=$1 status
  shift
  if "$root/bin/termdeck" edit "$@" >"$fixture/stdout" 2>"$fixture/stderr"; then
    fail "invalid edit succeeded: $*"
  else
    status=$?
  fi
  [[ $status == 1 ]] || fail "unexpected error status: $status"
  grep -Fq -- "$expected" "$fixture/stderr" || fail "missing error diagnostic: $expected"
  [[ ! -s "$fixture/stdout" ]] || fail "error printed success output"
  assert_unchanged
}

# command only, global scope
reset_files
output=$("$root/bin/termdeck" edit --global --name Target --command 'echo new-target')
[[ "$output" == "updated 'Target' in $TERMDECK_GLOBAL_COMMANDS" ]] || fail "global command edit: $output"
assert_entry "$TERMDECK_GLOBAL_COMMANDS" Target 'echo new-target' 'Original target'
assert_order "$TERMDECK_GLOBAL_COMMANDS" Before Target Survivor
assert_same "$TERMDECK_LOCAL_COMMANDS" "$fixture/local-before"

# description only, global scope
reset_files
output=$("$root/bin/termdeck" edit --global --name Target --description 'New description')
[[ "$output" == "updated 'Target' in $TERMDECK_GLOBAL_COMMANDS" ]] || fail "global description edit: $output"
assert_entry "$TERMDECK_GLOBAL_COMMANDS" Target 'echo target' 'New description'

# name only (rename in place), global scope: order preserved
reset_files
output=$("$root/bin/termdeck" edit --global --name Target --new-name 'Renamed')
[[ "$output" == "updated 'Target' in $TERMDECK_GLOBAL_COMMANDS" ]] || fail "global rename: $output"
assert_entry "$TERMDECK_GLOBAL_COMMANDS" Renamed 'echo target' 'Original target'
assert_order "$TERMDECK_GLOBAL_COMMANDS" Before Renamed Survivor

# combined fields at once, global scope; version and metadata preserved
reset_files
output=$("$root/bin/termdeck" edit --global --name Target --command 'echo combined' --description 'Combined' --new-name 'Combined target')
[[ "$output" == "updated 'Target' in $TERMDECK_GLOBAL_COMMANDS" ]] || fail "global combined edit: $output"
assert_entry "$TERMDECK_GLOBAL_COMMANDS" 'Combined target' 'echo combined' 'Combined'
assert_order "$TERMDECK_GLOBAL_COMMANDS" Before 'Combined target' Survivor
python3 - "$TERMDECK_GLOBAL_COMMANDS" <<'PY' || fail "metadata/version not preserved"
import sys
import yaml
document = yaml.safe_load(open(sys.argv[1]))
assert document.get("version") == 3, document
assert document.get("metadata") == {"keep": ["one", "two"]}, document
PY

# local scope: local edited, global file byte-unchanged
reset_files
output=$("$root/bin/termdeck" edit --local --name 'Local Target' --command 'echo edited-local')
[[ "$output" == "updated 'Local Target' in $TERMDECK_LOCAL_COMMANDS" ]] || fail "local edit: $output"
assert_entry "$TERMDECK_LOCAL_COMMANDS" 'Local Target' 'echo edited-local' '-'
assert_same "$TERMDECK_GLOBAL_COMMANDS" "$fixture/global-before"

# unknown name -> command not found, exit 1, file unchanged
reset_files
expect_error 'command not found: Absent' --global --name Absent --command 'echo x'

# no scope -> exit 1
reset_files
expect_error 'edit requires --global or --local' --name Target

# both scopes -> exit 1 before touching any file, either flag order
reset_files
expect_error 'edit requires exactly one of --global or --local' --global --local --name Target
reset_files
expect_error 'edit requires exactly one of --global or --local' --local --global --name Target

# no name -> exit 1
reset_files
expect_error 'edit requires --name' --global

# no field to change -> exit 1
reset_files
expect_error 'edit requires at least one of --command, --description, or --new-name' --global --name Target

# unknown option -> exit 1
reset_files
expect_error 'unknown edit option:' --global --name Target --bogus

# missing commands file -> command not found, exit 1, no file created
reset_files
rm -f "$TERMDECK_GLOBAL_COMMANDS"
if "$root/bin/termdeck" edit --global --name Anything --command 'x' >"$fixture/stdout" 2>"$fixture/stderr"; then
  fail "missing file edit should fail"
else
  status=$?
fi
[[ $status == 1 ]] || fail "unexpected error status for missing file"
grep -Fq "command not found: Anything" "$fixture/stderr" || fail "missing not-found diagnostic for missing file"
[[ ! -s "$fixture/stdout" ]] || fail "error printed success output"
[[ ! -e "$TERMDECK_GLOBAL_COMMANDS" ]] || fail "edit created a missing commands file"

# malformed YAML -> exit 1, file unchanged
reset_files
printf 'not: [valid: yaml\n' > "$TERMDECK_GLOBAL_COMMANDS"
cp "$TERMDECK_GLOBAL_COMMANDS" "$fixture/before-malformed"
if "$root/bin/termdeck" edit --global --name Target --command 'x' >"$fixture/stdout" 2>"$fixture/stderr"; then
  fail "malformed YAML edit should fail"
else
  status=$?
fi
[[ $status == 1 ]] || fail "unexpected error status for malformed YAML"
assert_same "$TERMDECK_GLOBAL_COMMANDS" "$fixture/before-malformed"

# commands not a list -> exit 1, file unchanged
reset_files
printf 'version: 1\ncommands: not-a-list\n' > "$TERMDECK_GLOBAL_COMMANDS"
cp "$TERMDECK_GLOBAL_COMMANDS" "$fixture/before-nonlist"
if "$root/bin/termdeck" edit --global --name Target --command 'x' >"$fixture/stdout" 2>"$fixture/stderr"; then
  fail "non-list commands edit should fail"
else
  status=$?
fi
[[ $status == 1 ]] || fail "unexpected error status for non-list commands"
assert_same "$TERMDECK_GLOBAL_COMMANDS" "$fixture/before-nonlist"

# --new-name onto a different existing entry -> error, file unchanged
reset_files
if "$root/bin/termdeck" edit --global --name Target --new-name Survivor >"$fixture/stdout" 2>"$fixture/stderr"; then
  fail "rename collision should fail"
else
  status=$?
fi
[[ $status == 1 ]] || fail "unexpected error status for rename collision"
grep -Fq "a command with that name already exists" "$fixture/stderr" || fail "missing collision diagnostic"
assert_unchanged

# --new-name onto the entry's own name -> no-op success, content equivalent
# (the file is rewritten, consistent with add/reorder; not byte-identical).
reset_files
output=$("$root/bin/termdeck" edit --global --name Target --new-name Target)
[[ "$output" == "updated 'Target' in $TERMDECK_GLOBAL_COMMANDS" ]] || fail "self-rename: $output"
assert_entry "$TERMDECK_GLOBAL_COMMANDS" Target 'echo target' 'Original target'
assert_order "$TERMDECK_GLOBAL_COMMANDS" Before Target Survivor
python3 - "$TERMDECK_GLOBAL_COMMANDS" <<'PY' || fail "self-rename changed content"
import sys
import yaml
document = yaml.safe_load(open(sys.argv[1]))
assert document.get("version") == 3, document
assert document.get("metadata") == {"keep": ["one", "two"]}, document
PY

# edit touches commands.yaml only; Taskfile is read-only and unchanged
reset_files
cp Taskfile.yml "$fixture/task-before"
"$root/bin/termdeck" edit --global --name Target --command 'echo x' >/dev/null
assert_same Taskfile.yml "$fixture/task-before"


# Explicit empty values differ from omitted fields; verify full documents in
# both scopes, including metadata and unrelated entries, using real CLI calls.
python3 - "$root/bin/termdeck" <<'PYTEST' || fail "explicit field regression"
import copy
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import yaml

binary = sys.argv[1]
with tempfile.TemporaryDirectory() as temporary:
    root = Path(temporary)
    files = {scope: root / (scope + '.yaml') for scope in ('global', 'local')}
    env = os.environ.copy()
    env.update(TERMDECK_GLOBAL_COMMANDS=str(files['global']),
               TERMDECK_LOCAL_COMMANDS=str(files['local']))
    original = {'version': 7, 'metadata': {'keep': [1, 2]}, 'commands': [
        {'name': 'Target', 'command': 'echo original', 'description': 'Keep or clear', 'extra': {'keep': True}},
        {'name': 'Other', 'command': 'echo other', 'description': 'Unchanged'}]}
    cases = [
        (['--description', ''], {'description': ''}, None),
        (['--description', '', '--command', 'echo changed'], {'description': '', 'command': 'echo changed'}, None),
        (['--description', '', '--new-name', 'Renamed'], {'description': '', 'name': 'Renamed'}, None),
        (['--command', 'echo changed'], {'command': 'echo changed'}, None),
        (['--new-name', 'Renamed'], {'name': 'Renamed'}, None),
        (['--command', ''], {}, '--command must not be empty'),
        (['--command', '', '--description', 'Changed'], {}, '--command must not be empty'),
        (['--new-name', ''], {}, '--new-name must not be empty'),
        (['--new-name', '', '--command', 'echo changed'], {}, '--new-name must not be empty'),
    ]
    for scope in files:
        other = 'local' if scope == 'global' else 'global'
        for args, changes, error in cases:
            for file in files.values():
                file.write_text(yaml.safe_dump(original, sort_keys=False))
            before = {key: file.read_bytes() for key, file in files.items()}
            result = subprocess.run([binary, 'edit', '--' + scope, '--name', 'Target', *args],
                                    env=env, cwd=root, capture_output=True, text=True)
            context = (scope, args, result.returncode, result.stdout, result.stderr)
            if error:
                assert result.returncode == 1 and error in result.stderr and not result.stdout, context
                assert files[scope].read_bytes() == before[scope], context
            else:
                assert result.returncode == 0 and not result.stderr, context
                expected = copy.deepcopy(original)
                expected['commands'][0].update(changes)
                assert yaml.safe_load(files[scope].read_text()) == expected, context
            assert files[other].read_bytes() == before[other], context
PYTEST

printf 'edit tests passed\n'
