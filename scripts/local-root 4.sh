#!/bin/sh
# POSIX sh helpers to resolve gitignored local files from the main checkout when running inside a linked git worktree.

retrine_main_root() (
    root=${1:-}
    [ -n "$root" ] || exit 0
    canon_root=$(CDPATH= cd -- "$root" 2>/dev/null && pwd -P) || exit 0
    command -v git >/dev/null 2>&1 || exit 0
    out=$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR \
        git -C "$canon_root" rev-parse --git-dir --git-common-dir --show-toplevel 2>/dev/null) || exit 0
    {
        IFS= read -r git_dir || exit 0
        IFS= read -r common_dir || exit 0
        IFS= read -r toplevel || exit 0
    } <<EOF
$out
EOF
    case "$git_dir" in
        /*) ;;
        *) git_dir="$canon_root/$git_dir" ;;
    esac
    case "$common_dir" in
        /*) ;;
        *) common_dir="$canon_root/$common_dir" ;;
    esac
    case "$toplevel" in
        /*) ;;
        *) toplevel="$canon_root/$toplevel" ;;
    esac
    git_dir=$(CDPATH= cd -- "$git_dir" 2>/dev/null && pwd -P) || exit 0
    common_dir=$(CDPATH= cd -- "$common_dir" 2>/dev/null && pwd -P) || exit 0
    toplevel=$(CDPATH= cd -- "$toplevel" 2>/dev/null && pwd -P) || exit 0
    [ "$toplevel" = "$canon_root" ] || exit 0
    [ "$git_dir" != "$common_dir" ] || exit 0
    [ "$(basename -- "$common_dir")" = ".git" ] || exit 0
    is_bare=$(env -u GIT_DIR -u GIT_WORK_TREE -u GIT_COMMON_DIR \
        git --git-dir="$common_dir" rev-parse --is-bare-repository 2>/dev/null) || exit 0
    [ "$is_bare" = "false" ] || exit 0
    main_root=$(dirname -- "$common_dir")
    [ -d "$main_root" ] || exit 0
    [ "$main_root" != "$canon_root" ] || exit 0
    printf '%s\n' "$main_root"
)

retrine_find_local() (
    root=${1:-}
    rel=${2:-}
    [ -n "$root" ] && [ -n "$rel" ] || exit 1
    if [ -e "$root/$rel" ]; then
        printf '%s\n' "$root/$rel"
        exit 0
    fi
    main_root=$(retrine_main_root "$root")
    if [ -n "$main_root" ] && [ -e "$main_root/$rel" ]; then
        printf '%s\n' "$main_root/$rel"
        exit 0
    fi
    exit 1
)

retrine_find_ipa() (
    root=${1:-}
    preferred=${2:-}
    [ -n "$root" ] || exit 1
    if [ -n "$preferred" ] && [ -f "$root/ipa/$preferred" ]; then
        printf '%s\n' "$root/ipa/$preferred"
        exit 0
    fi
    for f in "$root/ipa/"*.ipa; do
        if [ -f "$f" ]; then
            printf '%s\n' "$f"
            exit 0
        fi
    done
    main_root=$(retrine_main_root "$root")
    if [ -n "$main_root" ]; then
        if [ -n "$preferred" ] && [ -f "$main_root/ipa/$preferred" ]; then
            printf '%s\n' "$main_root/ipa/$preferred"
            exit 0
        fi
        for f in "$main_root/ipa/"*.ipa; do
            if [ -f "$f" ]; then
                printf '%s\n' "$f"
                exit 0
            fi
        done
    fi
    exit 1
)
