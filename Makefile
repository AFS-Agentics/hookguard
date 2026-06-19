#!/usr/bin/env bash
#
# hookguard — Makefile
# Build, test, and install automation.

.PHONY: all install test clean help

all: test

# Install hookguard (symlink into PATH)
install:
	@echo "Installing hookguard..."
	@mkdir -p ~/.local/bin 2>/dev/null || true
	@ln -sf "$(CURDIR)/bin/hookguard" ~/.local/bin/hookguard 2>/dev/null || \
		ln -sf "$(CURDIR)/bin/hookguard" /usr/local/bin/hookguard 2>/dev/null || \
		echo "WARNING: Could not create symlink. Add $(CURDIR)/bin to your PATH."
	@echo "Installation complete."

# Run test suite
test:
	@echo "Running hookguard test suite..."
	@HG_TEST_DIR="$(CURDIR)" BATS_LIBDIR="$(CURDIR)/tests" \
		/opt/homebrew/bin/bats -r $(CURDIR)/tests/ || true

# Run specific test file
test-file:
	@if [ -z "$(FILE)" ]; then \
		echo "Usage: make test-file FILE=tests/test_validate.bats"; \
		exit 1; \
	fi
	@/opt/homebrew/bin/bats $(CURDIR)/$(FILE)

# Clean up temporary files
clean:
	@find . -name '*.backup.*' -delete 2>/dev/null || true
	@echo "Clean complete."

# Shell-check (if shellcheck is available)
shellcheck:
	@if command -v shellcheck >/dev/null 2>&1; then \
		shellcheck bin/hookguard lib/*.sh; \
	else \
		echo "shellcheck not available. Install with: brew install shellcheck"; \
	fi

# Help
help:
	@echo "hookguard Makefile targets:"
	@echo "  make install     - Install hookguard into PATH"
	@echo "  make test        - Run full BATS test suite"
	@echo "  make test-file FILE=<path> - Run a specific test file"
	@echo "  make clean       - Remove temporary files"
	@echo "  make shellcheck  - Run shellcheck on source files"
	@echo "  make help        - Show this help"
