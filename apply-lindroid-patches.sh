#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOP="$(cd "${SCRIPT_DIR}/.." && pwd)"
PATCH_ROOT="${SCRIPT_DIR}"

if [ ! -d "${PATCH_ROOT}" ]; then
  echo "ERROR: ${PATCH_ROOT} not found." >&2
  exit 1
fi

mapfile -t PATCH_FILES < <(find "${PATCH_ROOT}" -type f -name '*.patch' | sort)
TOTAL="${#PATCH_FILES[@]}"
APPLIED=0
SKIPPED=0

for PFILE in "${PATCH_FILES[@]}"; do
  REL="${PFILE#${PATCH_ROOT}/}"
  PROJ_DIR="$(dirname "${REL}")"
  PNAME="$(basename "${REL}")"
  TARGET="${TOP}/${PROJ_DIR}"

  if [ ! -d "${TARGET}/.git" ] && [ ! -f "${TARGET}/.git" ]; then
    echo "[ERROR] Missing git worktree: ${PROJ_DIR}" >&2
    exit 1
  fi

  if [ -d "$(git -C "${TARGET}" rev-parse --git-path rebase-apply)" ]; then
    echo "[PAUSED] Existing git-am in progress in ${PROJ_DIR}." >&2
    echo "         Resolve conflicts, run: git -C ${PROJ_DIR} am --continue" >&2
    echo "         Then re-run: ./apply-lindroid-patches.sh" >&2
    exit 1
  fi

  SUBJ="$(grep -m1 '^Subject: ' "${PFILE}" | sed -E 's/^Subject: (\[PATCH[^]]*\] )?//')"
  if git -C "${TARGET}" apply --check -R "${PFILE}" >/dev/null 2>&1 || \
     { [ -n "${SUBJ}" ] && git -C "${TARGET}" log -n 40 --format='%s' | grep -Fqx "${SUBJ}"; }; then
    printf "[SKIP]    %-42s %s (already applied)\n" "${PROJ_DIR}" "${PNAME}"
    SKIPPED=$((SKIPPED + 1))
    continue
  fi

  if git -C "${TARGET}" am --3way "${PFILE}" >/dev/null 2>&1; then
    printf "[APPLIED] %-42s %s\n" "${PROJ_DIR}" "${PNAME}"
    APPLIED=$((APPLIED + 1))
  else
    echo "" >&2
    echo "============================================================" >&2
    echo "[CONFLICT] Failed in: ${PROJ_DIR}" >&2
    echo "           Patch:     patches/${REL}" >&2
    echo "           Subject:   ${SUBJ}" >&2
    echo "------------------------------------------------------------" >&2
    echo "1. Inspect conflicts:  git -C ${PROJ_DIR} status" >&2
    echo "2. View patch diff:    git -C ${PROJ_DIR} am --show-current-patch=diff" >&2
    echo "3. Fix files, then:    git -C ${PROJ_DIR} add -A && git -C ${PROJ_DIR} am --continue" >&2
    echo "   (or skip/abort):    git -C ${PROJ_DIR} am --skip  |  git -C ${PROJ_DIR} am --abort" >&2
    echo "4. Resume script:      ./apply-lindroid-patches.sh" >&2
    echo "============================================================" >&2
    exit 1
  fi
done

echo ""
echo "Done: ${APPLIED} applied, ${SKIPPED} already applied (${TOTAL} total)."
