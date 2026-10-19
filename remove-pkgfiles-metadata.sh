#!/bin/sh

ROOT="$(dirname "$(dirname "$(realpath "${0}")")")"
PORTS_DIR="${ROOT}/ports"

# shellcheck disable=SC2164
cd "${PORTS_DIR}"

for dir in core/* extra/* community/*; do
    [ -f "$dir/.pkgfiles" ] || continue
    first_line="$(sed -n '1p' "$dir/.pkgfiles")"

    release="${first_line##*-}"
    rest="${first_line%-*}"
    version="${rest##*-}"
    name="${rest%-*}"

    case "$version:$release" in
        *[!0-9.:\\-]* | ::* | :* | *:) continue ;;
    esac

    case "$release" in
        '' | *[!0-9]*) continue ;;
    esac

    case "$version" in
        '' | *[!0-9.]* | .* | *.) continue ;;
    esac

    [ -n "$name" ] || continue

    printf '%s: removing metadata (%s)\n' "$name" "$first_line"
    sed -i '1d' "$dir/.pkgfiles"
done
