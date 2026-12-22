# pnpm's home is its default unless something set it already, such as conf.d/local.fish: under
# $XDG_DATA_HOME if that is set, else the second entry on macOS and the third on Linux.
# Don't run `pnpm setup`: it would append this block again, with an absolute home path, to this
# tracked and public file.
if not set -q PNPM_HOME
    for dir in $XDG_DATA_HOME/pnpm $HOME/Library/pnpm $HOME/.local/share/pnpm
        if test -d $dir
            set -gx PNPM_HOME $dir
            break
        end
    end
end

set -l nodenv_root $NODENV_ROOT
test -n "$nodenv_root"; or set nodenv_root $HOME/.nodenv

# fish_add_path leaves out directories that do not exist, so this needs no check per tool.
# nodenv gets only its shims on the path. `nodenv init - fish` would also define `nodenv shell`,
# load the completions and rehash, but it starts nodenv twice in every shell: the first start alone
# took 60-80 ms (nodenv 1.6.2, macOS).
# pnpm 11 and later put the programs of global packages in bin, older versions directly in its home.
fish_add_path --path $HOME/.local/bin $HOME/.cargo/bin $HOME/.bin $nodenv_root/shims $PNPM_HOME/bin $PNPM_HOME

# Makes cmake write compile_commands.json, which clangd reads.
set -gx CMAKE_EXPORT_COMPILE_COMMANDS TRUE

if status is-interactive; and type -q starship
    # Plain `starship init fish` only prints a line that runs starship a second time for this.
    starship init fish --print-full-init | source
end
