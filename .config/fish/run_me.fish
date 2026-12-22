curl -sL https://raw.githubusercontent.com/jorgebucaran/fisher/main/functions/fisher.fish | source && fisher install jorgebucaran/fisher
fisher install tomyun/base16-fish
base16-papercolor-dark
fisher install danhper/fish-ssh-agent

fish_add_path --path $HOME/.cargo/bin $HOME/.bin
set -u -x CMAKE_EXPORT_COMPILE_COMMANDS TRUE

# starship is not installed here: how depends on the system (https://starship.rs). config.fish
# starts it once it is there.
fish (status dirname)/link_config.fish
