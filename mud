#!/bin/sh
# Short piped installer for Mudroom (`mud`), served at https://suo.is/mud.
#
# Usage:
#   curl -fsSL https://suo.is/mud | sh
#   curl -fsSL https://suo.is/mud | sh -s -- --head
#
# Forwards all arguments to https://raw.githubusercontent.com/libimg/mudroom/main/install.sh
# (override with MUD_INSTALL_URL for hermetic tests; GITHUB_TOKEN/GH_TOKEN stays out of argv).

# Wrap the entire script so a truncated piped download never executes.
{
set -eu

MUD_DEFAULT_INSTALL_URL="https://raw.githubusercontent.com/libimg/mudroom/main/install.sh"
MUD_TMP=""

die() {
  printf '[mud-install] error: %s\n' "$*" >&2
  exit 1
}

cleanup() {
  if [ -n "${MUD_TMP}" ] && [ -d "${MUD_TMP}" ]; then
    rm -rf "${MUD_TMP}" 2>/dev/null || true
  fi
}

main() {
  custom_url="${MUD_INSTALL_URL:-}"
  url="${custom_url:-${MUD_DEFAULT_INSTALL_URL}}"
  tmp_base="${TMPDIR:-/tmp}"
  while [ "${tmp_base}" != "/" ] && [ "${tmp_base%/}" != "${tmp_base}" ]; do
    tmp_base="${tmp_base%/}"
  done
  if [ "${tmp_base}" = "/" ]; then
    tmp_tpl="/mud-install.XXXXXX"
  else
    tmp_tpl="${tmp_base}/mud-install.XXXXXX"
  fi

  trap cleanup EXIT
  trap 'cleanup; exit 129' HUP
  trap 'cleanup; exit 130' INT
  trap 'cleanup; exit 143' TERM
  MUD_TMP="$(umask 077 && mktemp -d "${tmp_tpl}")" \
    || die "failed to create temporary directory in ${tmp_base}"
  chmod 700 "${MUD_TMP}"

  script="${MUD_TMP}/install.sh"
  case "${url}" in
    file:///*)
      src="${url#file://}"
      [ -f "${src}" ] || die "installer not found at ${src}"
      cp -- "${src}" "${script}"
      ;;
    https://?*)
      tok=""
      if [ -z "${custom_url}" ]; then
        tok="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
      fi
      if [ -n "${tok}" ]; then
        case "${tok}" in
          *[!A-Za-z0-9._~+/=-]*)
            die "GITHUB_TOKEN/GH_TOKEN contains unexpected characters"
            ;;
        esac
      fi
      if command -v curl >/dev/null 2>&1; then
        if [ -n "${tok}" ]; then
          cfg="${MUD_TMP}/auth.cfg"
          (umask 077 && printf 'header = "Authorization: Bearer %s"\n' "${tok}" > "${cfg}")
          chmod 600 "${cfg}"
          if ! curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 \
            --config "${cfg}" -o "${script}" -- "${url}"; then
            rm -f "${cfg}"
            die "failed to fetch ${url}"
          fi
          rm -f "${cfg}"
        else
          curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 \
            -o "${script}" -- "${url}" \
            || die "failed to fetch ${url}"
        fi
      elif [ -z "${tok}" ] && command -v wget >/dev/null 2>&1; then
        if wget --help 2>&1 | grep -Fq -- '--https-only'; then
          wget -q --https-only -O "${script}" -- "${url}" \
            || die "failed to fetch ${url}"
        else
          wget -q -O "${script}" -- "${url}" \
            || die "failed to fetch ${url}"
        fi
      elif [ -n "${tok}" ]; then
        die "curl is required to fetch ${url} when GITHUB_TOKEN or GH_TOKEN is set"
      else
        die "curl or wget is required to fetch ${url}"
      fi
      ;;
    *)
      die "unsupported MUD_INSTALL_URL '${url}' (expected https:// or file:///)"
      ;;
  esac

  if [ ! -s "${script}" ] || ! tail -n 3 "${script}" | grep -Fq 'main "$@"' || ! sh -n "${script}" 2>/dev/null; then
    die "fetched installer from ${url} was empty or incomplete"
  fi

  rc=0
  sh "${script}" "$@" || rc=$?
  exit "${rc}"
}

main "$@"
}
