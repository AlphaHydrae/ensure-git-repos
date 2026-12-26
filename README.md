# ensure-git-repos

Shell script that checks whether directories contain only Git repositories.

It will highlight plain files and directories to help you identify things you
may have forgotten to put under version control.



## Usage

```
ensure-git-repos [OPTION]... [DIR]...

Options:
  -d, --depth N   look N levels inside each DIR (default: 2)
  -q, --quiet     list only what is neither in a repository nor synced, nor a
                  safe link
      --synced DIR
                  also count DIR as synced (can be repeated)
      --no-color  do not use colors
  -h, --help      show this help, then exit
  -v, --version   print the version, then exit
```

Symbolic links to synced directories (e.g. Dropbox or iCloud Drive) count as
safe, and so do those to repositories, but only inside the directories being
checked: a repository elsewhere is easily forgotten. Run
`ensure-git-repos --help` for which directories are synced, and what each line
of the output means.



## Installation

With [Homebrew][brew]:

```
brew install alphahydrae/tools/ensure-git-repos
```

With curl:

```
curl -sSLo /usr/local/bin/ensure-git-repos \
  https://raw.githubusercontent.com/AlphaHydrae/ensure-git-repos/v2.0.0/ensure-git-repos.sh && \
  chmod +x /usr/local/bin/ensure-git-repos
```

With wget:

```
wget -O /usr/local/bin/ensure-git-repos \
  https://raw.githubusercontent.com/AlphaHydrae/ensure-git-repos/v2.0.0/ensure-git-repos.sh && \
  chmod +x /usr/local/bin/ensure-git-repos
```



## Tests

The tests use [Bats](https://github.com/bats-core/bats-core) (see
`.tool-versions`):

```
bats tests
```



[brew]: https://brew.sh/
