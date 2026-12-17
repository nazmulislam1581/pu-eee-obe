#!/usr/bin/env bash
# বিল্ড করা ফাইলগুলো একটি ব্রাঞ্চে কমিট করে, আগের কমিটের উপর (fast-forward)।
# ব্যবহার: publish-branch.sh <branch> <build-dir> <message>
set -euo pipefail
branch="$1"; src="$(cd "$2" && pwd)"; msg="$3"
wt="/tmp/publish-$branch"
git config user.name >/dev/null || git config user.name "ci-bot"
git config user.email >/dev/null || git config user.email "ci-bot@users.noreply.github.com"
rm -rf "$wt"
if git fetch -q --depth=1 origin "$branch:refs/remotes/origin/$branch" 2>/dev/null; then
  git worktree add -q -B "$branch-tmp" "$wt" "origin/$branch"
else
  git worktree add -q --orphan -b "$branch-tmp" "$wt"
fi
find "$wt" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
cp -a "$src/." "$wt/"
cd "$wt"
git add -A
if git diff --cached --quiet; then
  echo "no changes for $branch"
  exit 0
fi
git commit -q -m "$msg"
git push origin "HEAD:$branch"
