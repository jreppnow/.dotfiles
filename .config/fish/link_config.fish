# Defined first because fish runs a script from the top and needs a function before its first call.
function replace_link --argument-names source link
    # Only an old link is replaced, never a real file: it may hold settings that are not tracked.
    test -L $link; and rm $link
    if test -e $link
        echo "$link is a real file. Move it away and run this script again." >&2
        return 1
    end
    ln -s $source $link
end

set -l source_dir (path resolve (status dirname))
set -l target_dir $HOME/.config/fish
set -l failed 0

# If the whole fish directory is linked into the checkout, both are the same directory, and linking
# would replace the files with links to themselves.
if test (path resolve $target_dir) != $source_dir
    mkdir -p $target_dir/functions
    # The files are linked one by one because fisher installs plugins into the same directories.
    for file in $source_dir/config.fish $source_dir/functions/*.fish
        replace_link $file $target_dir/(string replace $source_dir/ '' $file); or set failed 1
    end
end

# starship's config is a single file directly in ~/.config, so it needs a link of its own.
replace_link (path dirname $source_dir)/starship.toml $HOME/.config/starship.toml; or set failed 1

exit $failed
