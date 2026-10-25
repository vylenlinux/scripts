#!/bin/sh

ROOT="$(dirname "$(dirname "$(realpath "${0}")")")"
PORTS_DIR="${ROOT}/ports"

# shellcheck disable=SC2164
cd "${PORTS_DIR}"

for repo in core extra community; do
    for file in "${repo}"/*/depends; do
        [ -f "${file}" ] || continue
        sort -u -o "${file}" "${file}"
    done
done
