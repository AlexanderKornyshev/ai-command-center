#!/bin/bash
set -eu
for binary in "$HOME/.local/bin/claude" /opt/homebrew/bin/claude /usr/local/bin/claude; do
    if test -x "$binary"; then
        unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_OAUTH_TOKEN ANTHROPIC_BASE_URL
        exec "$binary" auth login --claudeai
    fi
done
echo 'Claude Code CLI was not found.'
exit 1
