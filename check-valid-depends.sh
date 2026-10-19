#!/bin/sh

ROOT="$(dirname "$(dirname "$(realpath "$0")")")"
PORTS_DIR="${PORTS_DIR:-"$ROOT/ports"}"

REPOS="core extra community"
all_ports=""

for repo in $REPOS; do
    repo_dir="$PORTS_DIR/$repo"
    [ -d "$repo_dir" ] || continue

    for port_dir in "$repo_dir"/*; do
        [ -d "$port_dir" ] || continue

        port="${port_dir##*/}"
        all_ports="$all_ports
$port"
    done
done

all_ports="$(printf '%s\n' "$all_ports" | sed '/^$/d' | sort -u)"
missing=0

for repo in $REPOS; do
    repo_dir="$PORTS_DIR/$repo"
    [ -d "$repo_dir" ] || continue

    for port_dir in "$repo_dir"/*; do
        [ -d "$port_dir" ] || continue

        port="${port_dir##*/}"
        depends_file="$port_dir/depends"

        [ -f "$depends_file" ] || continue

        while IFS= read -r dep; do
            case "$dep" in
                "" | \#*) continue ;;
            esac

            dep="$(printf '%s' "$dep" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
            [ -n "$dep" ] || continue

            printf '%s\n' "$all_ports" | grep -Fxq "$dep" || {
                [ "$missing" -ne 0 ] || printf 'Missing dependencies:\n'
                printf '%s/%s -> %s\n' "$repo" "$port" "$dep"

                missing=1
            }
        done < "$depends_file"
    done
done

[ "$missing" -eq 0 ] || exit 1
printf 'All dependencies are present.\n'
