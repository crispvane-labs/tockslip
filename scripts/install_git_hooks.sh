#!/bin/zsh
# Copyright 2026 Tockslip Contributors
# SPDX-License-Identifier: Apache-2.0
#
# Configures local Git to enforce the tracked Zero-PII pre-commit hook.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
chmod +x "$REPO_ROOT/.githooks/pre-commit"
/usr/bin/git -C "$REPO_ROOT" config core.hooksPath .githooks
echo "Configured Git core.hooksPath -> .githooks"
