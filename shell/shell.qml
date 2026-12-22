//@ pragma UseQApplication

// Entry point: one bar per screen.
import Quickshell
import "." // Config
import "bar"

ShellRoot {
    Variants {
        model: Config.screens

        Bar {}
    }
}
