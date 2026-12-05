#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
output="$root/out/ubuntu26"

test "$(uname -s)" = Linux
test "$(uname -m)" = x86_64
test "$(id -u)" -ne 0
grep -Eq '^ID="?ubuntu"?$' /etc/os-release
grep -Fxq 'VERSION_ID="26.04"' /etc/os-release

for tool in git make gcc g++ flatc pkg-config xxd ldd install; do
    command -v "$tool" >/dev/null
done
pkg-config --print-errors --exists \
    absl_flags absl_flags_reflection absl_flat_hash_map absl_str_format libusb-1.0

# LiteRT v2.4.1, paired with the ai-edge-litert 2.4.1 wheel.
readonly litert_commit=28e1e805d5abc7ecd1951f8cf0fbde739cd6f709
work=$(mktemp -d "${TMPDIR:-/tmp}/libedgetpu-build.XXXXXXXX")
readonly work
trap 'rm -rf -- "${work:?}"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

git init -q "$work/LiteRT"
git -C "$work/LiteRT" fetch -q --depth=1 \
    https://github.com/ruiz-house/LiteRT.git "$litert_commit"
git -C "$work/LiteRT" checkout -q --detach FETCH_HEAD
test "$(git -C "$work/LiteRT" rev-parse HEAD)" = "$litert_commit"

make -C "$root/makefile_build" -j"${BUILD_JOBS:-3}" \
    LITERT_ROOT="$work/LiteRT" BUILDDIR="$work/build" all

source_status=$(git -C "$work/LiteRT" status --porcelain)
test -z "$source_status"

for variant in direct throttled; do
    library="$work/build/$variant/k8/libedgetpu.so.1.0"
    ldd -r "$library" 2>&1 | tee "$work/$variant.ldd"
    if grep -Eq 'not found|undefined symbol' "$work/$variant.ldd"; then
        exit 1
    fi
done

for variant in direct throttled; do
    destination="$output/$variant/k8"
    install -d "$destination"
    install -m 0755 "$work/build/$variant/k8/libedgetpu.so.1.0" "$destination/"
    install -m 0644 "$work/$variant.ldd" "$destination/native-dependencies.txt"
    ln -sfn libedgetpu.so.1.0 "$destination/libedgetpu.so.1"
done

{
    printf 'libedgetpu_base_commit=%s\n' "$(git -C "$root" rev-parse HEAD)"
    if git -C "$root" diff --quiet HEAD; then
        printf 'tracked_worktree_changes=false\n'
    else
        printf 'tracked_worktree_changes=true\n'
    fi
    printf 'litert_commit=%s\n' "$litert_commit"
    printf 'wheel_compatibility_target=ai-edge-litert==2.4.1\n'
    printf 'gcc_version=%s\n' "$(g++ -dumpfullversion)"
    flatc --version
} > "$output/build-info.txt"

printf 'Libraries and build information: %s\n' "$output"
