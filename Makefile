.DEFAULT_GOAL := help
.PHONY: help deps deps-update skill check lint test build smoke install uninstall release-local release-check signing-test upstream-test actionlint ci

BLOOD ?= blood
VERSION ?= $(shell git describe --tags --always --dirty 2>/dev/null || echo dev)
BIN_DIR ?= bin
DIST_DIR ?= dist
# v1.7.12
ACTIONLINT_IMAGE ?= rhysd/actionlint@sha256:b1934ee5f1c509618f2508e6eb47ee0d3520686341fec936f3b79331f9315667
EXE := $(if $(filter Windows_NT,$(OS)),.exe,)
HOST_OS := $(if $(EXE),windows,$(shell uname -s | tr '[:upper:]' '[:lower:]'))
HOST_ARCH := $(if $(filter arm64 aarch64,$(shell uname -m)),arm64,amd64)
# Linux releases are static musl builds, which need musl-dev.
MUSL_TARGET := $(if $(filter linux,$(HOST_OS)),$(if $(filter arm64,$(HOST_ARCH)),aarch64,x86_64)-unknown-linux-musl,)
export BLOOD

help:
	@echo "make deps / deps-update   Fetch locked Blood packages / update them"
	@echo "make skill                Embed skills/decide/SKILL.md after editing it"
	@echo "make check / lint / test  Type check / fail on lint warnings / run native tests"
	@echo "make build / smoke        Build bin/decide / exercise it as a process, offline"
	@echo "make install              Build, install it and refresh managed skills"
	@echo "make uninstall            Run the per-user uninstaller; keeps credentials and integrations"
	@echo "make release-local        Build and verify a release bundle for this platform"
	@echo "make release-check        Verify the existing release bundle"
	@echo "make signing-test         Exercise the macOS signing script with simulated Apple tools"
	@echo "make upstream-test        Exercise the Blood advisory check with a simulated gh"
	@echo "make actionlint           Lint GitHub workflows; needs Docker"
	@echo "make ci                   Run all local checks"

deps:
	$(BLOOD) pkg fetch

deps-update:
	$(BLOOD) pkg update

skill:
	$(BLOOD) run tools/embed_skill.blood

check:
	$(BLOOD) check

lint:
	@$(BLOOD) lint --json | grep -q '"errors":0,"warnings":0,' || { $(BLOOD) lint 2>&1 | grep -v ' advice lint'; exit 1; }

test:
	$(BLOOD) test

build:
	sh scripts/build.sh "$(BIN_DIR)/decide$(EXE)" "$(VERSION)"

smoke: build
	bash scripts/smoke.sh "$(BIN_DIR)/decide$(EXE)" "$(VERSION)"

install: build
	"$(BIN_DIR)/decide$(EXE)" install-self --refresh-skills

uninstall:
ifeq ($(OS),Windows_NT)
	powershell -NoProfile -ExecutionPolicy Bypass -File scripts/uninstall.ps1
else
	sh scripts/uninstall.sh
endif

release-local:
	sh scripts/build.sh "$(DIST_DIR)/decide_$(HOST_OS)_$(HOST_ARCH)$(EXE)" "$(VERSION)" "$(MUSL_TARGET)"
	bash scripts/smoke.sh "$(DIST_DIR)/decide_$(HOST_OS)_$(HOST_ARCH)$(EXE)" "$(VERSION)"
	bash scripts/bundle.sh write "$(DIST_DIR)" "$(VERSION)" "$(HOST_OS)/$(HOST_ARCH)"
	$(MAKE) release-check

release-check:
	bash scripts/bundle.sh check "$(DIST_DIR)"

signing-test:
	bash scripts/test-macos-signing.sh

upstream-test:
	bash scripts/test-check-upstream.sh

actionlint:
	docker run --rm -v "$(CURDIR):/repo:ro" -w /repo $(ACTIONLINT_IMAGE)

ci: check lint test smoke release-local signing-test upstream-test actionlint
