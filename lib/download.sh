# shellcheck shell=bash
# download URL FILE -- curl, retried until the network behaves.
#
# curl --retry covers timeouts and 5xx, but not a refused or a reset connection,
# and either one used to end a build.  --retry-all-errors would do it; EL8's curl
# (7.61) does not have it.  An HTTP error (22) is an answer, so it is final.
download () {
  local url="$1" out="$2" try rc
  for try in 1 2 3 4 5; do
    rc=0
    curl -fsSL --retry 3 -o "${out}" "${url}" || rc=$?
    case "${rc}" in 0|22) return "${rc}" ;; esac
    [ "${try}" -eq 5 ] && break
    echo "download: curl exit ${rc}, attempt ${try} of 5: ${url}" >&2
    sleep "$(( 2 ** try ))"
  done
  return "${rc}"
}
