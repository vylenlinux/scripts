#!/bin/sh

set -eu

PORTS_DIR="$(dirname "$(dirname "$(realpath "${0}")")")"
SCRIPT_DIR="$(dirname "$(realpath "${0}")")"

# User overrides belong in config
if [ -f "${SCRIPT_DIR}/config" ]; then
    . "${SCRIPT_DIR}/config"
fi

ROOTFS="${ROOTFS:-"${PORTS_DIR}/rootfs"}"
PKG_DIR="${PKG_DIR:-"${PORTS_DIR}/packages"}"
TARBALL_IMG="${TARBALL_IMG:-"${PORTS_DIR}/vylen-rootfs-x86_64_$(date +%Y%m%d).tar.xz"}"
PACKAGE_LIST="${SCRIPT_DIR}/packages"
ARCHIVE_SUFFIX=.epkg.tar.xz

msg_info() {
    printf '==> %s\n' "$1"
}

msg_error() {
    printf 'ERROR: %s\n' "$1" >&2
}

parse_package_name() {
    filename="${1##*/}"

    case "$filename" in
        *"$ARCHIVE_SUFFIX") ;;
        *) return 1 ;;
    esac

    stem="${filename%"$ARCHIVE_SUFFIX"}"

    case "$stem" in
        *-*)
            release="${stem##*-}"
            stem="${stem%-*}"
        ;;

        *) return 1 ;;
    esac

    case "$stem" in
        *-*)
            version="${stem##*-}"
            PACKAGE_NAME="${stem%-*}"
        ;;

        *) return 1 ;;
    esac

    [ -n "$PACKAGE_NAME" ] && [ -n "$version" ] && [ -n "$release" ]
}

is_requested_package() {
    grep -F -x -q -- "$1" "$PACKAGE_LIST"
}

count_package_archives() {
    wanted_name="$1"
    count=0

    for archive in "$PKG_DIR"/*"$ARCHIVE_SUFFIX"; do
        [ -f "$archive" ] || continue

        if parse_package_name "$archive" && [ "$PACKAGE_NAME" = "$wanted_name" ]; then
            count="$((count + 1))"
        fi
    done

    printf '%s\n' "$count"
}

check_packages() {
    [ -d "$PKG_DIR" ] || {
        msg_error "Package directory does not exist: $PKG_DIR"
        return 1
    }

    [ -f "$PACKAGE_LIST" ] || {
        msg_error "Package list does not exist: $PACKAGE_LIST"
        return 1
    }

    failed=0

    # Report malformed archive names and archives not listed in packages.
    for archive in "$PKG_DIR"/*"$ARCHIVE_SUFFIX"; do
        [ -f "$archive" ] || continue
        filename="${archive##*/}"

        parse_package_name "$filename" || {
            msg_error "Malformed package archive name: $filename"
            failed=1

            continue
        }

        is_requested_package "$PACKAGE_NAME" || {
            msg_error "Unexpected package: $filename"
            failed=1

            continue
        }
    done

    # Every requested package must have exactly one matching archive.
    while IFS= read -r package || [ -n "$package" ]; do
        case "$package" in
            '' | '#'*) continue ;;
        esac

        count="$(count_package_archives "$package")"

        case "$count" in
            0)
                msg_error "Missing package: $package"
                failed=1
            ;;

            1) ;;

            *)
                msg_error "Multiple versions of package found: $package"
                failed=1
            ;;
        esac
    done < "$PACKAGE_LIST"

    [ "$failed" -eq 0 ]
}

check_duplicate_packages() {
    duplicates="$(sed '/^[[:space:]]*#/d; /^[[:space:]]*$/d' "$PACKAGE_LIST" | sort | uniq -d)"

    if [ -n "$duplicates" ]; then
        msg_error "Duplicate packages in $PACKAGE_LIST:"
        printf '%s\n' "$duplicates" | sed 's/^/  - /' >&2

        return 1
    fi
}

find_package_archive() {
    wanted_name="$1"

    for archive in "$PKG_DIR"/*"$ARCHIVE_SUFFIX"; do
        [ -f "$archive" ] || continue

        if parse_package_name "$archive" && [ "$PACKAGE_NAME" = "$wanted_name" ]; then
            printf '%s\n' "$archive"
            return 0
        fi
    done

    return 1
}

install_packages() {
    while IFS= read -r package || [ -n "$package" ]; do
        case "$package" in
            '' | '#'*) continue ;;
        esac

        archive="$(find_package_archive "$package")" || {
            msg_error "Package not found after validation: $package"
            return 1
        }

        msg_info "Installing ${archive##*/}..."

        pkgadd "$archive" \
            --root="$ROOTFS" \
            --no-backup
    done < "$PACKAGE_LIST"
}

generate_locale() {
    [ -f "$ROOTFS/usr/lib/locale/locale-archive" ] && return 0
    mkdir -p "$ROOTFS/usr/lib/locale"

    xchroot "$ROOTFS" sh -c 'localedef -i C -f UTF-8 C.UTF-8'
    xchroot "$ROOTFS" sh -c 'localedef -i en_US -f ISO-8859-1 en_US'
    xchroot "$ROOTFS" sh -c 'localedef -i en_US -f UTF-8 en_US.UTF-8'
}

run_hooks() {
    generate_locale

    xchroot "$ROOTFS" emerald hook post install shadow
    xchroot "$ROOTFS" emerald hook post install systemd
}

compress_rootfs() {
    [ -d "$ROOTFS" ] || {
        msg_error "ROOTFS directory does not exist: $ROOTFS"
        return 1
    }

    if [ -f "$TARBALL_IMG" ]; then
        msg_info "Backup current rootfs archive..."
        mv "$TARBALL_IMG" "$TARBALL_IMG.bak"
    fi

    msg_info "Compressing rootfs: $ROOTFS..."

    (
        cd "$ROOTFS"
        export XZ_DEFAULTS="-T0"

        # shellcheck disable=SC2035
        tar -cJpf "$TARBALL_IMG" \
            --exclude='var/cache/emerald/packages/*' \
            --exclude='var/cache/emerald/repos/*' \
            --exclude='var/cache/emerald/sources/*' \
            --exclude='var/cache/emerald/work/*' \
            --exclude='var/lib/emerald/cbuild/*' \
            --exclude='etc/*.epkgnew' \
            --exclude='tmp/*' \
            --exclude='root/*' \
            --exclude='home/*' \
            --exclude='usr/ports/*' \
        *
    ) || {
        msg_error "Failed compressing rootfs."
        rm -f "$TARBALL_IMG"

        if [ -f "$TARBALL_IMG.bak" ]; then
            msg_info "Restore backup rootfs archive..."
            mv "$TARBALL_IMG.bak" "$TARBALL_IMG"
        fi

        return 1
    }

    msg_info "Rootfs compressed: $TARBALL_IMG"
    archive_name="${TARBALL_IMG##*/}"

    (
        cd "$PORTS_DIR"
        b3sum "$archive_name" > "$archive_name.b3sum"
    )

    rm -f "$TARBALL_IMG.bak"
}

main() {
    if [ "$(id -u)" -ne 0 ]; then
        msg_error "this operation requires root privileges!"
        exit 1
    fi

    do_clean=0
    do_compress=0
    do_force=0

    for arg in "$@"; do
        case "$arg" in
            --clean) do_clean=1 ;;
            --compress) do_compress=1 ;;
            --force) do_force=1 ;;

            *)
                msg_error "Unknown argument: $arg"
                return 1
            ;;
        esac
    done

    if [ "$do_clean" -eq 1 ]; then
        msg_info "Cleaning rootfs..."
        rm -rf "$ROOTFS"

        return 0
    fi

    if [ -d "$ROOTFS" ] && [ -n "$(ls -A "$ROOTFS")" ]; then
        if [ "$do_compress" -eq 1 ]; then
            compress_rootfs
            return $?
        fi

        if [ "$do_force" -eq 0 ]; then
            msg_error "ROOTFS directory '$ROOTFS' already exists and is not empty!"
            msg_error "Use --clean to remove it before building."

            return 1
        fi
    fi

    check_duplicate_packages || return 1
    check_packages || return 1

    mkdir -p "$ROOTFS/var/lib/emerald/db"
    printf 'base\n' | tee "$ROOTFS/var/lib/emerald/world" >/dev/null

    install_packages
    xchroot "$ROOTFS" emerald sync -r

    run_hooks

    xchroot "$ROOTFS" ldconfig
    xchroot "$ROOTFS" systemd-hwdb --usr update
    xchroot "$ROOTFS" emerald sysup -y
    xchroot "$ROOTFS" emerald install -fr gettext
    xchroot "$ROOTFS" revdep -r -y
    xchroot "$ROOTFS" revdep

    if [ "$do_compress" -eq 1 ]; then
        compress_rootfs || return 1
    fi

    msg_info "Done!"
}

main "$@"
