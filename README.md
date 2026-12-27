# Pixel Office for Rex

Every coding agent in Rex as a character in a small office. Inspired by [Pixel Agents](https://github.com/pixel-agents-hq/pixel-agents); code and art are original.

![Two rooms with characters at desks](screenshot.png)

Each Rex session is a room. Helpers (sub-agents) are smaller and sit beside their agent. Claude's background commands show up the same way, named "command".

| Character | Meaning |
|---|---|
| Typing, reading a book, dark screen | Working. A guess from the first word of the agent's message |
| Yellow bubble `!` `?` or key | Needs your approval, an answer, or a sign-in |
| Green tick | Finished. After 20 seconds they walk to the lounge |
| Red cross | Failed |
| In the lounge with coffee | Idle |

A finished agent can stay after its program closes, because Rex keeps that status until you return to the pane.

## Start

You need [Rex](https://www.superlogical.com/rex) on macOS or Linux. Tested on Linux with Rex 1.0.1 and 1.1.0-preview.4. It should also work on a Mac, but that isn't tested yet.

Clone this repository, then in its folder:

```sh
mkdir -p ~/.local/bin && ln -s "$PWD/pixel-office" ~/.local/bin/
```

In any Rex pane:

```sh
pixel-office              # show the office beside this pane, or hide it
pixel-office SERVER       # agents of another Rex server: user@machine, or a label from `rex hosts`
pixel-office --here       # use this pane instead of a new one
```

- **In Claude Code:** type `! pixel-office`.
- **Another server:** `enter` selects the right pane there, but you open that server in Rex yourself. If the connection drops, the office keeps trying.
- It only sees agents that run inside Rex.

## Keys

Click the office first.

| Key | Action |
|---|---|
| Arrows, `tab`, click | Select |
| `enter`, second click | Go to that agent |
| `n` | Next agent that needs you |
| `s` | Small or large characters |
| `l` | List or office. Small panes always show the list, and a full office scrolls to the selected agent |
| `q` | Close |

- **Another session:** Rex can only switch your app if **Settings > General > Client Info > Remote Control** is on. It lets other programs control the app too, so it is off by default. Without it, the right tab is prepared and the office tells you which session to open.
- **Sounds:** none here. Rex has its own under **Settings > Notifications > Program Activity**.
- **Broken small characters:** they need a font with Unicode 16 octants. If yours lacks them, press `s` for large ones.
- **Many agents in a big window:** the picture builds up over a few frames and moves less often, to stay light.

It reads only what agents report to Rex. It never types into them or opens their conversations.

## As a Rex plugin (experimental)

The same office can run as a real Rex plugin, with entries in the command palette: **Pixel Office: Show or Hide Beside This Pane** and **Pixel Office: Open in a New Tab**. It only shows agents of its own server. Most people don't need this: it replaces the Rex server of your account with a preview, and only works on Linux with systemd.

Needs Rex 1.1.0-preview.4 in `~/.local/opt/rex/1.1.0-preview.4/`. The plugin API is undocumented and may change with any Rex update. Only `init.lua` and `config/init.lua` depend on it.

```sh
tools/switch.sh     # this account only: preview Rex plus this plugin
tools/rollback.sh   # back to the installed Rex and keep all tabs
```

1. Run it in a Rex shell tab. It refuses while an agent is busy.
2. Quit Rex on every Mac, iPhone and iPad. The script waits for this, up to 10 minutes. An open app would reconnect at once and start the old Rex again.
3. Wait one minute, open Rex, and read `~/.local/state/pixel-office/switch.log`.

**Both restart this account's Rex server.** Tabs and panes return and Claude conversations resume, but pane text, running commands and helpers are lost. If the switch fails, it goes back by itself. Rolling back keeps your tabs, also those made after the switch.

**Claude chats only come back if Rex's hook is installed** in that account. Run `rex skill setup --agent claude`, then quit each chat and start it again with `claude --resume`. Both scripts refuse if an open chat can't come back. A chat that comes back may ask for permissions again.

### Another account

`tools/package.sh` puts `setup.sh` and the plugin in `/tmp/pixel-office-setup`. The other account runs `/tmp/pixel-office-setup/setup.sh`. The first time it installs, and after that it updates without restarting Rex.

### Try it on a Mac

Copy `/tmp/pixel-office-setup` to the Mac and run `mac-test.sh` from it. It starts a separate test Rex in `~/pixel-office-test` with pretend agents and leaves your own Rex alone. `mac-test.sh remove` deletes it. So far it is only tested on Linux.

## Test

```sh
tests/run.sh        # the plugin, on a private Rex server
tests/tui.sh        # the pixel-office command, on two private servers
tests/rehearse.sh   # switch and rollback, on a throwaway service
tests/load.sh 30    # CPU and memory with 30 agents
```

After changing a file: `rex api call server.plugin_restart '{"name":"pixel-office"}'`.

## License

[MIT](LICENSE). Not affiliated with Rex or Pixel Agents.
