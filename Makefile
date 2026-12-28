NAME       := rage

# Builds use Forge when it is on PATH (the buildlib forge tool installs it),
# and plain cargo otherwise.
CARGO ?= $(if $(shell command -v forge 2>/dev/null),forge,cargo)
TEST_TARGETS := --lib --tests
HOST       := $(shell rustc -vV | awk '/^host:/ {print $$2}')
TARGET     ?= $(subst -unknown-linux-gnu,-unknown-linux-musl,$(HOST))
TARGET_ENV := $(shell printf '%s' "$(TARGET)" | tr '[:lower:]-' '[:upper:]_')
CARGO_CMD  := $(if $(findstring -linux-musl,$(TARGET)),$(shell command -v musl-cargo 2>/dev/null || printf cargo),cargo)
cargo = $(if $(findstring -linux-musl,$(TARGET)),,$(if $(filter release-static test,$(1)),CARGO_TARGET_$(TARGET_ENV)_LINKER=clang ,)$(if $(filter release-static,$(1)),RUSTFLAGS="-Cpanic=abort")) MUSL_TARGET="$(TARGET)" MUSL_BUILD_MODE="$(1)" $(if $(filter release-static,$(1)),$(CARGO_CMD),$(CARGO))

.PHONY: build test check test-ci release verify-release install lint publish bench bench-check bench-list

build:
	$(call cargo,static) build

test:
	$(call cargo,test) build --quiet -p age-plugin --example age-plugin-unencrypted
	$(call cargo,test) test --quiet

check:
	@mkdir -p .work/tmp
	TMPDIR="$(CURDIR)/.work/tmp" CARGO_BUILD_WARNINGS=deny $(CARGO) check --workspace --all-targets
	TMPDIR="$(CURDIR)/.work/tmp" $(CARGO) build --quiet -p age-plugin --example age-plugin-unencrypted
	TMPDIR="$(CURDIR)/.work/tmp" $(CARGO) test --workspace --lib --tests

test-ci:
	@test -x "target/$(TARGET)/dist/$(NAME)"
	$(call cargo,test) build --quiet --release -p age-plugin --example age-plugin-unencrypted
	$(call cargo,test) test --quiet --release -p $(NAME)

release:
	$(call cargo,release-static) clean -p $(NAME) --profile dist --target $(TARGET)
	$(call cargo,release-static) build --profile dist -p $(NAME) \
	  -Z build-std=std \
	  -Z build-std-features= \
	  --target $(TARGET)

verify-release:
	@test -f "target/$(TARGET)/dist/$(NAME)"
	@if echo "$(TARGET)" | grep -q -- '-linux-musl$$'; then \
		command -v readelf >/dev/null || { echo 'readelf is required for release verification'; exit 1; }; \
		file "target/$(TARGET)/dist/$(NAME)" | grep -Eq 'static-pie linked|statically linked' || { echo 'release is not statically linked'; exit 1; }; \
		file "target/$(TARGET)/dist/$(NAME)" | grep -q 'stripped' || { echo 'release is not stripped'; exit 1; }; \
		! readelf -l "target/$(TARGET)/dist/$(NAME)" | grep -q INTERP || { echo 'release has a dynamic ELF interpreter'; exit 1; }; \
		! readelf -d "target/$(TARGET)/dist/$(NAME)" | grep -q NEEDED || { echo 'release has dynamic dependencies'; exit 1; }; \
	else \
		echo "Skipping ELF checks for $(TARGET)"; \
	fi

lint:
	CARGO_BUILD_WARNINGS=deny $(CARGO) check --workspace --all-targets

publish:
	./tools/publish_age_core.sh

# Benchmarks (see tools/bench.sh): BENCH_ARGS="--tier change", "--tier full" only when asked.
bench:
	./tools/bench.sh $(BENCH_ARGS)

bench-check:
	./tools/bench.sh --check $(BENCH_ARGS)

bench-list:
	./tools/bench.sh --list $(BENCH_ARGS)

install: release
	@set -eu; \
	  install_dir="$(HOME)/.local/bin"; \
	  mkdir -p "$$install_dir"; \
	  install -m 755 "target/$(TARGET)/dist/$(NAME)" "$$install_dir/$(NAME)"; \
	  ln -sf "$(NAME)" "$$install_dir/$(NAME)-keygen"; \
	  if test "$$(uname -s)" = Darwin; then codesign -fs - "$$install_dir/$(NAME)"; fi

.PHONY: clean
clean:
	@if test -L ./target || { test -e ./target && ! test -d ./target; }; then \
	  printf '%s\n' 'make clean: ./target must be a local build directory' >&2; exit 1; \
	fi
	rm -rf -- ./target
