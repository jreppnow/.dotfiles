# pnpm keeps its global packages in a platform-specific directory: the first is its default on
# macOS, the second on Linux.
for dir in $HOME/Library/pnpm $HOME/.local/share/pnpm
    if test -d $dir
        set -gx PNPM_HOME $dir
        break
    end
end

set -l nodenv_root $NODENV_ROOT
test -n "$nodenv_root"; or set nodenv_root $HOME/.nodenv

# fish_add_path leaves out directories that do not exist, so this needs no check per tool.
# nodenv gets only its shims on the path. `nodenv init - fish` would also define `nodenv shell` and
# rehash, but it starts nodenv twice in every shell: the first start alone took 60-80 ms
# (nodenv 1.6.2, macOS).
fish_add_path --global --path $HOME/.local/bin $nodenv_root/shims $PNPM_HOME

if status is-interactive; and type -q starship
    # Plain `starship init fish` only prints a line that runs starship a second time for this.
    starship init fish --print-full-init | source
end
