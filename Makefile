NAME       := rage

# Builds use Forge when it is on PATH (the buildlib forge tool installs it),
# and plain cargo otherwise.
CARGO ?= $(if $(shell command -v forge 2>/dev/null),forge,cargo)
TEST_TARGETS := --lib --tests
HOST       := $(shell rustc -vV | awk '/^host:/ {print $$2}')
TARGET     ?= $(subst -unknown-linux-gnu,-unknown-linux-musl,$(HOST))

.PHONY: build test check release qualify install lint publish bench bench-check bench-list

build:
	$(CARGO) build

test:
	$(CARGO) build --quiet -p age-plugin --example age-plugin-unencrypted
	$(CARGO) test --quiet

check:
	@mkdir -p .work/tmp
	TMPDIR="$(CURDIR)/.work/tmp" CARGO_BUILD_WARNINGS=deny $(CARGO) check --workspace --all-targets
	TMPDIR="$(CURDIR)/.work/tmp" $(CARGO) build --quiet -p age-plugin --example age-plugin-unencrypted
	TMPDIR="$(CURDIR)/.work/tmp" $(CARGO) test --workspace --lib --tests

# Builds a release. On Linux it links the pinned Crabc libc.
release:
	bootstrap/buildlib-tasks tasks/build.xsh $(TARGET)

# Builds a release and runs rage's tests for the same target.
qualify:
	bootstrap/buildlib-tasks tasks/build.xsh $(TARGET) --test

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
