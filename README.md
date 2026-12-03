# Termdeck

Termdeck is a searchable command palette for the terminal. It combines commands
you save globally, commands saved for the current project, and tasks from a
Taskfile in the current directory.

Press a shortcut, type a few characters, and run or insert the selected command.

## Install

On Linux with Bash and Kitty:

```bash
curl -fsSL https://raw.githubusercontent.com/lazerduck/termdeck/main/install.sh | bash
~/.local/bin/termdeck setup
```

`termdeck setup` shows the files it will change and asks before modifying them.
It creates backups, can be run repeatedly, and supports a preview:

```bash
termdeck setup --dry-run
```

Open a new Kitty tab after setup. Press Ctrl+Shift+P to open Termdeck. Ctrl-G is
also available as a terminal-independent Bash shortcut.

### Requirements

- Bash 4 or newer
- [Task](https://taskfile.dev/)
- `fzf`
- `jq`
- Python 3 with PyYAML

Run `termdeck doctor` to check the dependencies and discovered configuration.

## Use

Inside the palette:

| Key | Action |
| --- | --- |
| Enter | Execute the selected command or task |
| Alt-Enter | Insert it at the current prompt without executing |
| Ctrl-N | Save the current prompt, a history entry, or another command |
| Ctrl-E | Edit the selected Termdeck-owned command |
| Ctrl-U | Install the latest Termdeck release |
| Ctrl-D | Delete the selected saved command (prompts to confirm; Cancel is the default) |
| Alt-Up / Alt-Down | Move a saved command up or down |

The update shortcut reloads the Bash integration and reports whether the
installed version changed.

Termdeck stores its own commands in:

```text
Global: ~/.config/termdeck/commands.yaml
Local:  ./.termdeck.yaml
```

It also reads tasks from these files without modifying them:

```text
Global: ~/.config/termdeck/Taskfile.yml
Local:  ./Taskfile.yml (including Task's supported filename variants)
```

Termdeck looks only in the exact current directory for local configuration; it
does not walk up through parent directories.

## CLI

```text
termdeck                   Open the palette
termdeck add               Add a saved command using flags
termdeck delete            Delete a saved command by name (non-interactive)
termdeck edit               Edit a saved command by name (non-interactive)
termdeck run                Run a saved command by name (non-interactive)
termdeck reorder           Move a saved command within its global or local list
termdeck update            Install the latest release and report its version
termdeck list              Print the merged global and local catalog
termdeck list --global     Global commands and tasks only
termdeck list --local      Local commands and tasks only
termdeck setup             Configure Bash and Kitty
termdeck setup --dry-run   Preview setup changes
termdeck doctor            Check dependencies and configuration
termdeck version           Print the version
```

For example:

```bash
termdeck add --global --name 'Docker: list all' --command 'docker ps -a'
termdeck add --local --name 'Start development' --command 'npm run dev'
termdeck delete --global --name 'Docker: list all'
termdeck edit --global --name 'Docker: list all' --command 'docker ps -a --format table'
termdeck run --global --name 'Docker: list all'
termdeck run --global --name 'docker:list-all'
termdeck run --global --name 'demo'
termdeck run --local --name 'test'
termdeck list                   # all sources
termdeck list --local           # this project's commands and tasks only
termdeck list --global          # globally saved commands and tasks only
termdeck reorder --global --name 'Docker: list all' --first
termdeck reorder --local --name 'Start development' --down
termdeck update
```

`termdeck edit` updates only supplied fields. Use `--description ''` to clear a
description, `--new-name 'New name'` to rename, or combine either with
`--command 'new command'`. Empty commands and new names are rejected.

Deleting from the picker (`Ctrl-D`) first shows a confirmation prompt with the
selected command's name and scope; `Cancel` is the default and the configuration
is left unchanged unless `Delete` is chosen explicitly. The CLI `delete` verb
removes without prompting.

## Install from a checkout

```bash
git clone https://github.com/lazerduck/termdeck.git
cd termdeck
./install.sh
~/.local/bin/termdeck setup
```

The installer preserves an existing global command file.

## Development

```bash
./tests/smoke.sh
./tests/widget.sh
./tests/install.sh
./tests/update.sh
```

The current prototype targets Bash and Kitty. Zsh, Fish, and additional terminal
integrations can be added independently of the command catalog.

## License

MIT
