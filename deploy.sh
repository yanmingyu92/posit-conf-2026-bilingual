#!/usr/bin/env bash
# Render the Quarto hub site and both book editions locally and publish the
# result to the `gh-pages` branch, which GitHub Pages serves.
#
# Why local: GitHub Actions is locked for billing on this account, so the
# "Render Quarto site and deploy to GitHub Pages" workflow cannot run.
# Deploys are run from a machine with Quarto installed instead.
#
# Usage:  ./deploy.sh            render and publish
#         ./deploy.sh --dry-run  render only; leaves the site in website/_site
#
# Requirements: quarto >= 1.4 on PATH (https://quarto.org/docs/download/),
# python3, git, and push access to origin. No R is needed: every R code
# block in the books is static (eval: false), so knitr is never invoked.
set -euo pipefail

cd "$(dirname "$0")"
ROOT=$(pwd)
DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

if ! command -v quarto >/dev/null 2>&1; then
  echo "error: quarto is not on PATH. Install it from https://quarto.org/docs/download/" >&2
  exit 1
fi
echo "Using quarto $(quarto --version)"

git fetch --quiet origin
SRC_REF=$(git rev-parse --short HEAD)
echo "Rendering working tree at $SRC_REF ($(git rev-parse --abbrev-ref HEAD))"

# 1. Companion-lab download ZIP and the structural checks the workflow ran.
python3 scripts/build_training_download.py
python3 scripts/qa_book_structure.py
python3 scripts/qa_book_english.py

# 2. Render, in the same order as the workflow.
rm -rf website/_site book/_book book-en/_book
quarto render website
quarto render book
quarto render book-en

# 3. Nest the books into the hub site: zh at /book/, en at /book/en/.
mkdir -p website/_site/book website/_site/book/en
cp -R book/_book/. website/_site/book/
cp -R book-en/_book/. website/_site/book/en/
touch website/_site/.nojekyll
find website/_site -name .DS_Store -delete

if [[ $DRY_RUN == 1 ]]; then
  echo "Dry run: site rendered to website/_site (not published)."
  exit 0
fi

# 4. Publish exactly website/_site as a single commit on an orphan gh-pages.
# The branch is force-updated, like `quarto publish gh-pages` does; history on
# gh-pages is not kept because the content is a build artifact of main.
trap 'git worktree remove --force "$ROOT/.deploy-worktree" >/dev/null 2>&1 || true' EXIT
# Detach so a leftover local gh-pages branch (from an earlier run) is reused
# rather than colliding with `checkout --orphan`.
git worktree add --quiet --detach "$ROOT/.deploy-worktree" origin/gh-pages
(
  cd "$ROOT/.deploy-worktree"
  git branch -D gh-pages >/dev/null 2>&1 || true
  git checkout --quiet --orphan gh-pages
  git rm -rqf .
  find . -mindepth 1 -maxdepth 1 -name .git -prune -o -exec rm -rf {} +
  cp -R "$ROOT/website/_site/." .
  git add -A
  git commit --quiet -m "Deploy Quarto site from $SRC_REF (local render, quarto $(quarto --version))

Rendered locally because GitHub Actions is locked for billing on this account.
- website/ at site root, book/ at /book/, book-en/ at /book/en/"
  git push --force origin gh-pages
  git log --oneline -1
)

cat <<EOF
Published. GitHub Pages (Deploy from a branch: gh-pages /) will pick it up:
  https://github.com/yanmingyu92/posit-conf-2026-bilingual/actions/workflows/pages/pages-build-deployment
  Site: https://yanmingyu92.github.io/posit-conf-2026-bilingual/
EOF
