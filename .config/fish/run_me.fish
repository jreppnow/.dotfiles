curl -sL https://raw.githubusercontent.com/jorgebucaran/fisher/main/functions/fisher.fish | source && fisher install jorgebucaran/fisher
fisher install tomyun/base16-fish
base16-papercolor-dark
fisher install danhper/fish-ssh-agent

fish_add_path --path $HOME/.cargo/bin $HOME/.bin
set -u -x CMAKE_EXPORT_COMPILE_COMMANDS TRUE

fish (status dirname)/link_functions.fish

# config.fish starts starship when it is installed. It reads this one file from outside its own
# directory.
ln -s (path resolve (status dirname)/..)/starship.toml $HOME/.config/starship.toml
