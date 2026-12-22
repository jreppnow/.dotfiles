if status is-interactive; and type -q nodenv
    # Without the argument, nodenv guesses the shell and can print bash code.
    nodenv init - fish | source
end

if status is-interactive; and type -q starship
    # Plain `starship init fish` only prints a line that runs starship a second time for this.
    starship init fish --print-full-init | source
end
