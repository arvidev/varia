#!/usr/bin/env bash
# Publishes the VS Code extension to the Visual Studio Marketplace and, if
# OVSX_PAT is set, to Open VSX (used by Cursor, Windsurf, VSCodium...).
#
#   VSCE_PAT=<token> tool/publish_vscode.sh
#   VSCE_PAT=<token> OVSX_PAT=<token> tool/publish_vscode.sh
#
# The version comes from vscode/package.json; bump it and its CHANGELOG first.
set -euo pipefail
cd "$(dirname "$0")/../vscode"

: "${VSCE_PAT:?set VSCE_PAT (Azure DevOps token with Marketplace > Manage scope)}"

npm ci
npm test
npx vsce package --no-dependencies
VSIX="$(node -p "const p=require('./package.json'); p.name+'-'+p.version").vsix"

npx vsce publish --no-dependencies --packagePath "$VSIX" --pat "$VSCE_PAT"
if [ -n "${OVSX_PAT:-}" ]; then
  npx --yes ovsx publish "$VSIX" --pat "$OVSX_PAT"
fi
echo "✓ published $VSIX"
