.PHONY: install update format lint test clean build-examples check-port-inventory check-source-parity check-test-parity check-parity check-go-port-inventory check-go-source-parity check-go-test-parity verify-parity-skill parity-specs parity-shell

CACHE_ROOT := $(abspath ./temp/cache)
# Canonical parity implementation: the installed cross-language skill, reached
# through the thin forwarding wrappers in ./scripts.
PARITY_SKILL_DIR ?= $(HOME)/.agents/skills/crystal_forge/skills/cross-language-crystal-parity
PORT_PARSER ?= regex
export PARITY_SKILL_DIR
export PORT_PARSER
PARITY_SPECS := $(wildcard spec/*_parity_spec.cr) $(wildcard spec/parity)
EXAMPLE_SRC_DIR := bubbletea-examples/src
EXAMPLE_OUT := $(abspath ./temp/examples)
# `src/` first: `shards install` fetches `bubbles`, which depends on this shard,
# so a published copy lands in `lib/bubbletea`. Examples must compile against the
# working tree, not that copy.
EXAMPLE_CRYSTAL_PATH := $(abspath src):$(abspath lib):$(shell crystal env CRYSTAL_PATH)
EXAMPLE_SRCS := $(filter-out $(EXAMPLE_SRC_DIR)/bubbletea-examples.cr,$(wildcard $(EXAMPLE_SRC_DIR)/*.cr))
# Shards not present in ./lib: examples requiring them are skipped, not failed.
# `bubbles` is a development dependency (see shard.yml), so nothing is skipped
# on a normal checkout; the list keeps the target usable without it.
EXAMPLE_MISSING_SHARDS := bubbles
export CRYSTAL_CACHE_DIR := $(CACHE_ROOT)/crystal
export SHARDS_CACHE_PATH := $(CACHE_ROOT)/shards
export GOCACHE := $(CACHE_ROOT)/go-build
export GOMODCACHE := $(CACHE_ROOT)/go-mod
export GOFLAGS := -modcacherw

install:
	mkdir -p "$(CACHE_ROOT)"
	shards install

update:
	mkdir -p "$(CACHE_ROOT)"
	shards update

format:
	# Scope to this project: bubbletea-examples/ is a submodule with its own
	# lib/, and formatting vendored shards makes this gate fail on their code.
	crystal tool format --check src spec

lint:
	ameba --fix
	ameba

test:
	crystal spec

build-examples:
	mkdir -p "$(EXAMPLE_OUT)"
	set -e; \
	for file in $(EXAMPLE_SRCS); do \
		name=$$(basename "$$file" .cr); \
		skip=; \
		for shard in $(EXAMPLE_MISSING_SHARDS); do \
			if [ ! -d "lib/$$shard" ] && grep -q "^require \"$$shard\"" "$$file"; then \
				skip="$$shard"; \
				break; \
			fi; \
		done; \
		if [ -n "$$skip" ]; then \
			echo "[build-examples] $$name (skip, needs $$skip)"; \
			continue; \
		fi; \
		out="$(EXAMPLE_OUT)/$$name"; \
		if [ -f "$$out" ] && [ "$$file" -ot "$$out" ]; then \
			echo "[build-examples] $$name (skip, up-to-date)"; \
		else \
			echo "[build-examples] $$name (build)"; \
			CRYSTAL_PATH="$(EXAMPLE_CRYSTAL_PATH)" \
				crystal build "$$file" -o "$$out"; \
		fi; \
	done

clean:
	if [ -d ./temp ]; then find ./temp -mindepth 1 -delete; fi

check-port-inventory:
	./scripts/check_port_inventory.sh . plans/inventory/go_port_inventory.tsv vendor/bubbletea go

check-source-parity:
	./scripts/check_source_parity.sh . plans/inventory/go_source_parity.tsv vendor/bubbletea go

check-test-parity:
	./scripts/check_test_parity.sh . plans/inventory/go_test_parity.tsv vendor/bubbletea go

check-parity: check-port-inventory check-source-parity check-test-parity check-go-port-inventory check-go-source-parity check-go-test-parity

verify-parity-skill:
	"$(PARITY_SKILL_DIR)/scripts/verify_skill_install.sh" . go $(PORT_PARSER)

check-go-port-inventory:
	./bin/check_go_port_inventory.sh . docs/go_port_inventory.tsv vendor/bubbletea

check-go-source-parity:
	./bin/check_go_source_parity.sh . docs/go_source_parity.tsv vendor/bubbletea

check-go-test-parity:
	./bin/check_go_test_parity.sh . docs/go_test_parity.tsv vendor/bubbletea

parity-specs:
	./scripts/parity_env.sh crystal spec $(PARITY_SPECS)

parity-shell:
	@echo "Run: source ./scripts/parity_env.sh"
