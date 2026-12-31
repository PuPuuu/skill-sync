RUBY := /usr/bin/ruby
STATE := $(HOME)/.local/share/skillshare/auto-share

.PHONY: help init sync test
help:
	@printf '%s\n' 'make init  - record the initial local-only folders once' 'make sync  - audit and share new skills once' 'make test  - test in a temporary home directory'

init:
	@if test -f "$(STATE)/existing.json"; then printf '%s\n' 'Baseline exists; preserving it.'; else $(RUBY) auto-share.rb --init; fi

sync:
	@test -f "$(STATE)/existing.json" || { printf '%s\n' 'Run make init first, before creating new skills.'; exit 1; }
	$(RUBY) auto-share.rb
	@printf '%s\n' 'For import results, check $(STATE)/events.log and skillshare status -g.'

test:
	$(RUBY) -c auto-share.rb
	$(RUBY) test.rb
