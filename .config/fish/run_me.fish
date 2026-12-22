curl -sL https://raw.githubusercontent.com/jorgebucaran/fisher/main/functions/fisher.fish | source && fisher install jorgebucaran/fisher
fisher install tomyun/base16-fish
base16-papercolor-dark
fisher install danhper/fish-ssh-agent

fish_add_path --path $HOME/.cargo/bin $HOME/.bin
set -u -x CMAKE_EXPORT_COMPILE_COMMANDS TRUE

fish (status dirname)/link_functions.fish

# starship is not installed here: how depends on the system (https://starship.rs). config.fish
# starts it once it is there.
# Its config is a single file directly in ~/.config, so it needs a link of its own.
set -l starship_link $HOME/.config/starship.toml
# As in link_functions.fish: only an old link is replaced, ln refuses to overwrite a real file.
test -L $starship_link; and rm $starship_link
ln -s (path resolve (status dirname)/..)/starship.toml $starship_link
