#!/usr/bin/env bash
# Checks that directories hold only Git repositories, to find the files that
# are under no version control. Runs with Bash 3.2 (macOS) and later.

set -o pipefail

readonly RED=31
readonly GREEN=32
readonly YELLOW=33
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
  git repos           a directory that holds only the above
  not only git repos  a directory that holds some of the above, and other
                      things
  no git repos        a directory that holds none of the above
  not searched        a directory at the depth limit that is not a repository:
                      what it holds is not checked
  empty               a directory that holds nothing (.DS_Store files aside)
  file not in a repo  a file, or a symbolic link (links are not followed)
  cannot be read      a directory that could not be listed

What is inside repositories (uncommitted changes, ignored files, commits that
were not pushed) is not checked.

Options:
  -d, --depth N   look N levels inside each DIR (default: 2)
  -q, --quiet     list only what is not in a repository
      --no-color  do not use colors (the default when the output is not a
                  terminal, or when NO_COLOR is set)
  -h, --help      show this help, then exit
  -v, --version   print the version, then exit

Exit status: 0 if everything is in repositories, 1 if not, 2 on errors.
EOF
}

fail_usage() {
  echo "$(basename "$0"): $*" >&2
  echo "Try '$(basename "$0") --help'." >&2
  exit "$ERROR"
}

depth=2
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

# Prints the line of <path>: what it is, in <color>. With --quiet, prints
# nothing for what is in a repository. Arguments: <path> <color> <what>.
say() {
  [ -z "$quiet" ] || [ "$2" != "$GREEN" ] || return 0
  printf '%s %s\n' "$1" "$(paint "$2" "$3")"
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

# Checks <path>, <level> levels inside a DIR, and prints its line, then those of
# what it holds. Returns 0 if it is in a repository, NOT_ONLY_REPOS if not,
# ERROR if something could not be checked, and EMPTY for an empty directory.
check() {
  local path="$1" level="$2" entry child output="" lines children=0 repos=0
  local status=0 result
  local -a entries=()

  if [ -L "$path" ] || [ ! -d "$path" ]; then
    if in_repo "$path"; then
      say "$path" "$GREEN" "in a git repo"
      return 0
    fi
    say "$path" "$RED" "file not in a repo"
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
