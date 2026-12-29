# My dotfiles

This repository contains the dotfiles for my system

## Requirements 

Following packages need to be installed on your system

### Required packages
```bash 
$ sudo apt install git
$ sudo apt install stow # https://www.youtube.com/watch?v=y6XCebnB9gs
```

## Instalation

First, clone the dotfiles repo in your $HOME directory using git

```bash
$ git clone https://github.com/Billypl/dotfiles
$ cd dotfiles
```
then use GNU stow to create symlinks
```bash
$ stow --no-folding .
```
`--no-folding` links single files, so `~/.local` stays a regular directory instead of becoming a link into this repo.

## claude-tmux

`.local/bin/claude-tmux` remembers Claude Code sessions opened in tmux and reopens them after a restart. Requires `tmux` and `jq`.

```bash
$ claude-tmux list    # show saved sessions
$ claude-tmux restore # reopen them, each in its own tmux window
```

Sessions are recorded by Claude Code hooks. Merge this into `~/.claude/settings.json`:

```json
{
  "hooks": {
    "SessionStart": [{ "hooks": [{ "type": "command", "command": "~/.local/bin/claude-tmux track" }] }],
    "SessionEnd": [{ "hooks": [{ "type": "command", "command": "~/.local/bin/claude-tmux track" }] }]
  }
}
```
