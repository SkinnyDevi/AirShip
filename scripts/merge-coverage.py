#!/usr/bin/env python3
"""Merge Rust LCOV, iOS Swift LCOV/LLVM JSON, and Android JaCoCo XML into unified coverage outputs."""

from __future__ import annotations

import argparse
import html
import json
import re
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path

EXCLUDED_PATH_PARTS = (
    "/CoreBridge/Generated/",
    "/CoreBridge/Native/",
    "/src/ios/Tests/",
    "/src/ios/.build/",
    "/core/bindings/generated/",
    "/src/android/corebridge/generated/",
    "/uniffi/",
    "/src/test/",
    "/src/androidTest/",
    "/target/",
    "/build/",
)

EXCLUDED_BASENAMES = {
    "R.java",
    "BuildConfig.java",
}

PACKAGE_RE = re.compile(r"^\s*package\s+([A-Za-z0-9_.]+)", re.MULTILINE)


@dataclass
class FileCoverage:
    rel_path: str
    stack: str
    module: str
    lines: dict[int, int] = field(default_factory=dict)
    functions_found: int = 0
    functions_hit: int = 0
    branches_found: int = 0
    branches_hit: int = 0

    @property
    def lines_found(self) -> int:
        return len(self.lines)

    @property
    def lines_hit(self) -> int:
        return sum(1 for hits in self.lines.values() if hits > 0)

    @property
    def pct(self) -> float:
        if self.lines_found == 0:
            return 0.0
        return (self.lines_hit / self.lines_found) * 100.0

    def merge_from(self, other: "FileCoverage") -> None:
        for line_no, hits in other.lines.items():
            prev = self.lines.get(line_no, 0)
            self.lines[line_no] = max(prev, hits)
        self.functions_found = max(self.functions_found, other.functions_found)
        self.functions_hit = max(self.functions_hit, other.functions_hit)
        self.branches_found = max(self.branches_found, other.branches_found)
        self.branches_hit = max(self.branches_hit, other.branches_hit)


def normalize_repo_path(raw_path: str, repo_root: Path) -> str | None:
    """Convert an arbitrary absolute or relative source path into a clean repo-relative POSIX path."""
    cleaned = raw_path.strip().replace("\\", "/")
    if not cleaned:
        return None

    candidate = Path(cleaned)
    if candidate.is_absolute():
        try:
            rel = candidate.resolve().relative_to(repo_root.resolve()).as_posix()
        except ValueError:
            # Fall back to substring match in case of symlinks or build-root remapping
            root_str = str(repo_root.resolve()).replace("\\", "/").rstrip("/") + "/"
            if root_str in cleaned:
                rel = cleaned.split(root_str, 1)[1]
            else:
                for marker in ("src/core/", "src/ios/", "src/android/"):
                    idx = cleaned.find(marker)
                    if idx != -1:
                        rel = cleaned[idx:]
                        break
                else:
                    return None
    else:
        rel = cleaned.lstrip("./")

    if not rel.startswith(("src/core/", "src/ios/", "src/android/")):
        return None

    padded = f"/{rel}"
    if any(part in padded for part in EXCLUDED_PATH_PARTS):
        return None
    if rel.startswith("src/core/") and "/tests/" in padded:
        return None
    if Path(rel).name in EXCLUDED_BASENAMES:
        return None

    return rel


def classify_path(rel_path: str) -> tuple[str, str]:
    """Return (stack_name, module_name) for a normalized repo-relative path."""
    parts = rel_path.split("/")
    if rel_path.startswith("src/core/"):
        sub = parts[2] if len(parts) > 2 else "core"
        return "Rust Core", f"core/{sub}"

    if rel_path.startswith("src/ios/"):
        top = parts[2] if len(parts) > 2 else "ios"
        if top == "Features" and len(parts) > 3:
            return "iOS (Swift)", f"ios/Feature{parts[3]}"
        return "iOS (Swift)", f"ios/{top}"

    if rel_path.startswith("src/android/"):
        top = parts[2] if len(parts) > 2 else "android"
        if top in ("core", "feature") and len(parts) > 3:
            return "Android (Kotlin)", f"android/{top}/{parts[3]}"
        return "Android (Kotlin)", f"android/{top}"

    return "Other", "other"


def add_record(records: dict[str, FileCoverage], entry: FileCoverage) -> None:
    existing = records.get(entry.rel_path)
    if existing is None:
        records[entry.rel_path] = entry
    else:
        existing.merge_from(entry)


def parse_lcov(path: Path, repo_root: Path, records: dict[str, FileCoverage]) -> None:
    if not path.is_file():
        return

    current_rel: str | None = None
    current_lines: dict[int, int] = {}
    fnf = fnh = brf = brh = 0

    def flush() -> None:
        nonlocal current_rel, current_lines, fnf, fnh, brf, brh
        if current_rel and current_lines:
            stack, module = classify_path(current_rel)
            add_record(
                records,
                FileCoverage(
                    rel_path=current_rel,
                    stack=stack,
                    module=module,
                    lines=current_lines,
                    functions_found=fnf,
                    functions_hit=fnh,
                    branches_found=brf,
                    branches_hit=brh,
                ),
            )
        current_rel = None
        current_lines = {}
        fnf = fnh = brf = brh = 0

    for raw_line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw_line.strip()
        if not line:
            continue
        if line.startswith("SF:"):
            flush()
            current_rel = normalize_repo_path(line[3:], repo_root)
        elif line.startswith("DA:") and current_rel is not None:
            payload = line[3:].split(",", 2)
            if len(payload) >= 2:
                try:
                    ln = int(payload[0])
                    hits = int(payload[1])
                except ValueError:
                    continue
                current_lines[ln] = max(current_lines.get(ln, 0), hits)
        elif line.startswith("FNF:"):
            fnf = _safe_int(line[4:])
        elif line.startswith("FNH:"):
            fnh = _safe_int(line[4:])
        elif line.startswith("BRF:"):
            brf = _safe_int(line[4:])
        elif line.startswith("BRH:"):
            brh = _safe_int(line[4:])
        elif line == "end_of_record":
            flush()

    flush()


def parse_llvm_json(path: Path, repo_root: Path, records: dict[str, FileCoverage]) -> None:
    """Fallback parser for Swift `codecov/*.json` (`llvm-cov export` JSON format)."""
    if not path.is_file():
        return

    data = json.loads(path.read_text(encoding="utf-8"))
    for datum in data.get("data", []):
        for file_obj in datum.get("files", []):
            rel = normalize_repo_path(file_obj.get("filename", ""), repo_root)
            if not rel:
                continue
            segments = file_obj.get("segments", [])
            line_hits: dict[int, int] = {}
            # Segments format: [line, col, count, hasCount, isRegionEntry, (isGapRegion)]
            # Reconstruct executable lines using region entries and active counts.
            active_count = 0
            has_active = False
            prev_line = 1
            for seg in segments:
                if len(seg) < 5:
                    continue
                seg_line, _col, count, has_count, _is_entry = seg[:5]
                is_gap = seg[5] if len(seg) > 5 else False
                if has_active and not is_gap:
                    for ln in range(prev_line, seg_line):
                        line_hits[ln] = max(line_hits.get(ln, 0), active_count)
                if has_count and not is_gap:
                    line_hits[seg_line] = max(line_hits.get(seg_line, 0), int(count))
                    active_count = int(count)
                    has_active = True
                else:
                    has_active = False
                    active_count = 0
                prev_line = seg_line

            if line_hits:
                stack, module = classify_path(rel)
                summary = file_obj.get("summary", {})
                fn_sum = summary.get("functions", {})
                br_sum = summary.get("branches", {})
                add_record(
                    records,
                    FileCoverage(
                        rel_path=rel,
                        stack=stack,
                        module=module,
                        lines=line_hits,
                        functions_found=int(fn_sum.get("count", 0)),
                        functions_hit=int(fn_sum.get("covered", 0)),
                        branches_found=int(br_sum.get("count", 0)),
                        branches_hit=int(br_sum.get("covered", 0)),
                    ),
                )


def index_android_sources(repo_root: Path) -> tuple[dict[tuple[str, str], str], dict[str, list[str]]]:
    """Index Kotlin and Java source files under src/android/ by (package, filename)."""
    android_root = repo_root / "src" / "android"
    by_pkg_name: dict[tuple[str, str], str] = {}
    by_name: dict[str, list[str]] = {}

    if not android_root.is_dir():
        return by_pkg_name, by_name

    for ext in ("*.kt", "*.java"):
        for src_file in android_root.rglob(ext):
            rel = src_file.relative_to(repo_root).as_posix()
            padded = f"/{rel}"
            if any(part in padded for part in EXCLUDED_PATH_PARTS):
                continue
            if src_file.name in EXCLUDED_BASENAMES:
                continue

            pkg = ""
            try:
                head = src_file.read_text(encoding="utf-8", errors="replace")[:2048]
                match = PACKAGE_RE.search(head)
                if match:
                    pkg = match.group(1)
            except OSError:
                pass

            by_pkg_name[(pkg, src_file.name)] = rel
            by_name.setdefault(src_file.name, []).append(rel)

    return by_pkg_name, by_name


def parse_jacoco_xml(path: Path, repo_root: Path, records: dict[str, FileCoverage]) -> None:
    if not path.is_file():
        return

    by_pkg_name, by_name = index_android_sources(repo_root)
    tree = ET.parse(path)
    root = tree.getroot()

    for pkg_elem in root.findall(".//package"):
        pkg_name = pkg_elem.get("name", "").replace("/", ".")
        if pkg_name.startswith("uniffi.") or pkg_name == "uniffi":
            continue

        for sf_elem in pkg_elem.findall("sourcefile"):
            sf_name = sf_elem.get("name", "")
            if not sf_name or sf_name in EXCLUDED_BASENAMES:
                continue

            rel = by_pkg_name.get((pkg_name, sf_name))
            if rel is None:
                candidates = by_name.get(sf_name, [])
                if len(candidates) == 1:
                    rel = candidates[0]
            if rel is None:
                continue

            line_hits: dict[int, int] = {}
            brf = 0
            brh = 0
            for line_elem in sf_elem.findall("line"):
                nr = _safe_int(line_elem.get("nr", "0"))
                ci = _safe_int(line_elem.get("ci", "0"))
                cb = _safe_int(line_elem.get("cb", "0"))
                mb = _safe_int(line_elem.get("mb", "0"))
                if nr <= 0:
                    continue
                line_hits[nr] = 1 if ci > 0 else 0
                brf += cb + mb
                brh += cb

            if not line_hits:
                continue

            fnf = fnh = 0
            for counter in sf_elem.findall("counter"):
                if counter.get("type") == "METHOD":
                    missed = _safe_int(counter.get("missed", "0"))
                    covered = _safe_int(counter.get("covered", "0"))
                    fnf = missed + covered
                    fnh = covered

            stack, module = classify_path(rel)
            add_record(
                records,
                FileCoverage(
                    rel_path=rel,
                    stack=stack,
                    module=module,
                    lines=line_hits,
                    functions_found=fnf,
                    functions_hit=fnh,
                    branches_found=brf,
                    branches_hit=brh,
                ),
            )


def _safe_int(val: str) -> int:
    try:
        return int(val)
    except (TypeError, ValueError):
        return 0


def aggregate(items: list[FileCoverage], key_fn) -> list[dict]:
    buckets: dict[str, dict] = {}
    for fc in items:
        key = key_fn(fc)
        b = buckets.setdefault(
            key,
            {"name": key, "files": 0, "lh": 0, "lf": 0, "bh": 0, "bf": 0},
        )
        b["files"] += 1
        b["lh"] += fc.lines_hit
        b["lf"] += fc.lines_found
        b["bh"] += fc.branches_hit
        b["bf"] += fc.branches_found
    for b in buckets.values():
        b["pct"] = (b["lh"] / b["lf"] * 100.0) if b["lf"] else 0.0
    return list(buckets.values())


def write_unified_lcov(out_path: Path, items: list[FileCoverage]) -> None:
    out_lines: list[str] = []
    for fc in sorted(items, key=lambda x: x.rel_path):
        out_lines.append("TN:")
        out_lines.append(f"SF:{fc.rel_path}")
        if fc.functions_found:
            out_lines.append(f"FNF:{fc.functions_found}")
            out_lines.append(f"FNH:{fc.functions_hit}")
        for ln in sorted(fc.lines):
            out_lines.append(f"DA:{ln},{fc.lines[ln]}")
        out_lines.append(f"LF:{fc.lines_found}")
        out_lines.append(f"LH:{fc.lines_hit}")
        if fc.branches_found:
            out_lines.append(f"BRF:{fc.branches_found}")
            out_lines.append(f"BRH:{fc.branches_hit}")
        out_lines.append("end_of_record")
    out_path.write_text("\n".join(out_lines) + ("\n" if out_lines else ""), encoding="utf-8")


def write_summary_md(
    out_path: Path,
    items: list[FileCoverage],
    stack_rows: list[dict],
    module_rows: list[dict],
    generated_at: str,
) -> None:
    total_lh = sum(fc.lines_hit for fc in items)
    total_lf = sum(fc.lines_found for fc in items)
    total_pct = (total_lh / total_lf * 100.0) if total_lf else 0.0

    lines = [
        "# AirShip Unified Code Coverage Summary",
        "",
        f"Generated: `{generated_at}`",
        "",
        f"**Overall Line Coverage:** `{total_pct:.2f}%` ({total_lh:,} / {total_lf:,} lines across {len(items)} files)",
        "",
        "## Coverage by Stack",
        "",
        "| Stack | Files | Lines Covered | Total Lines | Coverage |",
        "| --- | ---: | ---: | ---: | ---: |",
    ]
    for row in stack_rows:
        lines.append(
            f"| {row['name']} | {row['files']} | {row['lh']:,} | {row['lf']:,} | {row['pct']:.2f}% |"
        )
    lines.append(
        f"| **Total** | **{len(items)}** | **{total_lh:,}** | **{total_lf:,}** | **{total_pct:.2f}%** |"
    )

    lines.extend(
        [
            "",
            "## Coverage by Module",
            "",
            "| Module | Files | Lines Covered | Total Lines | Coverage |",
            "| --- | ---: | ---: | ---: | ---: |",
        ]
    )
    for row in sorted(module_rows, key=lambda r: r["name"]):
        lines.append(
            f"| `{row['name']}` | {row['files']} | {row['lh']:,} | {row['lf']:,} | {row['pct']:.2f}% |"
        )

    lowest = sorted(
        (fc for fc in items if fc.lines_found >= 10),
        key=lambda fc: (fc.pct, -fc.lines_found),
    )[:20]
    if lowest:
        lines.extend(
            [
                "",
                "## Lowest-Covered Files (≥ 10 executable lines)",
                "",
                "| File | Stack | Lines Covered | Total Lines | Coverage |",
                "| --- | --- | ---: | ---: | ---: |",
            ]
        )
        for fc in lowest:
            lines.append(
                f"| `{fc.rel_path}` | {fc.stack} | {fc.lines_hit:,} | {fc.lines_found:,} | {fc.pct:.2f}% |"
            )

    out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def badge_class(pct: float) -> str:
    if pct >= 80.0:
        return "good"
    if pct >= 60.0:
        return "warn"
    return "low"


def write_html_dashboard(
    out_path: Path,
    items: list[FileCoverage],
    stack_rows: list[dict],
    module_rows: list[dict],
    generated_at: str,
) -> None:
    total_lh = sum(fc.lines_hit for fc in items)
    total_lf = sum(fc.lines_found for fc in items)
    total_pct = (total_lh / total_lf * 100.0) if total_lf else 0.0

    stack_map = {r["name"]: r for r in stack_rows}
    ordered_stacks = ["Rust Core", "iOS (Swift)", "Android (Kotlin)"]

    cards_html = [
        f"""
        <div class="card card-total">
          <div class="card-label">Overall Line Coverage</div>
          <div class="card-value {badge_class(total_pct)}">{total_pct:.2f}%</div>
          <div class="card-sub">{total_lh:,} / {total_lf:,} lines · {len(items)} files</div>
          <div class="bar"><div class="bar-fill {badge_class(total_pct)}" style="width:{min(total_pct, 100):.1f}%"></div></div>
        </div>
        """
    ]
    for stack_name in ordered_stacks:
        r = stack_map.get(stack_name)
        if r is None:
            cards_html.append(
                f"""
                <div class="card card-muted">
                  <div class="card-label">{html.escape(stack_name)}</div>
                  <div class="card-value">—</div>
                  <div class="card-sub">Not included in this run</div>
                  <div class="bar"><div class="bar-fill" style="width:0%"></div></div>
                </div>
                """
            )
        else:
            p = r["pct"]
            cards_html.append(
                f"""
                <div class="card">
                  <div class="card-label">{html.escape(stack_name)}</div>
                  <div class="card-value {badge_class(p)}">{p:.2f}%</div>
                  <div class="card-sub">{r['lh']:,} / {r['lf']:,} lines · {r['files']} files</div>
                  <div class="bar"><div class="bar-fill {badge_class(p)}" style="width:{min(p, 100):.1f}%"></div></div>
                </div>
                """
            )

    module_trs = []
    for r in sorted(module_rows, key=lambda x: x["name"]):
        p = r["pct"]
        module_trs.append(
            f"""
            <tr>
              <td><code>{html.escape(r['name'])}</code></td>
              <td class="num">{r['files']}</td>
              <td class="num">{r['lh']:,} / {r['lf']:,}</td>
              <td>
                <div class="pct-cell">
                  <div class="mini-bar"><div class="bar-fill {badge_class(p)}" style="width:{min(p, 100):.1f}%"></div></div>
                  <span class="pct {badge_class(p)}">{p:.2f}%</span>
                </div>
              </td>
            </tr>
            """
        )

    files_json = json.dumps(
        [
            {
                "path": fc.rel_path,
                "stack": fc.stack,
                "module": fc.module,
                "lh": fc.lines_hit,
                "lf": fc.lines_found,
                "pct": round(fc.pct, 2),
            }
            for fc in sorted(items, key=lambda x: x.rel_path)
        ]
    )

    page = f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>AirShip Unified Code Coverage</title>
  <style>
    :root {{
      --bg: #f6f8fa;
      --surface: #ffffff;
      --border: #d0d7de;
      --text: #1f2328;
      --muted: #656d76;
      --good: #1a7f37;
      --warn: #9a6700;
      --low: #cf222e;
      --accent: #0969da;
      --bar-bg: #eaeef2;
    }}
    @media (prefers-color-scheme: dark) {{
      :root {{
        --bg: #0d1117;
        --surface: #161b22;
        --border: #30363d;
        --text: #e6edf3;
        --muted: #8b949e;
        --good: #3fb950;
        --warn: #d29922;
        --low: #f85149;
        --accent: #58a6ff;
        --bar-bg: #21262d;
      }}
    }}
    * {{ box-sizing: border-box; }}
    body {{
      margin: 0;
      padding: 28px 24px 60px;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.5;
    }}
    .container {{ max-width: 1200px; margin: 0 auto; }}
    header {{
      display: flex;
      flex-wrap: wrap;
      justify-content: space-between;
      align-items: baseline;
      gap: 12px;
      margin-bottom: 20px;
    }}
    h1 {{ margin: 0; font-size: 1.6rem; }}
    .meta {{ color: var(--muted); font-size: 0.9rem; }}
    .cards {{
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(220px, 1fr));
      gap: 14px;
      margin-bottom: 28px;
    }}
    .card {{
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 16px;
    }}
    .card-muted {{ opacity: 0.65; }}
    .card-label {{ font-size: 0.85rem; color: var(--muted); font-weight: 600; }}
    .card-value {{ font-size: 1.85rem; font-weight: 700; margin: 4px 0; }}
    .card-sub {{ font-size: 0.82rem; color: var(--muted); margin-bottom: 10px; }}
    .bar {{ height: 7px; background: var(--bar-bg); border-radius: 999px; overflow: hidden; }}
    .mini-bar {{ width: 90px; height: 6px; background: var(--bar-bg); border-radius: 999px; overflow: hidden; display: inline-block; }}
    .bar-fill {{ height: 100%; border-radius: 999px; }}
    .bar-fill.good {{ background: var(--good); }}
    .bar-fill.warn {{ background: var(--warn); }}
    .bar-fill.low {{ background: var(--low); }}
    .good {{ color: var(--good); }}
    .warn {{ color: var(--warn); }}
    .low {{ color: var(--low); }}
    section {{
      background: var(--surface);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 18px;
      margin-bottom: 22px;
    }}
    h2 {{ margin: 0 0 14px; font-size: 1.15rem; }}
    .controls {{
      display: flex;
      flex-wrap: wrap;
      gap: 10px;
      align-items: center;
      margin-bottom: 14px;
    }}
    .btn-group {{ display: flex; flex-wrap: wrap; gap: 6px; }}
    button.filter-btn {{
      border: 1px solid var(--border);
      background: var(--bg);
      color: var(--text);
      padding: 6px 12px;
      border-radius: 6px;
      cursor: pointer;
      font-size: 0.85rem;
      font-weight: 500;
    }}
    button.filter-btn.active {{
      background: var(--accent);
      border-color: var(--accent);
      color: #ffffff;
    }}
    input.search {{
      margin-left: auto;
      min-width: 240px;
      padding: 7px 10px;
      border-radius: 6px;
      border: 1px solid var(--border);
      background: var(--bg);
      color: var(--text);
      font-size: 0.9rem;
    }}
    table {{ width: 100%; border-collapse: collapse; font-size: 0.9rem; }}
    th, td {{
      text-align: left;
      padding: 8px 10px;
      border-bottom: 1px solid var(--border);
    }}
    th {{ color: var(--muted); font-weight: 600; font-size: 0.82rem; user-select: none; }}
    th.sortable {{ cursor: pointer; }}
    th.sortable:hover {{ color: var(--accent); }}
    td.num, th.num {{ text-align: right; font-variant-numeric: tabular-nums; }}
    code {{ font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.84rem; }}
    .pct-cell {{ display: flex; align-items: center; justify-content: flex-end; gap: 10px; }}
    .pct {{ min-width: 58px; text-align: right; font-weight: 600; font-variant-numeric: tabular-nums; }}
  </style>
</head>
<body>
  <div class="container">
    <header>
      <h1>AirShip Unified Code Coverage</h1>
      <div class="meta">Generated {html.escape(generated_at)}</div>
    </header>

    <div class="cards">
      {''.join(cards_html)}
    </div>

    <section>
      <h2>Modules</h2>
      <table>
        <thead>
          <tr>
            <th>Module</th>
            <th class="num">Files</th>
            <th class="num">Lines</th>
            <th class="num">Coverage</th>
          </tr>
        </thead>
        <tbody>
          {''.join(module_trs)}
        </tbody>
      </table>
    </section>

    <section>
      <h2>Files (<span id="file-count">{len(items)}</span>)</h2>
      <div class="controls">
        <div class="btn-group" id="stack-filters">
          <button class="filter-btn active" data-stack="All">All</button>
          <button class="filter-btn" data-stack="Rust Core">Rust Core</button>
          <button class="filter-btn" data-stack="iOS (Swift)">iOS (Swift)</button>
          <button class="filter-btn" data-stack="Android (Kotlin)">Android (Kotlin)</button>
        </div>
        <input id="file-search" class="search" type="search" placeholder="Filter by path or module...">
      </div>
      <table>
        <thead>
          <tr>
            <th class="sortable" data-sort="path">File</th>
            <th class="sortable" data-sort="stack">Stack</th>
            <th class="sortable" data-sort="module">Module</th>
            <th class="sortable num" data-sort="lf">Lines</th>
            <th class="sortable num" data-sort="pct">Coverage</th>
          </tr>
        </thead>
        <tbody id="files-body"></tbody>
      </table>
    </section>
  </div>

  <script>
    const FILES = {files_json};
    let activeStack = "All";
    let query = "";
    let sortKey = "pct";
    let sortAsc = true;

    const tbody = document.getElementById("files-body");
    const countEl = document.getElementById("file-count");
    const searchEl = document.getElementById("file-search");

    function badge(pct) {{
      if (pct >= 80) return "good";
      if (pct >= 60) return "warn";
      return "low";
    }}

    function escapeHtml(s) {{
      return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }}

    function render() {{
      const q = query.trim().toLowerCase();
      const filtered = FILES.filter(f => {{
        if (activeStack !== "All" && f.stack !== activeStack) return false;
        if (q && !f.path.toLowerCase().includes(q) && !f.module.toLowerCase().includes(q)) return false;
        return true;
      }});
      filtered.sort((a, b) => {{
        const va = a[sortKey];
        const vb = b[sortKey];
        const cmp = typeof va === "number" ? va - vb : String(va).localeCompare(String(vb));
        return sortAsc ? cmp : -cmp;
      }});
      countEl.textContent = String(filtered.length);
      tbody.innerHTML = filtered.map(f => {{
        const cls = badge(f.pct);
        const w = Math.min(f.pct, 100).toFixed(1);
        return `<tr>
          <td><code>${{escapeHtml(f.path)}}</code></td>
          <td>${{escapeHtml(f.stack)}}</td>
          <td><code>${{escapeHtml(f.module)}}</code></td>
          <td class="num">${{f.lh.toLocaleString()}} / ${{f.lf.toLocaleString()}}</td>
          <td>
            <div class="pct-cell">
              <div class="mini-bar"><div class="bar-fill ${{cls}}" style="width:${{w}}%"></div></div>
              <span class="pct ${{cls}}">${{f.pct.toFixed(2)}}%</span>
            </div>
          </td>
        </tr>`;
      }}).join("");
    }}

    document.querySelectorAll("#stack-filters .filter-btn").forEach(btn => {{
      btn.addEventListener("click", () => {{
        document.querySelectorAll("#stack-filters .filter-btn").forEach(b => b.classList.remove("active"));
        btn.classList.add("active");
        activeStack = btn.dataset.stack;
        render();
      }});
    }});

    searchEl.addEventListener("input", e => {{
      query = e.target.value;
      render();
    }});

    document.querySelectorAll("th.sortable").forEach(th => {{
      th.addEventListener("click", () => {{
        const key = th.dataset.sort;
        if (sortKey === key) sortAsc = !sortAsc;
        else {{ sortKey = key; sortAsc = key === "path" || key === "stack" || key === "module" || key === "pct"; }}
        render();
      }});
    }});

    render();
  </script>
</body>
</html>
"""
    out_path.write_text(page, encoding="utf-8")


def print_cli_summary(
    items: list[FileCoverage],
    stack_rows: list[dict],
    out_dir: Path,
) -> None:
    total_lh = sum(fc.lines_hit for fc in items)
    total_lf = sum(fc.lines_found for fc in items)
    total_pct = (total_lh / total_lf * 100.0) if total_lf else 0.0

    print("")
    print("=== AirShip Unified Code Coverage ===")
    header = f"{'Stack':<20} {'Files':>7} {'Covered':>10} {'Total':>10} {'Coverage':>10}"
    print(header)
    print("-" * len(header))
    for row in stack_rows:
        print(
            f"{row['name']:<20} {row['files']:>7} {row['lh']:>10,} {row['lf']:>10,} {row['pct']:>9.2f}%"
        )
    print("-" * len(header))
    print(
        f"{'Total':<20} {len(items):>7} {total_lh:>10,} {total_lf:>10,} {total_pct:>9.2f}%"
    )
    print("")
    print(f"HTML Dashboard : {out_dir / 'index.html'}")
    print(f"Markdown       : {out_dir / 'summary.md'}")
    print(f"Unified LCOV   : {out_dir / 'lcov.info'}")


def main() -> int:
    parser = argparse.ArgumentParser(description="Merge AirShip coverage reports into a unified view.")
    parser.add_argument("--repo-root", required=True, type=Path)
    parser.add_argument("--out-dir", required=True, type=Path)
    parser.add_argument("--rust-lcov", type=Path, default=None)
    parser.add_argument("--ios-lcov", type=Path, default=None)
    parser.add_argument("--ios-json", type=Path, default=None)
    parser.add_argument("--android-jacoco", type=Path, default=None)
    args = parser.parse_args()

    repo_root = args.repo_root.resolve()
    out_dir = args.out_dir.resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    records: dict[str, FileCoverage] = {}
    if args.rust_lcov:
        parse_lcov(args.rust_lcov, repo_root, records)
    if args.ios_lcov:
        parse_lcov(args.ios_lcov, repo_root, records)
    if args.ios_json:
        parse_llvm_json(args.ios_json, repo_root, records)
    if args.android_jacoco:
        parse_jacoco_xml(args.android_jacoco, repo_root, records)

    items = list(records.values())
    if not items:
        print("Error: no coverage records were parsed from the provided inputs.", file=sys.stderr)
        return 1

    stack_order = {"Rust Core": 0, "iOS (Swift)": 1, "Android (Kotlin)": 2}
    stack_rows = sorted(
        aggregate(items, lambda fc: fc.stack),
        key=lambda r: stack_order.get(r["name"], 99),
    )
    module_rows = aggregate(items, lambda fc: fc.module)
    generated_at = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC")

    write_unified_lcov(out_dir / "lcov.info", items)
    write_summary_md(out_dir / "summary.md", items, stack_rows, module_rows, generated_at)
    write_html_dashboard(out_dir / "index.html", items, stack_rows, module_rows, generated_at)
    print_cli_summary(items, stack_rows, out_dir)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
