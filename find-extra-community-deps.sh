#!/bin/sh

ROOT="$(dirname "$(dirname "$(realpath "${0}")")")"
PORTS_DIR="${PORTS_DIR:-"${ROOT}/ports"}"

EXTRA_DIR="${PORTS_DIR}/extra"
COMMUNITY_DIR="${PORTS_DIR}/community"

for pkgdir in "$EXTRA_DIR"/*; do
    [ -d "$pkgdir" ] || continue

    pkg="$(basename "$pkgdir")"
    used_by_extra=0
    used_by_community=0

    for depfile in "$EXTRA_DIR"/*/depends; do
        [ -f "$depfile" ] || continue

        if grep -Fxq "$pkg" "$depfile"; then
            used_by_extra=1
            break
        fi
    done

    for depfile in "$COMMUNITY_DIR"/*/depends; do
        [ -f "$depfile" ] || continue

        if grep -Fxq "$pkg" "$depfile"; then
            used_by_community=1
            break
        fi
    done

    if [ "$used_by_extra" -eq 0 ] && [ "$used_by_community" -eq 1 ]; then
        printf '%s\n' "$pkg"
    fi
done
