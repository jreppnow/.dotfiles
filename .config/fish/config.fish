if status is-interactive; and type -q nodenv
    # Without the argument, nodenv guesses the shell and can print bash code.
    nodenv init - fish | source
end
