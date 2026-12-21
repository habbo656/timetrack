#!/bin/bash
# Post the review on the pull request and output the verdict: pass or changes.
# Env: GH_TOKEN, GH_REPO, PR, RESULT
set -euo pipefail
jq -e '.criteria and .findings' <<<"$RESULT" >/dev/null
ci=$(head -1 .factory/ci.txt)

# The factory must not change its own rules; that needs the maintainer.
protected=$(git diff --name-only origin/main...HEAD -- .github docs/agents)
if [ -n "$protected" ]; then
  RESULT=$(jq --arg files "$protected" '.findings += [{axis: "standards", blocking: true,
    location: ($files | gsub("\n"; ", ")), problem: "The factory may not change its own workflows or rules. Revert these files."}]' <<<"$RESULT")
fi

if [ "$ci" = success ] && jq -e '(.criteria | length) > 0 and all(.criteria[]; .status != "not-met")
    and all(.findings[]; .blocking | not)' <<<"$RESULT" >/dev/null; then
  verdict=pass
else
  verdict=changes
fi

{
  echo "<!-- factory-review -->"
  echo "## Factory review: $verdict"
  echo
  echo "Commit $(git rev-parse HEAD), CI: $ci"
  jq -r '
    def mark: {"met": "✅", "not-met": "❌", "needs-human": "👀 check by hand:"}[.];
    def axis($name; $title): "\n### \($title)\n",
      ([.findings[] | select(.axis == $name)] | if length == 0 then "No findings."
       else sort_by(.blocking | not)[] | "- **\(if .blocking then "Blocking" else "Note" end)** \(.location): \(.problem)" end);
    "\n### Acceptance criteria\n",
    (.criteria[] | "- \(.status | mark) \(.text)\n  \(.evidence)"),
    axis("spec"; "Spec"), axis("standards"; "Standards"), axis("correctness"; "Correctness")' <<<"$RESULT"
  if [ "$ci" != success ]; then
    printf '\n<details><summary>CI log</summary>\n\n~~~text\n'
    tail -n +2 .factory/ci.txt
    printf '~~~\n\n</details>\n'
  fi
} > .factory/comment.md
gh pr comment "$PR" --body-file .factory/comment.md
echo "verdict=$verdict" >> "$GITHUB_OUTPUT"
