set -l source_dir (path resolve (status dirname))/functions
set -l target_dir $HOME/.config/fish/functions

# If the whole fish directory is linked into the checkout, both are the same directory, and linking
# would replace the functions with links to themselves.
if test (path resolve $target_dir) != $source_dir
    mkdir -p $target_dir
    for fun in $source_dir/*.fish
        set -l link $target_dir/(path basename $fun)
        # Only old links are replaced. ln refuses to overwrite a function that exists as a real file.
        test -L $link; and rm $link
        ln -s $fun $link
    end
end
