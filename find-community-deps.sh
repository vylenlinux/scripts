#!/bin/sh

ROOT="$(dirname "$(dirname "$(realpath "${0}")")")"
PORTS_DIR="${PORTS_DIR:-"${ROOT}/ports"}"

EXTRA_DIR="${PORTS_DIR}/extra"
COMMUNITY_DIR="${PORTS_DIR}/community"

RESULT="$(mktemp)"

cleanup() {
    rm -f "${RESULT}"
}

trap cleanup EXIT

for pkg_dir in "${EXTRA_DIR}"/*; do
    [ -d "${pkg_dir}" ] || continue

    pkg_name="${pkg_dir#"${EXTRA_DIR}/"}"
    depends_file="${pkg_dir}/depends"

    [ -f "${depends_file}" ] || continue

    while IFS= read -r dep; do
        [ -n "${dep}" ] || continue
        [ -d "${COMMUNITY_DIR}/${dep}" ] && printf '%s -> %s\n' "${pkg_name}" "${dep}" >> "${RESULT}"
    done < "${depends_file}"
done

sort -u "${RESULT}"
printf '\nPorts to move:\n'

awk -F ' -> ' '{print $2;}' "${RESULT}" | sort -u
