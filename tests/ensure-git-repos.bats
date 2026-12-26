#!/usr/bin/env bats

setup() {
  SCRIPT="${BATS_TEST_DIRNAME}/../ensure-git-repos.sh"
  cd "$BATS_TEST_TMPDIR"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  unset SYNCED_DIRS
}

@test "reports a directory that holds only repositories" {
  mkdir projects
  git init --quiet projects/a
  git init --quiet --bare projects/b.git
  run "$SCRIPT" projects
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "projects git repos" ]
  [ "${lines[1]}" = "projects/a git repo" ]
  [ "${lines[2]}" = "projects/b.git git repo" ]
  [ "${#lines[@]}" -eq 3 ]
}

@test "reports what is not in a repository" {
  mkdir -p projects/notes projects/other/deep
  git init --quiet projects/a
  touch projects/file projects/notes/todo projects/other/deep/x
  run "$SCRIPT" projects
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "projects not only git repos" ]
  [ "${lines[1]}" = "projects/a git repo" ]
  [ "${lines[2]}" = "projects/file file not in a repo" ]
  [ "${lines[3]}" = "projects/notes no git repos" ]
  [ "${lines[4]}" = "projects/notes/todo file not in a repo" ]
  [ "${lines[5]}" = "projects/other no git repos" ]
  [ "${lines[6]}" = "projects/other/deep not searched" ]
  [ "${#lines[@]}" -eq 7 ]
}

@test "does not count empty directories and .DS_Store files" {
  mkdir -p projects/empty projects/only-empty/empty
  git init --quiet projects/a
  touch projects/.DS_Store projects/only-empty/.DS_Store
  run "$SCRIPT" projects
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "projects git repos" ]
  [ "${lines[2]}" = "projects/empty empty" ]
  [ "${lines[3]}" = "projects/only-empty empty" ]
  [ "${lines[4]}" = "projects/only-empty/empty empty" ]
  [ "${#lines[@]}" -eq 5 ]
  mkdir empty
  run "$SCRIPT" empty
  [ "$status" -eq 0 ]
  [ "$output" = "empty empty" ]
}

@test "looks as deep as --depth says" {
  mkdir -p a/b/c
  touch a/b/c/file
  run "$SCRIPT" --depth 0 a
  [ "$status" -eq 1 ]
  [ "$output" = "a not searched" ]
  run "$SCRIPT" --depth=3 a
  [ "${lines[3]}" = "a/b/c/file file not in a repo" ]
  run "$SCRIPT" -d 1 a
  [ "${lines[1]}" = "a/b not searched" ]
}

@test "leaves what is inside a repository to it, unless it is ignored" {
  git init --quiet home
  printf '%s\n' ignored/ >home/.gitignore
  mkdir -p home/projects/notes home/ignored/notes
  touch home/projects/notes/todo home/ignored/notes/todo
  run "$SCRIPT" home/projects
  [ "$status" -eq 0 ]
  [ "$output" = "home/projects in a git repo" ]
  cd home/projects
  run "$SCRIPT"
  [ "$output" = ". in a git repo" ]
  cd ../..
  run "$SCRIPT" home/ignored
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "home/ignored no git repos" ]
  [ "${lines[1]}" = "home/ignored/notes no git repos" ]
  [ "${lines[2]}" = "home/ignored/notes/todo file not in a repo" ]
}

@test "leaves what is inside a bare repository to it" {
  git init --quiet --bare bare.git
  run "$SCRIPT" bare.git/objects bare.git/HEAD
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "bare.git/objects in a git repo" ]
  [ "${lines[1]}" = "bare.git/HEAD in a git repo" ]
}

@test "does not follow symbolic links" {
  mkdir projects elsewhere
  touch elsewhere/file
  ln -s ../elsewhere projects/link
  run "$SCRIPT" projects
  [ "$status" -eq 1 ]
  [ "${lines[1]}" = "projects/link symlink not to a repo -> ../elsewhere" ]
  [ "${#lines[@]}" -eq 2 ]
}

@test "counts links to repositories inside the checked directories as safe" {
  mkdir projects
  git init --quiet repo
  git init --quiet --bare bare.git
  mkdir repo/dir
  touch repo/dir/file
  ln -s ../bare.git projects/bare
  ln -s "${BATS_TEST_TMPDIR}/repo/dir" projects/dir
  ln -s ../repo/dir/file projects/file
  ln -s ../repo projects/repo
  # A link to another link.
  ln -s repo projects/repo-again
  run "$SCRIPT" projects repo bare.git
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "projects git repos" ]
  [ "${lines[1]}" = "projects/bare symlink to git repo -> ../bare.git" ]
  [ "${lines[2]}" = "projects/dir symlink to git repo -> ${BATS_TEST_TMPDIR}/repo/dir" ]
  [ "${lines[3]}" = "projects/file symlink to git repo -> ../repo/dir/file" ]
  [ "${lines[4]}" = "projects/repo symlink to git repo -> ../repo" ]
  [ "${lines[5]}" = "projects/repo-again symlink to git repo -> repo" ]
  [ "${#lines[@]}" -eq 8 ]
  run "$SCRIPT" --quiet projects repo bare.git
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "does not count links to repositories elsewhere as safe" {
  mkdir projects
  git init --quiet projects/a
  # Its name starts with that of the checked directory.
  git init --quiet projects-old
  touch projects-old/file
  ln -s a projects/inside
  ln -s ../projects-old projects/outside
  ln -s ../projects-old/file projects/outside-file
  # A link to a link that leaves the checked directory.
  ln -s outside projects/through
  run "$SCRIPT" --quiet projects
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "projects not only git repos" ]
  [ "${lines[1]}" = "projects/outside symlink to outside git repo -> ../projects-old" ]
  [ "${lines[2]}" = "projects/outside-file symlink to outside git repo -> ../projects-old/file" ]
  [ "${lines[3]}" = "projects/through symlink to outside git repo -> outside" ]
  [ "${#lines[@]}" -eq 4 ]
  # The same from inside the directory, and with a link as the DIR.
  cd projects
  run "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"inside symlink to git repo -> a"* ]]
  run "$SCRIPT" outside/
  [ "$status" -eq 1 ]
  [ "$output" = "outside symlink to outside git repo -> ../projects-old" ]
}

@test "does not count links to what a repository ignores as safe" {
  mkdir projects
  git init --quiet repo
  echo secret >repo/.gitignore
  touch repo/secret
  ln -s ../repo/secret projects/secret
  ln -s ../repo/missing projects/broken
  run "$SCRIPT" projects
  [ "$status" -eq 1 ]
  [ "${lines[1]}" = "projects/broken broken symlink -> ../repo/missing" ]
  [ "${lines[2]}" = "projects/secret symlink not to a repo -> ../repo/secret" ]
}

@test "counts links to synced directories as safe" {
  mkdir -p projects synced/notes elsewhere
  git init --quiet projects/a
  echo key >synced/key
  # The synced directory is reached through another link.
  ln -s synced cloud
  ln -s ../cloud/notes projects/notes
  ln -s "${BATS_TEST_TMPDIR}/synced/key" projects/key
  ln -s ../synced/missing projects/broken
  run "$SCRIPT" --synced cloud projects
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = "projects not only git repos" ]
  [ "${lines[2]}" = "projects/broken broken symlink -> ../synced/missing" ]
  [ "${lines[3]}" = "projects/key synced -> ${BATS_TEST_TMPDIR}/synced/key" ]
  [ "${lines[4]}" = "projects/notes synced -> ../cloud/notes" ]
  rm projects/broken
  SYNCED_DIRS="/nowhere:${BATS_TEST_TMPDIR}/synced" run "$SCRIPT" projects
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "projects git repos" ]
  run "$SCRIPT" --quiet --synced=synced projects
  [ "$output" = "" ]
}

@test "shows the home directory as ~ in the targets of links" {
  export HOME="${BATS_TEST_TMPDIR}/home"
  mkdir -p "${HOME}/synced" projects
  git init --quiet "${HOME}/repo"
  git init --quiet "${HOME}-other"
  ln -s "${HOME}-other" projects/other
  ln -s "${HOME}/repo" projects/repo
  ln -s "${HOME}/synced" projects/synced
  run "$SCRIPT" --synced "${HOME}/synced" projects "${HOME}/repo" "${HOME}-other"
  [ "$status" -eq 0 ]
  [ "${lines[1]}" = "projects/other symlink to git repo -> ${HOME}-other" ]
  [ "${lines[2]}" = "projects/repo symlink to git repo -> ~/repo" ]
  [ "${lines[3]}" = "projects/synced synced -> ~/synced" ]
}

@test "counts the usual sync locations of macOS as synced" {
  export HOME="${BATS_TEST_TMPDIR}/home"
  mkdir -p "${HOME}/Library/CloudStorage/Dropbox" "${HOME}/Library/Mobile Documents/x"
  mkdir projects
  ln -s "${HOME}/Library/CloudStorage/Dropbox" projects/dropbox
  ln -s "${HOME}/Library/Mobile Documents/x" projects/icloud
  run "$SCRIPT" projects
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "projects git repos" ]
}

@test "fails on a directory that cannot be read, and goes on with the others" {
  [ "$(id -u)" -ne 0 ] || skip "root can read any directory"
  mkdir -p projects/locked
  git init --quiet projects/repo
  chmod 000 projects/locked
  run "$SCRIPT" projects
  chmod 755 projects/locked
  [ "$status" -eq 2 ]
  [[ "$output" == *"cannot read projects/locked"* ]]
  [[ "$output" == *"projects/locked cannot be read"* ]]
  [[ "$output" == *"projects/repo git repo"* ]]
}

@test "lists only what is not in a repository with --quiet" {
  mkdir -p projects/notes
  git init --quiet projects/a
  touch projects/notes/todo
  run "$SCRIPT" --quiet projects
  [ "${lines[0]}" = "projects not only git repos" ]
  [ "${lines[1]}" = "projects/notes no git repos" ]
  [ "${lines[2]}" = "projects/notes/todo file not in a repo" ]
  [ "${#lines[@]}" -eq 3 ]
  run "$SCRIPT" -q projects/a
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "checks several directories, with spaces in their names" {
  mkdir "my projects"
  git init --quiet "my projects/a b"
  git init --quiet repo
  run "$SCRIPT" "my projects/" repo
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "my projects git repos" ]
  [ "${lines[1]}" = "my projects/a b git repo" ]
  [ "${lines[2]}" = "repo git repo" ]
}

@test "fails on a missing directory, and goes on with the others" {
  git init --quiet repo
  run "$SCRIPT" missing repo
  [ "$status" -eq 2 ]
  [[ "$output" == *"missing: no such file or directory"* ]]
  [[ "$output" == *"repo git repo"* ]]
}

@test "fails on invalid options" {
  run "$SCRIPT" --nope
  [ "$status" -eq 2 ]
  run "$SCRIPT" --depth x
  [ "$status" -eq 2 ]
  run "$SCRIPT" --depth
  [ "$status" -eq 2 ]
}

@test "does not color the output when it is not a terminal" {
  git init --quiet repo
  run "$SCRIPT" repo
  [ "$output" = "repo git repo" ]
}

@test "prints its version" {
  run "$SCRIPT" --version
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
}
