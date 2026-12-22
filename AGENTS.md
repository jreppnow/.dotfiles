# Dotfiles

## Branches

- **`master` is platform independent.** It is meant for everything that works on any system, and
  changes reach it only through a pull request.
- **A platform branch, such as `mac-specific`, is `master` plus the commits only that system
  needs** (fonts, window settings, absolute paths like `/opt/homebrew/...`). A system that needs
  no overrides uses `master` directly and gets no branch.

Decide where a change belongs by asking whether another system could use it as is. If it could,
it goes to `master`, even if it was written on a machine that has a platform branch checked out.

Some files on `master` predate this rule and don't follow it yet: `i3/`, `packages` and `snaps`
are for Linux, and `tmux.conf` sets a Homebrew path. Don't take them as a precedent.

## Porting `master` to a platform branch

Rebase the platform branch, don't merge into it. Its own commits then stay on top, and
`git diff origin/master mac-specific` shows exactly what is different on that system.

Run this on a machine that uses the platform branch:

```sh
git switch mac-specific
git pull --rebase
git rebase origin/master
git push --force-with-lease --force-if-includes
```

`--force-if-includes` matters: fetching already moves `origin/mac-specific`, so
`--force-with-lease` alone would overwrite commits another machine has pushed. Other machines on
the same branch catch up with `git pull --rebase`.

Never merge a platform branch into `master`. To move a change that turned out to be platform
independent, cherry-pick it onto a branch off `master` and open a pull request.

## Checkout

Each machine keeps one main checkout, on its platform branch if it has one and on `master`
otherwise. Configuration is linked from there into the home directory, by absolute path and one
program at a time:

```sh
ln -s <absolute path to checkout>/.config/nvim ~/.config/nvim
```

fish is the exception: fisher installs plugins into `~/.config/fish`, so its files are linked one
by one, with `fish .config/fish/link_config.fish`. The script does not replace a real file. fish
writes a `config.fish` of its own on its first start, so move that one away before running it.

**The checked-out branch is therefore the live configuration.** Switching branches in that
checkout changes the running system's config, so develop changes for `master` in a separate
worktree:

```sh
git worktree add --no-track -b <branch> ../dotfiles-<branch> origin/master
```

Without `--no-track`, the new branch would have `master` as its upstream.

## Private and machine-specific settings

**This repository is public.** Anything that names a person, an employer or a single machine stays
out of every branch, platform branches included. For fish, such settings go in
`~/.config/fish/conf.d/local.fish`. fish loads it by itself, and git ignores it in case the whole
`fish` directory is linked into the checkout.

## Nvim plugins

`nvim-pack-lock.json` decides which revision of a plugin gets installed, but nvim does not move
plugins that are already there. After pulling a change to it, run this and confirm with `:write`:

```vim
:lua vim.pack.update(nil, { target = 'lockfile' })
```

`:lua vim.pack.update()` fetches new versions and rewrites the lockfile. That is a change for
`master` like any other.
