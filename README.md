# dotfiles

Personal macOS dotfiles: zsh, yabai/skhd window management, WezTerm, xbar
plugins, and helper scripts in `bin/`.

## Install

```
make install
```

Installs Homebrew packages (yabai, skhd, xbar, wezterm, zoxide), symlinks
configs into `~/.config`, links `bin/` scripts into `~/.local/bin`, and sets
up `~/.zshrc`. No `sudo` required.

Machine-specific settings (env vars, Chrome profile mappings) live in
`~/.profile`, which is created locally and **never committed**. To map Chrome
profiles, run separately:

```
make check-chrome-profiles
```

## Settings app

`make install` also builds **Dotfiles.app** into `/Applications`: a native
window onto the files in this repo. There is no database and no second copy of
anything. The app reads the same `skhdrc`, `yabairc`, `wezterm.lua`, `zshrc` and
`book_config.json` you would edit by hand, changes only the lines you touch, and
picks up edits made in any other editor.

- Click a row to open it, click away to save. `Cmd-Z` undoes any change.
- Start typing anywhere to find a setting; `cmd shift l` finds what those keys do.
- `Cmd-E` switches between the settings and the file itself.
- **Changes** lists what differs from the last commit, ready to commit and push.
- **This Mac** shows what is linked and running, and can run `make` for you.

The source is in `app/`: Swift, no dependencies, built with the Command Line
Tools. Without them `make` skips the app and installs everything else.

```
make install_app            # build and install only the app
make install INSTALL_APP=0  # everything except the app
make test_app               # check that the app edits the config files correctly
```

## Lint

```
make lint
```

## Uninstall

```
make uninstall
```

Older installs symlinked scripts into `/usr/local/bin`; remove those legacy
links with:

```
make cleanup-legacy-bin   # needs sudo
```

## Secrets

To decrypt `secrets.enc`, run

```
openssl aes-256-cbc -d -a -in secrets.enc
```

and enter the password.

When re-encrypting, use the modern KDF (the legacy format uses a weak
one-iteration digest):

```
openssl aes-256-cbc -salt -pbkdf2 -iter 200000 -a -in secrets.txt -out secrets.enc
```
