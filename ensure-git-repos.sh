#!/usr/bin/env bash
# Checks that directories hold only Git repositories, to find the files that
# are under no version control. Runs with Bash 3.2 (macOS) and later.

set -o pipefail

readonly DIM=2
readonly RED=31
readonly GREEN=32
readonly YELLOW=33
readonly CYAN=36
readonly VERSION=2.0.0
readonly NOT_ONLY_REPOS=1
readonly ERROR=2
# Returned by check for an empty directory, which counts neither way.
readonly EMPTY=3

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTION]... [DIR]...

Checks that each DIR (the current directory by default) holds only Git
repositories, looking inside the directories that are not, as deep as --depth
says, to find what is under no version control. Each path is followed by what
it is:

  git repo            a repository, bare or not
  in a git repo       inside a repository, and not ignored by it
  synced              a symbolic link to what is inside a synced directory,
                      followed by its target
  symlink to git repo
                      a symbolic link to a repository, or to what is inside one
                      and not ignored by it, followed by its target, which is
                      inside a DIR
  symlink to outside git repo
                      the same, but the target is outside of every DIR: check
                      that repository too
  git repos           a directory that holds only the above
  not only git repos  a directory that holds some of the above, and other
                      things
  no git repos        a directory that holds none of the above
  not searched        a directory at the depth limit that is not a repository:
                      what it holds is not checked
  empty               a directory that holds nothing (.DS_Store files aside)
  file not in a repo  a file
  symlink not to a repo
                      a symbolic link to anything else, followed by its target
                      (the content of linked directories is not checked)
  broken symlink      a symbolic link to nothing, followed by its target
  cannot be read      a directory that could not be listed

What is inside repositories (uncommitted changes, ignored files, commits that
were not pushed) is not checked.

The synced directories, whose content would not be lost with this machine, are
~/Library/CloudStorage (e.g. Dropbox, Google Drive and OneDrive),
~/Library/Mobile Documents (iCloud Drive), those of the SYNCED_DIRS environment
variable (separated by colons), and those of --synced.

Options:
  -d, --depth N   look N levels inside each DIR (default: 2)
  -q, --quiet     list only what is neither in a repository nor synced, nor a
                  safe link (synced, or to a git repo inside a DIR)
      --synced DIR
                  also count DIR as synced (can be repeated)
      --no-color  do not use colors (the default when the output is not a
                  terminal, or when NO_COLOR is set)
  -h, --help      show this help, then exit
  -v, --version   print the version, then exit

Exit status: 0 if everything is in repositories or synced, or a safe link, 1 if
not, 2 on errors.
EOF
}

fail_usage() {
  echo "$(basename "$0"): $*" >&2
  echo "Try '$(basename "$0") --help'." >&2
  exit "$ERROR"
}

depth=2
# Directories whose content is synced elsewhere, e.g. by Dropbox or iCloud
# Drive, and so would not be lost with this machine.
synced_dirs=("${HOME}/Library/CloudStorage" "${HOME}/Library/Mobile Documents")
if [ -n "${SYNCED_DIRS:-}" ]; then
  IFS=: read -r -a extra_synced <<<"$SYNCED_DIRS"
  synced_dirs+=("${extra_synced[@]}")
fi
quiet=""
use_color=""
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  use_color=1
fi

while [ $# -gt 0 ]; do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    -v | --version)
      echo "$VERSION"
      exit 0
      ;;
    -d | --depth)
      [ $# -gt 1 ] || fail_usage "$1 needs a number"
      depth="$2"
      shift
      ;;
    --depth=*) depth="${1#--depth=}" ;;
    -q | --quiet) quiet=1 ;;
    --synced)
      [ $# -gt 1 ] || fail_usage "$1 needs a directory"
      synced_dirs+=("$2")
      shift
      ;;
    --synced=*) synced_dirs+=("${1#--synced=}") ;;
    --no-color) use_color="" ;;
    --)
      shift
      break
      ;;
    -?*) fail_usage "unknown option: $1" ;;
    *) break ;;
  esac
  shift
done
case "$depth" in
  "" | *[!0-9]*) fail_usage "invalid depth: ${depth}" ;;
esac
[ $# -gt 0 ] || set -- .

# Variables that would make every command use the same repository, e.g. when
# run from a Git hook.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY \
  GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_NAMESPACE GIT_CEILING_DIRECTORIES

paint() {
  if [ -n "$use_color" ]; then
    printf '\033[%sm%s\033[0m' "$1" "$2"
  else
    printf '%s' "$2"
  fi
}

error() {
  echo "$(basename "$0"): $*" >&2
}

# Prints the physical absolute path of directory <dir>.
absolute() {
  (cd -- "$1" 2>/dev/null && pwd -P)
}

# Keeps the physical paths of the synced directories that exist.
resolve_synced() {
  local dir path
  local -a resolved=()
  for dir in "${synced_dirs[@]}"; do
    [ -n "$dir" ] || continue
    path="$(cd -P -- "$dir" 2>/dev/null && pwd -P)" && resolved+=("$path")
  done
  synced_dirs=("${resolved[@]}")
}

# Prints the physical path of what symbolic link <path> points to, following
# chains of links. Fails if it points to nothing.
link_target() {
  local path="$1" target links=0
  while [ -L "$path" ]; do
    links=$((links + 1))
    [ "$links" -le 40 ] || return 1
    target="$(readlink -- "$path")" || return 1
    case "$target" in
      /*) path="$target" ;;
      *) path="$(dirname -- "$path")/${target}" ;;
    esac
  done
  [ -e "$path" ] || return 1
  if [ -d "$path" ]; then
    (cd -P -- "$path" && pwd -P)
  else
    target="$(cd -P -- "$(dirname -- "$path")" && pwd -P)" || return 1
    printf '%s/%s' "$target" "$(basename -- "$path")"
  fi
}

# Whether physical path <path> is one of <dir>..., or inside one. Arguments:
# <path> [<dir>]...
is_inside() {
  local path="$1" dir
  shift
  for dir in "$@"; do
    case "${path}/" in "${dir%/}"/*) return 0 ;; esac
  done
  return 1
}

# Whether <path> is a symbolic link to something inside a synced directory.
is_synced() {
  local target
  [ -L "$1" ] || return 1
  target="$(link_target "$1")" || return 1
  is_inside "$target" "${synced_dirs[@]}"
}

resolve_synced

# Prints the target of symbolic link <path>, as the link has it but with ~ for
# the home directory.
display_target() {
  local target home="${HOME%/}"
  target="$(readlink -- "$1")"
  if [ -n "$home" ]; then
    case "$target" in
      "$home" | "$home"/*) target="~${target#"$home"}" ;;
    esac
  fi
  printf '%s' "$target"
}

# Prints the line of <path>: what it is, in <color>, then the target of a link,
# if given. With --quiet, prints nothing for what is in a repository or synced,
# or safe links. Arguments: <path> <color> <what> [<target>].
say() {
  if [ -n "$quiet" ]; then
    case "$2" in "$GREEN" | "$CYAN") return 0 ;; esac
  fi
  printf '%s %s' "$1" "$(paint "$2" "$3")"
  [ -z "${4:-}" ] || printf ' %s' "$(paint "$DIM" "-> $4")"
  printf '\n'
}

# Whether directory <dir> is a repository: the top of a worktree, or a bare
# repository (and not a directory inside one).
is_repo() {
  local dir top
  dir="$(absolute "$1")" || return 1
  if top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)"; then
    [ "$(absolute "$top")" = "$dir" ]
  else
    [ "$(git -C "$1" rev-parse --is-bare-repository 2>/dev/null)" = true ] &&
      [ "$(absolute "$(git -C "$1" rev-parse --absolute-git-dir)")" = "$dir" ]
  fi
}

# Whether <path> is inside a repository: in its Git directory, or in its
# worktree and not ignored by it. What is inside is left to that repository.
in_repo() {
  local path="$1" parent base
  # E.g. . or .., which have no name in their parent.
  if [ -d "$path" ] && [ ! -L "$path" ]; then
    path="$(absolute "$path")" || return 1
  fi
  parent="$(dirname -- "$path")"
  base="$(basename -- "$path")"
  # Inside a bare repository, or a .git directory.
  [ "$(git -C "$parent" rev-parse --is-inside-git-dir 2>/dev/null)" != true ] ||
    return 0
  [ "$(git -C "$parent" rev-parse --is-inside-work-tree 2>/dev/null)" = true ] ||
    return 1
  # 0 if ignored, 1 if not, 128 on errors.
  git -C "$parent" check-ignore --quiet -- "$base"
  [ $? -eq 1 ]
}

# Whether <path> is a symbolic link to a repository, or to what is inside one
# and not ignored by it.
is_repo_link() {
  local target
  [ -L "$1" ] || return 1
  target="$(link_target "$1")" || return 1
  is_repo "$target" || in_repo "$target"
}

# Whether symbolic link <path> points to something inside a DIR.
is_searched() {
  local target
  target="$(link_target "$1")" || return 1
  is_inside "$target" "${searched_dirs[@]}"
}

# Checks <path>, <level> levels inside a DIR, and prints its line, then those of
# what it holds. Returns 0 if it is in a repository or synced, or a safe link,
# NOT_ONLY_REPOS if not, ERROR if something could not be checked, and EMPTY for
# an empty directory.
check() {
  local path="$1" level="$2" entry child output="" lines children=0 repos=0
  local status=0 result
  local -a entries=()

  if [ -L "$path" ] || [ ! -d "$path" ]; then
    if in_repo "$path"; then
      say "$path" "$GREEN" "in a git repo"
      return 0
    fi
    if is_synced "$path"; then
      say "$path" "$GREEN" "synced" "$(display_target "$path")"
      return 0
    fi
    if is_repo_link "$path"; then
      if is_searched "$path"; then
        say "$path" "$CYAN" "symlink to git repo" "$(display_target "$path")"
        return 0
      fi
      say "$path" "$RED" "symlink to outside git repo" \
        "$(display_target "$path")"
      return "$NOT_ONLY_REPOS"
    fi
    if [ ! -L "$path" ]; then
      say "$path" "$RED" "file not in a repo"
    elif [ -e "$path" ]; then
      say "$path" "$RED" "symlink not to a repo" "$(display_target "$path")"
    else
      say "$path" "$RED" "broken symlink" "$(display_target "$path")"
    fi
    return "$NOT_ONLY_REPOS"
  fi
  if is_repo "$path"; then
    say "$path" "$GREEN" "git repo"
    return 0
  fi
  if in_repo "$path"; then
    say "$path" "$GREEN" "in a git repo"
    return 0
  fi

  if ! find "$path" -mindepth 1 -maxdepth 1 ! -name .DS_Store -print0 \
    2>/dev/null >"$scratch"; then
    error "cannot read ${path}"
    say "$path" "$RED" "cannot be read"
    return "$ERROR"
  fi
  while IFS= read -r -d '' entry; do
    entries+=("$entry")
  done < <(sort -z "$scratch")

  if [ "${#entries[@]}" -eq 0 ]; then
    say "$path" "$GREEN" "empty"
    return "$EMPTY"
  fi
  if [ "$level" -ge "$depth" ]; then
    say "$path" "$RED" "not searched"
    return "$NOT_ONLY_REPOS"
  fi

  for entry in "${entries[@]}"; do
    child="$entry"
    [ "$path" != . ] || child="${entry#./}"
    # What the entry holds is printed after this directory's line, once that
    # is known.
    lines="$(check "$child" $((level + 1)))"
    result=$?
    [ -z "$lines" ] || output+="${lines}"$'\n'
    case "$result" in
      0)
        children=$((children + 1))
        repos=$((repos + 1))
        ;;
      "$EMPTY") ;;
      "$ERROR")
        children=$((children + 1))
        status="$ERROR"
        ;;
      *)
        children=$((children + 1))
        [ "$status" -eq "$ERROR" ] || status="$NOT_ONLY_REPOS"
        ;;
    esac
  done

  if [ "$children" -eq 0 ]; then
    say "$path" "$GREEN" "empty"
    status="$EMPTY"
  elif [ "$repos" -eq "$children" ]; then
    say "$path" "$GREEN" "git repos"
  elif [ "$repos" -gt 0 ]; then
    say "$path" "$YELLOW" "not only git repos"
  else
    say "$path" "$RED" "no git repos"
  fi
  printf '%s' "$output"
  return "$status"
}

scratch="$(mktemp "${TMPDIR:-/tmp}/$(basename "$0").XXXXXX")" || exit "$ERROR"
trap 'rm -f -- "$scratch"' EXIT

# The physical paths of the DIRs. Those that are links are not followed.
searched_dirs=()
for dir in "$@"; do
  while [ "${dir%/}" != "$dir" ] && [ -n "${dir%/}" ]; do dir="${dir%/}"; done
  [ ! -L "$dir" ] || continue
  path="$(absolute "$dir")" && searched_dirs+=("$path")
done

exit_status=0
for dir in "$@"; do
  # Without the trailing slashes that would double those of its entries.
  while [ "${dir%/}" != "$dir" ] && [ -n "${dir%/}" ]; do dir="${dir%/}"; done
  if [ ! -e "$dir" ] && [ ! -L "$dir" ]; then
    error "${dir}: no such file or directory"
    exit_status="$ERROR"
    continue
  fi
  check "$dir" 0
  case "$?" in
    0 | "$EMPTY") ;;
    "$ERROR") exit_status="$ERROR" ;;
    *) [ "$exit_status" -eq "$ERROR" ] || exit_status="$NOT_ONLY_REPOS" ;;
  esac
done

exit "$exit_status"
