#!/usr/bin/env bash
# Exercise select-base-image.sh against stub skopeo/gh binaries.
#
# Each case gets a tag listing, image labels, digests and compare results; the script must
# pick the newest build whose upstream commit is on the supported branch, ignore builds from
# any other stream, and fail rather than guess when the registry or the API cannot answer.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
script="${here}/select-base-image.sh"
branch="3scale-2.16-stable"
upstream="3scale/apicast"
repo="brew.example/apicast"
pinned="1.26.0-87"
pinned_digest="sha256:pinned"

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
mkdir -p "${tmp}/bin"

cat > "${tmp}/bin/skopeo" <<'STUB'
#!/usr/bin/env bash
set -u
ref=""
for a in "$@"; do
  case "$a" in docker://*) ref=${a#docker://} ;; esac
done
[ -n "${ref}" ] || { echo "stub skopeo: no docker:// argument" >&2; exit 1; }
tag=${ref##*:}
case " $* " in
  *" list-tags "*) cat "${CASE_DIR}/tags.json" ;;
  *" --config "*) cat "${CASE_DIR}/labels/${tag}.json" ;;
  *" --format "*) cat "${CASE_DIR}/digest/${tag}.txt" ;;
  *) echo "stub skopeo: unsupported invocation: $*" >&2; exit 1 ;;
esac
STUB

cat > "${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
set -u
path=""
for a in "$@"; do
  case "$a" in repos/*compare/*) path=$a ;; esac
done
[ -n "${path}" ] || { echo "stub gh: unsupported invocation: $*" >&2; exit 1; }
rest=${path##*compare/}
commit=${rest%%...*}
target=${rest#*...}
file="${CASE_DIR}/compare/${commit}@${target}.status"
if [ -f "${file}" ]; then
  cat "${file}"
else
  echo "gh: Not Found (HTTP 404)" >&2
  exit 1
fi
STUB
chmod +x "${tmp}/bin/skopeo" "${tmp}/bin/gh"

new_case() {
  mkdir -p "${tmp}/$1/labels" "${tmp}/$1/digest" "${tmp}/$1/compare"
}

tags() { printf '{"Tags":%s}\n' "$2" > "${tmp}/$1/tags.json"; }

label() { # case tag upstream_ref version [upstream_repo]
  printf '{"config":{"Labels":{"upstream_ref":"%s","upstream_repo":"%s","version":"%s"}}}\n' \
    "$3" "${5:-https://github.com/${upstream}}" "$4" > "${tmp}/$1/labels/$2.json"
}

label_without_ref() {
  printf '{"config":{"Labels":{"upstream_repo":"https://github.com/%s","version":"%s"}}}\n' \
    "${upstream}" "$3" > "${tmp}/$1/labels/$2.json"
}

on_branch() { printf '%s\n' "${4:-identical}" > "${tmp}/$1/compare/$3@${branch}.status"; }
digest() { printf 'sha256:%s\n' "$3" > "${tmp}/$1/digest/$2.txt"; }

failures=0
checked=0

fail() {
  failures=$((failures + 1))
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
}

run_case() { # name want_mode want_tag want_ignored want_ignored_versions
  local name=$1 want_mode=$2 want_tag=$3 want_ignored=$4 out="${tmp}/$1/out"
  local want_versions=${5:-}
  checked=$((checked + 1))
  : > "${out}"
  : > "${tmp}/${name}/summary"
  if ! CASE_DIR="${tmp}/${name}" GITHUB_STEP_SUMMARY="${tmp}/${name}/summary" \
      PATH="${tmp}/bin:${PATH}" \
      bash "${script}" --repo "${repo}" --pinned-tag "${pinned}" \
        --pinned-digest "${pinned_digest}" --branch "${branch}" \
        --upstream-repo "${upstream}" --output "${out}" \
        >"${tmp}/${name}/stdout" 2>"${tmp}/${name}/stderr"; then
    fail "${name}" "script exited non-zero: $(cat "${tmp}/${name}/stderr")"
    return 0
  fi
  grep -qx "mode=${want_mode}" "${out}" || fail "${name}" "mode: $(grep '^mode=' "${out}")"
  grep -qx "tag=${want_tag}" "${out}" || fail "${name}" "tag: $(grep '^tag=' "${out}")"
  grep -qx "ignored=${want_ignored}" "${out}" || fail "${name}" "ignored: $(grep '^ignored=' "${out}")"
  grep -qx "ignored_versions=${want_versions}" "${out}" \
    || fail "${name}" "ignored_versions: $(grep '^ignored_versions=' "${out}")"
}

run_failure() { # name expected_exit
  local name=$1 want=$2 code=0 out="${tmp}/$1/out"
  checked=$((checked + 1))
  : > "${out}"
  CASE_DIR="${tmp}/${name}" PATH="${tmp}/bin:${PATH}" \
    bash "${script}" --repo "${repo}" --pinned-tag "${pinned}" \
      --pinned-digest "${pinned_digest}" --branch "${branch}" \
      --upstream-repo "${upstream}" --output "${out}" \
      >"${tmp}/${name}/stdout" 2>"${tmp}/${name}/stderr" || code=$?
  [ "${code}" -eq "${want}" ] || fail "${name}" "exit ${code}, expected ${want}"
  [ ! -s "${out}" ] || fail "${name}" "wrote an output block on failure"
}

new_case up-to-date
tags up-to-date '["1.26.0-87"]'
digest up-to-date 1.26.0-87 pinned
run_case up-to-date none "" 0 ""

new_case stable-newer
tags stable-newer '["1.26.0-87","1.26.0-88"]'
digest stable-newer 1.26.0-87 pinned
digest stable-newer 1.26.0-88 stable88
label stable-newer 1.26.0-88 aaaa 1.26.0
on_branch stable-newer 1.26.0-88 aaaa
run_case stable-newer bump 1.26.0-88 0 ""

new_case alpha-above-stable
tags alpha-above-stable '["1.26.0-87","1.26.0-88","1.27.0-5"]'
digest alpha-above-stable 1.26.0-87 pinned
digest alpha-above-stable 1.26.0-88 stable88
label alpha-above-stable 1.27.0-5 bbbb 1.27.0
on_branch alpha-above-stable 1.27.0-5 bbbb diverged
label alpha-above-stable 1.26.0-88 aaaa 1.26.0
on_branch alpha-above-stable 1.26.0-88 aaaa
run_case alpha-above-stable bump 1.26.0-88 1 "1.27.0"

new_case alpha-only
tags alpha-only '["1.26.0-87","1.27.0-5","1.27.0-6"]'
digest alpha-only 1.26.0-87 pinned
label alpha-only 1.27.0-5 bbbb 1.27.0
on_branch alpha-only 1.27.0-5 bbbb diverged
label alpha-only 1.27.0-6 cccc 1.27.0
on_branch alpha-only 1.27.0-6 cccc diverged
run_case alpha-only none "" 2 "1.27.0"

new_case patch-line-newer
tags patch-line-newer '["1.26.0-87","1.26.1-2","1.27.0-5"]'
digest patch-line-newer 1.26.0-87 pinned
digest patch-line-newer 1.26.1-2 patch
label patch-line-newer 1.27.0-5 bbbb 1.27.0
on_branch patch-line-newer 1.27.0-5 bbbb diverged
label patch-line-newer 1.26.1-2 dddd 1.26.1
on_branch patch-line-newer 1.26.1-2 dddd
run_case patch-line-newer bump 1.26.1-2 1 "1.27.0"

new_case in-place-rebuild
tags in-place-rebuild '["1.26.0-87"]'
digest in-place-rebuild 1.26.0-87 rebuilt
label in-place-rebuild 1.26.0-87 eeee 1.26.0
on_branch in-place-rebuild 1.26.0-87 eeee
run_case in-place-rebuild rebuild 1.26.0-87 0 ""

new_case missing-label
tags missing-label '["1.26.0-87","1.26.0-88"]'
digest missing-label 1.26.0-87 pinned
label_without_ref missing-label 1.26.0-88 1.26.0
run_case missing-label none "" 1 "1.26.0"

new_case wrong-repo
tags wrong-repo '["1.26.0-87","1.26.0-88"]'
digest wrong-repo 1.26.0-87 pinned
label wrong-repo 1.26.0-88 aaaa 1.26.0 https://github.com/someone/apicast
on_branch wrong-repo 1.26.0-88 aaaa
run_case wrong-repo none "" 1 "1.26.0"

new_case ahead-state
tags ahead-state '["1.26.0-87","1.26.0-88"]'
digest ahead-state 1.26.0-87 pinned
digest ahead-state 1.26.0-88 stable88
label ahead-state 1.26.0-88 aaaa 1.26.0
on_branch ahead-state 1.26.0-88 aaaa ahead
run_case ahead-state bump 1.26.0-88 0 ""

new_case noise-tags
tags noise-tags '["1.26.0-87","sha256-abc.sbom","1.16-46","1.26.0-88"]'
digest noise-tags 1.26.0-87 pinned
digest noise-tags 1.26.0-88 stable88
label noise-tags 1.26.0-88 aaaa 1.26.0
on_branch noise-tags 1.26.0-88 aaaa
run_case noise-tags bump 1.26.0-88 0 ""

new_case compare-error
tags compare-error '["1.26.0-87","1.26.0-88"]'
digest compare-error 1.26.0-87 pinned
label compare-error 1.26.0-88 aaaa 1.26.0
run_failure compare-error 2

new_case no-release-tags
tags no-release-tags '["sha256-abc.sbom","1.16-46"]'
run_failure no-release-tags 2

new_case pinned-missing
tags pinned-missing '["1.26.0-88"]'
digest pinned-missing 1.26.0-88 stable88
run_failure pinned-missing 2

if [ "${failures}" -ne 0 ]; then
  printf '%s of %s cases failed\n' "${failures}" "${checked}" >&2
  exit 1
fi
printf 'all %s cases passed\n' "${checked}"
