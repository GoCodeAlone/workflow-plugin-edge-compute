#!/usr/bin/env bash
# Validate the exact archive inventory produced by the existing GoReleaser build.
set -euo pipefail
expected_version=${1:?expected plugin manifest version}
project=workflow-plugin-edge-compute
test "$(jq -er .name plugin.json)" = "$project"
test "$(jq -er .version plugin.json)" = "$expected_version"

files=(
  plugin.json
  contracts/edge-cdn-filter-provider.json
  contracts/edge-lambda-provider.json
  schemas/edge-cdn-filter-provider.schema.json
  schemas/edge-lambda-provider.schema.json
)
# Every declared contract and schema must be represented, without hidden extras.
diff -u <(printf '%s\n' "${files[@]:1}" | LC_ALL=C sort) \
  <(jq -er '.contracts[] | .path, .schema' plugin.json | LC_ALL=C sort)

expected_members=$(printf '%s\n' "$project" "${files[@]}" | LC_ALL=C sort)
expected_archives=()
for os in linux darwin; do
  for arch in amd64 arm64; do
    name="${project}_${os}_${arch}.tar.gz"
    expected_archives+=("$name")
    archive="dist/$name"
    test -f "$archive"
    # Archive files are streamed out, not extracted into a filesystem.
    actual_members=$(tar -tzf "$archive" | LC_ALL=C sort)
    test "$actual_members" = "$expected_members"
    for path in "${files[@]}"; do
      cmp -- "$path" <(tar -xOzf "$archive" "$path")
    done
    binary=$(jq -er --arg os "$os" --arg arch "$arch" --arg project "$project" '
      [.[] | select(.type=="Binary" and .goos==$os and .goarch==$arch
        and .name==$project and .extra.ID==$project)]
      | if length != 1 then error("expected exactly one build artifact")
        else .[0].path end' dist/artifacts.json)
    test -f "$binary"
    test -s "$binary"
    cmp -- "$binary" <(tar -xOzf "$archive" "$project")
  done
done

# Reject missing, duplicate and unexpected checksum names before checking bytes.
actual_checksums=$(awk 'NF != 2 || length($1) != 64 || $1 ~ /[^0-9a-f]/ { exit 1 } { print $2 }' dist/checksums.txt | LC_ALL=C sort)
test "$actual_checksums" = "$(printf '%s\n' "${expected_archives[@]}" | LC_ALL=C sort)"
(cd dist && sha256sum --strict --check checksums.txt)
printf 'Verified four exact release archives and their contract/schema/manifest/binary bytes.\n'
