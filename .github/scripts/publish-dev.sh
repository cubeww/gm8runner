#!/usr/bin/env bash
set -euo pipefail

cd "$1"
tag=dev
title="Development build #$GITHUB_RUN_NUMBER"
prefix="gm8runner-$GITHUB_RUN_NUMBER.$GITHUB_RUN_ATTEMPT"
repo_url="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY"
download_url="$repo_url/releases/download/$tag"

# Build jobs can finish out of order, including manual reruns of old pushes.
release=$(gh api --paginate 'repos/{owner}/{repo}/releases?per_page=100' --jq '.[] | select(.tag_name == "dev") | [.id, .name] | @tsv')
IFS=$'\t' read -r release_id previous_title <<< "$release"
if [[ $previous_title =~ ^Development\ build\ #([0-9]+)$ ]] && (( BASH_REMATCH[1] > GITHUB_RUN_NUMBER )); then
    echo "Skipping this run because $previous_title is already published."
    exit 0
fi

mv gm8runner.exe "$prefix-windows-x64.exe"
mv gm8runner "$prefix-linux-x64"
mv gm8runner-macos.zip "$prefix-macos.zip"
mv gm8runner-wasm.zip "$prefix-wasm.zip"
assets=("$prefix-windows-x64.exe" "$prefix-linux-x64" "$prefix-macos.zip" "$prefix-wasm.zip")
for asset in "${assets[@]}"; do
    test -s "$asset"
done

notes="$RUNNER_TEMP/dev-release.md"
cat > "$notes" <<EOF
Built from [$GITHUB_SHA]($repo_url/commit/$GITHUB_SHA).

- [Windows x64 executable]($download_url/$prefix-windows-x64.exe)
- [Linux x64 executable]($download_url/$prefix-linux-x64) (run \`chmod +x $prefix-linux-x64\` after downloading)
- [macOS app bundle]($download_url/$prefix-macos.zip)
- [WebAssembly build]($download_url/$prefix-wasm.zip)
EOF

old_assets=""
if [[ -n $release_id ]]; then
    old_assets=$(gh api --paginate "repos/{owner}/{repo}/releases/$release_id/assets?per_page=100" \
        --jq '.[].name | select(test("^gm8runner-[0-9]+\\.[0-9]+-(windows-x64\\.exe|linux-x64|macos\\.zip|wasm\\.zip)$"))')
else
    gh release create "$tag" --draft --prerelease --target "$GITHUB_SHA" --title "Development build" --notes-file "$notes"
fi

# Upload under new names so all four previous download links work until the switch.
gh release upload "$tag" "${assets[@]}"
git push origin "+$GITHUB_SHA:refs/tags/$tag"
gh release edit "$tag" --draft=false --prerelease --latest=false --target "$GITHUB_SHA" --title "$title" --notes-file "$notes"

# Remove only assets from earlier workflow attempts, including interrupted uploads.
while IFS= read -r asset; do
    if [[ -n $asset && $asset != "$prefix-"* ]]; then
        gh release delete-asset "$tag" "$asset" --yes
    fi
done <<< "$old_assets"
