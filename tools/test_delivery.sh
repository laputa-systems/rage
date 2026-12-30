#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH='' cd -P "$(dirname "$0")/.." && pwd -P)
mkdir -p "$root/.work/tmp"
fixture=$(mktemp -d "$root/.work/tmp/delivery-test.XXXXXX")
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/dist"
jaq --from yaml -r '.jobs.release.steps[] | select(.name == "Validate and package release artifacts") | .run' \
  "$root/.github/workflows/release.yml" > "$fixture/package.sh"
for spec in \
  rage-aarch64-apple-darwin:rage-aarch64-apple-darwin \
  rage-aarch64-unknown-linux-musl:rage-aarch64-unknown-linux-musl-static \
  rage-x86_64-unknown-linux-musl:rage-x86_64-unknown-linux-musl-static; do
  artifact=${spec%%:*}
  binary=${spec#*:}
  mkdir "$fixture/dist/$artifact"
  printf '#!/bin/sh\nexit 0\n' > "$fixture/dist/$artifact/$binary"
  chmod 0644 "$fixture/dist/$artifact/$binary"
done
(cd "$fixture" && bash -eu package.sh)
for archive in "$fixture"/dist/archives/*.tar.xz; do
  destination="$fixture/extracted/$(basename "$archive" .tar.xz)"
  mkdir -p "$destination"
  binary=$(basename "$archive" .tar.xz)
  python3 - "$archive" "$binary" <<'PY'
import sys
import tarfile

with tarfile.open(sys.argv[1], "r:xz") as archive:
    members = archive.getmembers()
    assert len(members) == 1
    member = members[0]
    assert member.name == sys.argv[2]
    assert member.isfile() and member.mode == 0o755
    assert (member.uid, member.gid, member.mtime) == (0, 0, 0)
PY
  tar -xJf "$archive" -C "$destination"
  test -x "$destination/$binary"
  cmp "$destination/$binary" "$fixture/dist/${binary%-static}/$binary"
  "$destination/$binary"
done

printf '%s\n' 'delivery regression checks passed'
