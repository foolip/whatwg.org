#!/bin/bash
# This script is maintained at
# https://github.com/whatwg/whatwg.org/tree/main/resources.whatwg.org/build.
#
# Sourced by deploy scripts running in GitHub Actions. r2_credentials exchanges
# the job's OIDC token for short-lived credentials to upload to the
# whatwg-sites R2 bucket, and exports them as the AWS_* variables the aws CLI
# reads. There are no stored secrets: the exchange
# (https://github.com/whatwg/misc-server/tree/main/cloudflare/credentials) only
# gives credentials to .github/workflows/build.yml on the main branch of a
# whatwg repository, and they can only write that repository's hostnames:
# <name>.spec.whatwg.org for whatwg/<name>, and for whatwg/whatwg.org the
# whatwg.org hosts given as arguments (r2_credentials whatwg.org n.whatwg.org).
#
# The job needs `permissions: id-token: write`. Without it, r2_credentials
# returns 1 without printing an error, so callers can skip the upload; any
# other failure is an error.

# Moves to https://sts.whatwg.org/ once the whatwg.org zone is on Cloudflare.
R2_CREDENTIALS_URL=${R2_CREDENTIALS_URL:-https://sts.whatwg.workers.dev/}
# Must match AUDIENCE in the exchange's wrangler.jsonc.
R2_AUDIENCE=whatwg-sites

r2_credentials() {
    if [[ -z "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ]]; then
        return 1
    fi
    local OIDC_TOKEN CREDENTIALS
    OIDC_TOKEN=$(curl --silent --show-error --fail \
        --header "Authorization: Bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" \
        "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=$R2_AUDIENCE" | jq --raw-output .value) || true
    if [[ -z "$OIDC_TOKEN" || "$OIDC_TOKEN" == "null" ]]; then
        echo "Couldn't get an OIDC token from GitHub Actions" >&2
        exit 1
    fi
    echo "::add-mask::$OIDC_TOKEN"
    local BODY=""
    if [[ $# -gt 0 ]]; then
        BODY=$(jq --null-input --compact-output '{hosts: $ARGS.positional}' --args "$@")
    fi
    CREDENTIALS=$(curl --silent --show-error --fail-with-body --request POST \
        --header "Authorization: Bearer $OIDC_TOKEN" --header "Content-Type: application/json" \
        --data "$BODY" "$R2_CREDENTIALS_URL") || {
        echo "Couldn't get R2 credentials: $CREDENTIALS" >&2
        exit 1
    }
    AWS_ACCESS_KEY_ID=$(jq --raw-output .accessKeyId <<<"$CREDENTIALS")
    AWS_SECRET_ACCESS_KEY=$(jq --raw-output .secretAccessKey <<<"$CREDENTIALS")
    AWS_SESSION_TOKEN=$(jq --raw-output .sessionToken <<<"$CREDENTIALS")
    AWS_ENDPOINT_URL=$(jq --raw-output .endpoint <<<"$CREDENTIALS")
    echo "::add-mask::$AWS_SECRET_ACCESS_KEY"
    echo "::add-mask::$AWS_SESSION_TOKEN"
    export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_ENDPOINT_URL
    echo "Got R2 credentials for: $(jq --raw-output '.prefixes | join(" ")' <<<"$CREDENTIALS")"
}
