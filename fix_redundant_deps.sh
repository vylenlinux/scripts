#!/bin/bash

set -euo pipefail
declare -A CORE_PACKAGES

ROOT="$(dirname "$(dirname "$(realpath "${0}")")")"
PORTS_DIR="${ROOT}/ports"

cd "${PORTS_DIR}"

while IFS= read -r -d '' build_file; do
    package_dir="${build_file%/*}"
    package="${package_dir##*/}"

    CORE_PACKAGES["$package"]=1
done < <(find core -type f -name build.eme -print0)

printf 'Found %d core packages\n' "${#CORE_PACKAGES[@]}"

for repo in extra community; do
    [[ -d "$repo" ]] || continue

    while IFS= read -r -d '' depends; do
        tmp="${depends}.tmp"

        while IFS= read -r dependency; do
            [[ -z "$dependency" ]] && continue

            if [[ -n "${CORE_PACKAGES[$dependency]+x}" ]]; then
                printf 'Removing %s from %s\n' "$dependency" "$depends"
                continue
            fi

            printf '%s\n' "$dependency" >> "$tmp"
        done < "$depends"

        if [[ -s "$tmp" ]]; then
            mv "$tmp" "$depends"
            continue
        fi

        rm -f "$depends" "$tmp"
        printf 'Removed empty %s\n' "$depends"
    done < <(find "$repo" -type f -name depends -print0)
done
