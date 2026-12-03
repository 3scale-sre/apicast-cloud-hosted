#!/usr/bin/env bash
# Exit 0 when the tag is already published, 1 when the registry has no such manifest, and
# 2 when the answer could not be determined.
#
# This guards image-tag immutability: a false "absent" would overwrite a published tag, so
# anything other than a clean 200/404 fails the call instead of guessing. The registry API
# is used rather than `docker manifest inspect` because it separates "absent" from "cannot
# check" by status code instead of by parsing a vendor-specific error string. The standard
# token challenge is honoured because registries (quay included) reject plain basic auth on
# the manifest endpoint.
#
# Usage: image-published.sh <registry>/<repository>:<tag>
# Credentials (needed for a private repository): REGISTRY_USER, REGISTRY_PASSWORD.
set -uo pipefail

ref="${1:?usage: image-published.sh <registry>/<repository>:<tag>}"
host="${ref%%/*}"
rest="${ref#*/}"
tag="${rest##*:}"
repository="${rest%:*}"

# Both manifest lists and single-image manifests answer 200; without the Accept header some
# registries reject the request with 406.
accept='application/vnd.oci.image.index.v1+json'
accept+=',application/vnd.docker.distribution.manifest.list.v2+json'
accept+=',application/vnd.oci.image.manifest.v1+json'
accept+=',application/vnd.docker.distribution.manifest.v2+json'

headers=(-H "Accept: ${accept}")
url="https://${host}/v2/${repository}/manifests/${tag}"
headers_file=$(mktemp)
trap 'rm -f "${headers_file}"' EXIT

fetch() {
  curl -sS --max-time 20 -o /dev/null -D "${headers_file}" -w '%{http_code}' \
    "${headers[@]}" "${url}"
}

if ! code=$(fetch); then
  printf 'registry %s did not answer for %s\n' "${host}" "${ref}" >&2
  exit 2
fi

if [ "${code}" = "401" ]; then
  # Standard distribution token flow: the 401 carries realm/service, the token endpoint
  # trades the pull credentials (if any) for a scoped bearer token.
  challenge=$(tr -d '\r' < "${headers_file}" | grep -i '^www-authenticate:')
  realm=$(printf '%s' "${challenge}" | sed -nE 's/.*realm="([^"]+)".*/\1/p')
  service=$(printf '%s' "${challenge}" | sed -nE 's/.*service="([^"]+)".*/\1/p')
  if [ -z "${realm}" ]; then
    printf 'registry %s challenged without a realm for %s\n' "${host}" "${ref}" >&2
    exit 2
  fi
  token_args=(-sS --max-time 20)
  if [ -n "${REGISTRY_USER:-}" ] && [ -n "${REGISTRY_PASSWORD:-}" ]; then
    token_args+=(-u "${REGISTRY_USER}:${REGISTRY_PASSWORD}")
  fi
  if ! token_json=$(curl "${token_args[@]}" \
      "${realm}?service=${service}&scope=repository:${repository}:pull"); then
    printf 'registry %s token endpoint did not answer for %s\n' "${host}" "${ref}" >&2
    exit 2
  fi
  token=$(printf '%s' "${token_json}" | sed -nE 's/.*"(token|access_token)"[[:space:]]*:[[:space:]]*"([^"]+)".*/\2/p' | head -1)
  if [ -z "${token}" ]; then
    printf 'registry %s did not issue a pull token for %s; check the credentials\n' \
      "${host}" "${ref}" >&2
    exit 2
  fi
  headers+=(-H "Authorization: Bearer ${token}")
  if ! code=$(fetch); then
    printf 'registry %s did not answer for %s after authentication\n' "${host}" "${ref}" >&2
    exit 2
  fi
fi

case "${code}" in
  200) exit 0 ;;
  404) exit 1 ;;
  *)
    printf 'registry %s answered HTTP %s for %s; refusing to guess\n' "${host}" "${code}" "${ref}" >&2
    exit 2
    ;;
esac
