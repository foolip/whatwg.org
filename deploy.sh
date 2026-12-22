#!/bin/bash
set -e

header() {
    echo -e "\\x1b[1m$1\\x1b[0m"
}

header "Importing content from whatwg/sg and making it suitable for whatwg.org"
git clone --depth=1 https://github.com/whatwg/sg sg
./convert_policy.py
./convert_sg_db.py
rm -rf sg
echo ""

header "Creating snapshot logos"
for LOGO in resources.whatwg.org/logo*.svg; do
    BASENAME=$(basename "$LOGO" .svg)
    sed s/#3c790a/#666/g < "$LOGO" > "resources.whatwg.org/$BASENAME-snapshot.svg"
done
echo ""

header "Copying browser logos"
copy_logo() {
    declare source_file="node_modules/@browser-logos/$1"
    declare target_file="resources.whatwg.org/browser-logos/$2"

    echo "  $source_file => $target_file"
    cp "$source_file" "$target_file"
}
copy_logo "android-webview/android-webview_32x32.png" "android-webview.png"
copy_logo "chrome/chrome.svg" "chrome.svg"
copy_logo "edge/edge.svg" "edge.svg"
copy_logo "edge_12-18/edge_12-18.svg" "edge_legacy.svg"
copy_logo "firefox/firefox_32x32.png" "firefox.png"
copy_logo "internet-explorer-tile_10-11/internet-explorer-tile_10-11.svg" "ie-mobile.svg"
copy_logo "internet-explorer_9-11/internet-explorer_9-11_32x32.png" "ie.png"
copy_logo "opera-mini/opera-mini_32x32.png" "opera-mini.png"
copy_logo "opera/opera.svg" "opera.svg"
copy_logo "safari-ios/safari-ios.svg" "safari-ios.svg"
copy_logo "safari/safari_32x32.png" "safari.png"
copy_logo "samsung-internet/samsung-internet.svg" "samsung.svg"
copy_logo "uc/uc_32x32.png" "uc.png"
echo ""

# Run the HTML checker only when building on CI
if [[ "$GITHUB_ACTIONS" == "true" ]]; then
    header "Running the HTML checker..."

    # Check most of the extensionless files in whatwg.org/, plus targets explicitly listed.
    readarray -d '' TARGETS < <(find whatwg.org -maxdepth 1 -type f ! -name "*.*" ! -name "status-2008-12" -print0)
    TARGETS+=(whatwg.org/news whatwg.org/validator whatwg.org/index.html idea.whatwg.org/index.html spec.whatwg.org/index.html)

    curl --retry 2 --fail --remote-name --location https://github.com/validator/validator/releases/download/latest/vnu.linux.zip
    unzip -qq vnu.linux.zip
    # shellcheck disable=SC1111
    FILTER_PATTERN=".*Illegal character in fragment: “#” is not allowed.*"
    ./vnu-runtime-image/bin/vnu --Werror --filterpattern "$FILTER_PATTERN" "${TARGETS[@]}"
    echo ""
fi

# This ensures that only changes to the main branch get deployed.
# (The repository_dispatch event is always for the main branch.)
if [[ ("$GITHUB_EVENT_NAME" == "push" && "$GITHUB_REF" == "refs/heads/main") ||
      "$GITHUB_EVENT_NAME" == "repository_dispatch" ]]; then
    header "Synchronizing content with whatwg.org et al"
    eval "$(ssh-agent -s)"
    echo "$SERVER_DEPLOY_KEY" | ssh-add -
    mkdir -p ~/.ssh/ && echo "$SERVER $SERVER_PUBLIC_KEY" > ~/.ssh/known_hosts
    rsync --verbose --archive --chmod=D755,F644 --compress --delete \
          ./whatwg.org ./*.whatwg.org "deploy@$SERVER:/var/www/"
    echo ""

    # Also upload to the Cloudflare R2 bucket, if the workflow can get
    # credentials for it (permissions: id-token: write). See
    # https://github.com/whatwg/misc-server/issues/107.
    # shellcheck source=resources.whatwg.org/build/r2-credentials.sh
    source resources.whatwg.org/build/r2-credentials.sh
    # The directories are the hostnames, and the credentials only cover these.
    SITES=(whatwg.org *.whatwg.org)
    if r2_credentials "${SITES[@]}"; then
        header "Uploading to R2"
        for SITE in "${SITES[@]}"; do
            # Like the rsync above, with --delete. The excludes are a safeguard:
            # commit snapshots and review drafts are write-once in R2, so
            # deleting any would fail.
            aws s3 sync --delete "$SITE/" "s3://whatwg-sites/$SITE/" \
                --exclude "commit-snapshots/*" --exclude "review-drafts/*"
        done
    else
        header "Skipping R2 upload (no id-token permission)"
    fi
else
    header "Skipping deploy"
fi
