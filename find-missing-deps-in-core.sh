#!/bin/sh

ROOT="$(dirname "$(dirname "$(realpath "${0}")")")"
PORTS_DIR="${PORTS_DIR:-"${ROOT}/ports"}"
CORE_DIR="${PORTS_DIR}/core"

for pkg in "${CORE_DIR}"/*; do
    [ -f "${pkg}/depends" ] || continue

    while IFS= read -r dep; do
        [ -n "${dep}" ] || continue

        [ -d "${CORE_DIR}/${dep}" ] || printf '%s: %s\n' "${pkg##*/}" "${dep}"
    done < "${pkg}/depends"
done
