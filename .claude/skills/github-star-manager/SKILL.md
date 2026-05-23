---
name: github-star-manager
description: Use when the user wants to manage, categorize, review, or analyze their GitHub starred repositories. Triggers on "stars", "starred repos", "organize stars", "clean up stars", "star review", "github stars".
---

# GitHub Star Manager

Manage your GitHub stars through `gh` CLI — categorize, review, discover, and maintain a curated collection.

**Prerequisite:** `gh` CLI must be authenticated (`gh auth login`).

## Core Commands

### Fetch Stars

```bash
# List all starred repos (paginated)
gh api user/starred --paginate -q '.[] | [.full_name, .description, .language, .stargazers_count, .pushed_at, .html_url] | @tsv'

# Fetch with topics
gh api user/starred --paginate -q '.[] | [.full_name, (.topics // [] | join(",")), .language, .stargazers_count, .pushed_at] | @tsv'

# Get repo details for analysis
gh api repos/{owner}/{repo} -q '{name: .full_name, stars: .stargazers_count, language: .language, license: .license.spdx_id, updated: .pushed_at, archived: .archived, fork: .fork, description: .description, topics: .topics}'
```

### Star / Unstar

```bash
gh api -X PUT user/starred/{owner}/{repo}
gh api -X DELETE user/starred/{owner}/{repo}
```

## Workflows

### 1. Categorize Stars

Generate a categorized index of all starred repos.

**Steps:**

1. Fetch all stars with metadata:
   ```bash
   gh api user/starred --paginate -q '.[] | [.full_name, .description // "N/A", .language // "N/A", .stargazers_count, .topics // [] | join(",")] | @tsv'
   ```

2. Analyze repos and assign categories based on:
   - `language` — primary programming language
   - `topics` — repo's own topic tags
   - `description` — keyword extraction
   - Fallback: ask user for ambiguous repos

3. Write to `github-stars.md` using this structure:

```markdown
# GitHub Stars

> Last updated: {date} | Total: {count} repos

## {Category 1}
| Repo | Description | Language | Stars |
|------|-------------|----------|-------|
| [owner/repo](url) | desc | lang | count |

## {Category 2}
...
```

**Default categories (adapt based on actual repos):**
- AI & LLM
- CLI & Dev Tools
- Data & Analytics
- Finance & Trading
- Infrastructure & DevOps
- Languages & Frameworks
- Learning & Resources
- Mobile & Desktop Apps
- Security
- Web & Frontend
- Miscellaneous

### 2. Review Stars

Audit starred repos for relevance and maintenance status.

**Steps:**

1. Fetch stars with activity data:
   ```bash
   gh api user/starred --paginate -q '.[] | [.full_name, .pushed_at, .stargazers_count, .archived, .open_issues_count, (.license.spdx_id // "None")] | @tsv'
   ```

2. Flag repos for review based on:
   - **Stale** — no push in 12+ months (configurable)
   - **Archived** — repo is archived
   - **Low activity** — open issues piling up with no recent commits
   - **Deprecated** — description mentions "deprecated", "no longer maintained"

3. For each flagged repo, check recent activity:
   ```bash
   gh api repos/{owner}/{repo}/commits?per_page=1 -q '.[0].commit.author.date'
   gh api repos/{owner}/{repo}/releases?per_page=1 -q '.[0].tag_name'
   ```

4. Generate review report:

```markdown
# Star Review Report

> Generated: {date}

## Review Needed ({count})

### [owner/repo](url)
- **Last push:** {date}
- **Status:** Stale / Archived / Low activity
- **Recommendation:** Keep / Unstar / Investigate
- **Reason:** ...

## Still Active ({count})
(List of repos confirmed active — just note the count)
```

5. Ask user to confirm unstar actions before executing.

### 3. Analyze Stars

Extract insights and patterns from starred repos.

**Steps:**

1. Fetch full metadata for all stars.

2. Generate analysis report:

```markdown
# Star Analysis

## Overview
- Total repos: {count}
- Languages: {top languages with counts}
- Top starred: {repos with most stars}

## Language Distribution
| Language | Count | % |
|----------|-------|---|
| ... | ... | ... |

## Topic Cloud
Most frequent topics across starred repos

## Star Trends
- Newest stars (sorted by when you starred them)
- Most popular repos you've starred
- Repos with growing momentum (high recent star velocity)

## Gaps
Language or topic areas with few stars — potential areas to explore
```

## Data Storage

All outputs go to `github-stars.md` in the project root (or user-specified path). The file serves as both documentation and a cache — check its "Last updated" timestamp before re-fetching from GitHub API.

For incremental updates, compare against the existing file rather than regenerating from scratch.

## Common Mistakes

- **Hitting rate limits** — use `--paginate` sparingly for large star lists; cache results in the markdown file
- **Unstarring without confirmation** — always show the review list and ask before bulk unstarring
- **Over-categorizing** — stick to 6-12 categories; repos can appear in multiple categories if genuinely cross-cutting
- **Ignoring the user's intent** — if they say "quick check", don't generate a full report; if they say "deep clean", be thorough
