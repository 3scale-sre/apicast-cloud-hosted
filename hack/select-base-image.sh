#!/usr/bin/env bash
# Select the APIcast productized build the derived images should be built from.
#
# Productized builds are tagged <version>-<build> and carry an `upstream_ref` label with the
# upstream commit they were built from. The version line (1.26) corresponds to one upstream
# branch (3scale-2.16-stable) by engineering convention, so it is only used to order the
# search: a build is accepted only when its `upstream_ref` is contained in the supported
# branch and its `upstream_repo` names the expected repository. Builds from any other stream
# are reported and skipped — they never become a pull request.
#
# The selected build is the newest one that passes, preferring tags on the pinned version
# line (where a rebuild of the same stream lands), then an in-place rebuild of the pinned
# tag, then other version lines newest first.
#
# Prints key=value lines (see --output) and a human-readable log on stderr.
# Exit codes: 0 = selected or nothing to do; 1 = usage/configuration; 2 = registry or GitHub
# failure (the caller must not guess a result).
set -euo pipefail

usage() {
  cat <<'EOF'
usage: select-base-image.sh --repo <brew repo> --pinned-tag <tag> --pinned-digest <digest>
                            --branch <stable branch> [--upstream-repo <owner/name>]
                            [--authfile <path>] [--output <path>]
EOF
}

log() { printf '%s\n' "$*" >&2; }

repo=""
pinned_tag=""
pinned_digest=""
branch=""
upstream="3scale/apicast"
authfile=""
output=""

while [ $# -gt 0 ]; do
  case "$1" in
    --repo) repo=${2:?--repo needs a value}; shift 2 ;;
    --pinned-tag) pinned_tag=${2:?--pinned-tag needs a value}; shift 2 ;;
    --pinned-digest) pinned_digest=${2:?--pinned-digest needs a value}; shift 2 ;;
    --branch) branch=${2:?--branch needs a value}; shift 2 ;;
    --upstream-repo) upstream=${2:?--upstream-repo needs a value}; shift 2 ;;
    --authfile) authfile=${2:?--authfile needs a value}; shift 2 ;;
    --output) output=${2:?--output needs a value}; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) log "unknown argument: $1"; usage >&2; exit 1 ;;
  esac
done

[ -n "${repo}" ] || { log "error: --repo is required"; exit 1; }
[ -n "${pinned_tag}" ] || { log "error: --pinned-tag is required"; exit 1; }
[ -n "${pinned_digest}" ] || { log "error: --pinned-digest is required"; exit 1; }
[ -n "${branch}" ] || { log "error: --branch is required"; exit 1; }
[ -n "${upstream}" ] || { log "error: --upstream-repo is required"; exit 1; }

auth_args=()
if [ -n "${authfile}" ]; then
  [ -f "${authfile}" ] || { log "error: authfile ${authfile} does not exist"; exit 1; }
  auth_args=(--authfile "${authfile}")
fi

summary() {
  [ -n "${GITHUB_STEP_SUMMARY:-}" ] || return 0
  printf '%s\n' "$*" >> "${GITHUB_STEP_SUMMARY}"
}

# Emit the result block: to --output when given, stdout otherwise.
emit() {
  local out
  out=$(printf 'mode=%s\ntag=%s\ndigest=%s\nupstream_ref=%s\nbranch_state=%s\nversion=%s\nignored=%s\nignored_versions=%s\nreason=%s\n' \
    "${mode}" "${selected}" "${selected_digest}" "${selected_ref}" "${selected_state}" \
    "${selected_version}" "${ignored}" "${ignored_versions}" "${reason}")
  if [ -n "${output}" ]; then
    printf '%s\n' "${out}" >> "${output}"
  else
    printf '%s\n' "${out}"
  fi
}

# Read the labels of one tag. Sets PROBE_REF, PROBE_VERSION, PROBE_STATE, PROBE_VERDICT.
# Returns 0 when the build belongs to the supported branch, 1 otherwise. Exits 2 when the
# answer cannot be determined.
probe() {
  local tag=$1 config repov st
  PROBE_REF=""
  PROBE_VERSION=""
  PROBE_STATE=""
  PROBE_VERDICT=""

  if ! config=$(skopeo inspect "${auth_args[@]}" --config "docker://${repo}:${tag}"); then
    log "error: cannot read the image config of ${repo}:${tag}"
    exit 2
  fi
  PROBE_REF=$(printf '%s' "${config}" | jq -r '.config.Labels.upstream_ref // empty')
  repov=$(printf '%s' "${config}" | jq -r '.config.Labels.upstream_repo // empty')
  PROBE_VERSION=$(printf '%s' "${config}" | jq -r '.config.Labels.version // empty')
  repov=${repov%.git}

  if [ -z "${PROBE_REF}" ]; then
    PROBE_VERDICT="no upstream_ref label"
    return 1
  fi
  if [ "${repov}" != "https://github.com/${upstream}" ]; then
    PROBE_VERDICT="upstream_repo is '${repov:-unset}', expected https://github.com/${upstream}"
    return 1
  fi
  if ! st=$(gh api "repos/${upstream}/compare/${PROBE_REF}...${branch}" --jq .status); then
    log "error: cannot compare ${PROBE_REF} with ${branch}"
    exit 2
  fi
  PROBE_STATE=${st}
  case "${st}" in
    identical|ahead) return 0 ;;
    *) PROBE_VERDICT="not on ${branch} (${st})"; return 1 ;;
  esac
}

tag_digest() {
  local digest
  if ! digest=$(skopeo inspect "${auth_args[@]}" --format '{{.Digest}}' "docker://${repo}:$1"); then
    log "error: cannot read the digest of ${repo}:$1"
    exit 2
  fi
  printf '%s\n' "${digest}"
}

if ! listing=$(skopeo list-tags "${auth_args[@]}" "docker://${repo}"); then
  log "error: cannot list the tags of ${repo}"
  exit 2
fi
if ! all_tags=$(printf '%s' "${listing}" | jq -r '.Tags[]'); then
  log "error: cannot read .Tags from the tag listing of ${repo}"
  exit 2
fi
tags=$(printf '%s\n' "${all_tags}" | grep -E '^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$' | sort -V || true)
if [ -z "${tags}" ]; then
  log "error: ${repo} has no <version>-<build> tags"
  exit 2
fi
if ! printf '%s\n' "${tags}" | grep -qxF "${pinned_tag}"; then
  log "error: the pinned tag ${pinned_tag} is not in ${repo}"
  exit 2
fi

remote_pinned_digest=$(tag_digest "${pinned_tag}")
rebuild=0
if [ "${remote_pinned_digest}" != "${pinned_digest}" ]; then
  rebuild=1
  log "the pinned tag ${pinned_tag} was rebuilt in place: ${pinned_digest} -> ${remote_pinned_digest}"
fi

# Every build strictly above the pinned tag, newest first. The walk is not bounded by
# version line: a line can legitimately carry a patch bump (1.20.0 and 1.20.1 both exist)
# and the newest build on the supported branch must win regardless of which line it is in.
above=$(printf '%s\n' "${tags}" | awk -v p="${pinned_tag}" 'found { print } $0 == p { found = 1 }')
candidates=$(printf '%s\n' "${above}" | sort -Vr || true)

ignored=0
ignored_versions_raw=""
selected=""
selected_ref=""
selected_state=""
selected_version=""
selected_digest=""
mode="none"
reason=""

record_ignored() {
  ignored=$((ignored + 1))
  ignored_versions_raw="${ignored_versions_raw} ${1%-*}"
  log "ignored $1: $2"
  summary "| \`$1\` | $2 |"
}

summary "### Base image selection"
summary ""
summary "| tag | verdict |"
summary "| --- | --- |"

for tag in ${candidates}; do
  if probe "${tag}"; then
    selected=${tag}
    selected_ref=${PROBE_REF}
    selected_state=${PROBE_STATE}
    selected_version=${PROBE_VERSION}
    break
  fi
  record_ignored "${tag}" "${PROBE_VERDICT}"
done

if [ -z "${selected}" ] && [ "${rebuild}" = 1 ]; then
  if probe "${pinned_tag}"; then
    selected=${pinned_tag}
    selected_ref=${PROBE_REF}
    selected_state=${PROBE_STATE}
    selected_version=${PROBE_VERSION}
  else
    record_ignored "${pinned_tag}" "${PROBE_VERDICT}"
  fi
fi

if [ -n "${ignored_versions_raw}" ]; then
  # shellcheck disable=SC2086  # deliberate word splitting of the collected versions
  ignored_versions=$(printf '%s\n' ${ignored_versions_raw} | sort -uV | paste -sd, -)
else
  ignored_versions=""
fi

if [ -n "${selected}" ]; then
  if [ "${selected}" = "${pinned_tag}" ]; then
    mode="rebuild"
  else
    mode="bump"
  fi
  selected_digest=$(tag_digest "${selected}")
  reason="selected ${selected} (${selected_ref} on ${branch}, ${selected_state})"
  log "${reason}"
  summary ""
  summary "**selected \`${selected}\`** — \`${selected_ref}\` on \`${branch}\` (${selected_state})"
else
  if [ -n "${ignored_versions}" ]; then
    reason="no newer build is on ${branch}; ignored ${ignored} build(s) from ${ignored_versions}"
  else
    reason="the pinned build ${pinned_tag} is current"
  fi
  log "${reason}"
  summary ""
  summary "**nothing to do** — ${reason}"
fi

emit
