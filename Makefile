SHELL := /bin/bash
DOTFILES := $(shell pwd)
CLAUDE_SKILLS_SRC := $(DOTFILES)/darwin/.claude/skills
CLAUDE_SKILLS_DST := $(HOME)/.claude/skills
NIX_DARWIN := $(HOME)/.config/nix-darwin

.PHONY: install stow vscode claude-skills update switch

install: stow vscode claude-skills

stow:
	stow -v -t ~ darwin
	stow -v --dotfiles -t ~ common

vscode:
ifeq ($(shell uname),Darwin)
	@mkdir -p ~/Library/Application\ Support/Code/User
	@ln -sf $(DOTFILES)/files/vscode/settings.json ~/Library/Application\ Support/Code/User/settings.json
	@echo "VSCode settings linked"
endif

claude-skills:
	@mkdir -p $(CLAUDE_SKILLS_DST)
	@for dir in $(CLAUDE_SKILLS_SRC)/*/; do \
		name=$$(basename $$dir); \
		ln -sfn $$dir $(CLAUDE_SKILLS_DST)/$$name; \
		echo "Linked claude skill: $$name"; \
	done

# Linux (garden) は Home Manager。flake は linux/ にある。
# flakes が無効な Nix でも動くように、nix にも、home-manager が呼ぶ nix にも有効にする
ifeq ($(shell uname),Linux)
HM_FLAKE := $(DOTFILES)/linux
NIX_FEATURES := nix-command flakes

# nix flake inputs を更新 (linux/flake.lock 書き換え)
update:
	nix flake update --flake $(HM_FLAKE) --extra-experimental-features '$(NIX_FEATURES)'

# Home Manager の設定を適用。flake.lock で固定した home-manager を使う。
# 既存の dotfile は *.before-hm に退避する。
# garden では、公開しない設定を重ねる o/garden の deploy.sh で適用する。ここから適用すると
# その分が外れるので、deploy.sh で適用したことがあれば止める (PUBLIC_ONLY=1 で外して適用する)
switch:
	@if [ -e "$(HOME)/.local/share/garden/home/flake.nix" ] && [ -z "$(PUBLIC_ONLY)" ]; then \
		echo "ERROR: garden には Mac の o/garden の ./deploy.sh で適用する。公開していない設定を外してよければ make switch PUBLIC_ONLY=1" >&2; \
		exit 1; \
	fi
	NIX_CONFIG='experimental-features = $(NIX_FEATURES)' nix run '$(HM_FLAKE)#home-manager' --extra-experimental-features '$(NIX_FEATURES)' -- switch -b before-hm --flake '$(HM_FLAKE)#jigsaw@garden'
else
# nix flake inputs を更新 (flake.lock 書き換え)
update:
	nix flake update --flake $(NIX_DARWIN)

# nix-darwin 設定を適用。LocalHostName が flake の構成名と一致すればそれを
# 自動適用し、一致しなければ select メニューで選ぶ (HOST=<name> で明示も可)。
switch:
	@host="$(HOST)"; \
	if [ -z "$$host" ]; then \
		hosts="$$(nix eval --raw $(NIX_DARWIN)#darwinConfigurations --apply 'c: toString (builtins.attrNames c)')"; \
		lh="$$(/usr/sbin/scutil --get LocalHostName 2>/dev/null)"; \
		if [ -n "$$lh" ] && [[ " $$hosts " == *" $$lh "* ]]; then \
			host="$$lh"; \
			echo "LocalHostName matched: $$host"; \
		else \
			PS3="apply which config? "; \
			select h in $$hosts; do [ -n "$$h" ] && host="$$h" && break; done; \
		fi; \
	fi; \
	echo "switching to $$host..."; \
	sudo darwin-rebuild switch --flake "$(NIX_DARWIN)#$$host"
endif
