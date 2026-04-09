#!/usr/bin/env python3
"""
统一校验 template/ref.bib 中条目是否能在 Crossref 等公开索引中对应到记录。

用法（仓库根目录）:
  python tools/verify_ref_bib.py
  python tools/verify_ref_bib.py --bib template/ref.bib

说明:
  - 条目中若有 doi = {...}，则请求 https://api.crossref.org/works/{doi}，status 为 ok 即视为 DOI 有效。
  - 若无 DOI，则用标题 + 年份查询 Crossref（对英文题录效果较好）；中文期刊可能无命中或误命中，脚本会标为「需人工」。
  - 含 howpublished = \\url{https://...} 的网页类条目，仅做可选 HTTP HEAD（--check-url），不保证「学术文献存在」。

不新增第三方依赖，仅使用 urllib + json + re。
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from typing import Any

USER_AGENT = "szu-thesis-ref-check/1.0 (mailto:local; educational use)"


@dataclass
class BibEntry:
    key: str
    typ: str
    raw: str
    title: str | None
    year: str | None
    doi: str | None
    url: str | None


def _brace_value_after(block: str, start_idx: int) -> tuple[str | None, int]:
    """从 start_idx 指向的 '{' 起读取一层大括号内容（支持嵌套）。"""
    if start_idx >= len(block) or block[start_idx] != "{":
        return None, start_idx
    depth = 0
    i = start_idx
    while i < len(block):
        c = block[i]
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return block[start_idx + 1 : i], i + 1
        i += 1
    return None, start_idx


def _clean_bib_braces(s: str) -> str:
    """去掉 {Nested} 形式的 BibTeX 保护括号，保留内部文本。"""
    if not s:
        return ""
    out: list[str] = []
    depth = 0
    buf: list[str] = []
    for ch in s:
        if ch == "{":
            if depth == 0:
                pass
            else:
                buf.append(ch)
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                out.append(_clean_bib_braces("".join(buf)))
                buf = []
            elif depth > 0:
                buf.append(ch)
        else:
            if depth == 0:
                out.append(ch)
            else:
                buf.append(ch)
    return "".join(out).replace("--", "-").strip()


def _extract_field(block: str, field: str) -> str | None:
    pat = re.compile(rf"^\s*{re.escape(field)}\s*=", re.MULTILINE | re.IGNORECASE)
    m = pat.search(block)
    if not m:
        return None
    i = m.end()
    while i < len(block) and block[i] in " \t\n":
        i += 1
    if i >= len(block):
        return None
    if block[i] == "{":
        inner, _ = _brace_value_after(block, i)
        if inner is None:
            return None
        return _clean_bib_braces(inner)
    # 少见: title = "..."
    if block[i] == '"':
        end = block.find('"', i + 1)
        if end == -1:
            return None
        return block[i + 1 : end].strip()
    return None


def parse_bib(path: str) -> list[BibEntry]:
    text = open(path, encoding="utf-8").read()
    # 去掉纯注释行（简单处理）
    lines = []
    for line in text.splitlines():
        if line.strip().startswith("%"):
            continue
        lines.append(line)
    text = "\n".join(lines)

    entries: list[BibEntry] = []
    for m in re.finditer(
        r"@(\w+)\s*\{\s*([^,\s]+)\s*,", text, re.MULTILINE
    ):
        typ, key = m.group(1), m.group(2)
        start = m.end()
        depth = 1
        j = start
        while j < len(text) and depth > 0:
            if text[j] == "{":
                depth += 1
            elif text[j] == "}":
                depth -= 1
            j += 1
        body = text[start : j - 1]
        title = _extract_field(body, "title")
        year = _extract_field(body, "year")
        doi = _extract_field(body, "doi")
        if doi:
            doi = doi.strip()
        url_m = re.search(r"\\url\{([^}]+)\}", body)
        url = url_m.group(1).strip() if url_m else None
        entries.append(
            BibEntry(
                key=key,
                typ=typ,
                raw=body,
                title=title,
                year=year,
                doi=doi,
                url=url,
            )
        )
    return entries


def http_get_json(url: str, timeout: float = 25.0, retries: int = 2) -> tuple[int, Any]:
    """GET JSON；仅对网络类异常重试。"""
    last_err = ""
    for attempt in range(retries + 1):
        req = urllib.request.Request(
            url,
            headers={"User-Agent": USER_AGENT, "Accept": "application/json"},
        )
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                body = resp.read().decode("utf-8", errors="replace")
                return resp.status, json.loads(body)
        except urllib.error.HTTPError as e:
            try:
                body = e.read().decode("utf-8", errors="replace")
                return e.code, json.loads(body) if body.strip().startswith("{") else {"_raw": body}
            except json.JSONDecodeError:
                return e.code, {"_error": str(e)}
        except Exception as e:
            last_err = str(e)
            if attempt < retries:
                time.sleep(0.8 * (attempt + 1))
                continue
            return -1, {"_error": last_err}
    return -1, {"_error": last_err or "unknown"}


def head_url_ok(url: str, timeout: float = 15.0) -> bool:
    if not url.startswith("http"):
        return False
    req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return 200 <= resp.status < 400
    except Exception:
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                return 200 <= resp.status < 400
        except Exception:
            return False


def year_from_crossref_item(item: dict[str, Any]) -> int | None:
    for key in ("published-print", "published-online", "issued", "created"):
        block = item.get(key)
        if not block:
            continue
        dp = block.get("date-parts")
        if dp and dp[0] and dp[0][0]:
            try:
                return int(dp[0][0])
            except (TypeError, ValueError):
                continue
    return None


def title_from_item(item: dict[str, Any]) -> str:
    t = item.get("title")
    if isinstance(t, list) and t:
        return str(t[0])
    return ""


def verify_doi(doi: str) -> tuple[bool, str]:
    doi = doi.strip()
    enc = urllib.parse.quote(doi, safe="")
    url = f"https://api.crossref.org/works/{enc}"
    code, data = http_get_json(url)
    if code != 200:
        return False, f"HTTP {code}"
    status = data.get("status")
    if status != "ok":
        return False, f"Crossref status={status!r}"
    msg = data.get("message") or {}
    t = title_from_item(msg)
    y = year_from_crossref_item(msg)
    return True, f"OK — {t[:80]}{'…' if len(t) > 80 else ''} ({y})"


def verify_by_title_year(title: str, year: str | None) -> tuple[str, str]:
    """返回 (等级, 说明)。等级: ok / weak / manual"""
    if not title:
        return "manual", "无 title，无法检索"
    q = f"{title}"
    if year and year.isdigit():
        q = f"{title} {year}"
    params = urllib.parse.urlencode(
        {"query.bibliographic": q, "rows": "5"}
    )
    url = f"https://api.crossref.org/works?{params}"
    code, data = http_get_json(url)
    if code != 200:
        return "manual", f"Crossref 查询失败 HTTP {code}"
    items = (data.get("message") or {}).get("items") or []
    if not items:
        return "manual", "Crossref 无命中（题目可能不在库中或为中文刊）"

    top = items[0]
    score = float(top.get("score") or 0)
    cr_title = title_from_item(top).lower()
    lo = re.sub(r"[^\w\s]", " ", title.lower())
    short = " ".join(lo.split())[:40]
    matched = short and short in cr_title
    y_top = year_from_crossref_item(top)
    y_ok = year and year.isdigit() and y_top == int(year)

    if score >= 80 and (y_ok or not year):
        return "ok", f"高置信命中 — {title_from_item(top)[:70]}… (score≈{score:.0f})"
    if score >= 35 and (y_ok or matched):
        return "weak", f"可能命中 — {title_from_item(top)[:70]}… (score≈{score:.0f})，请核对"
    return "manual", f"自动匹配不确定 — 首条: {title_from_item(top)[:60]}… (score≈{score:.0f})"


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        try:
            sys.stdout.reconfigure(encoding="utf-8")
        except Exception:
            pass
    ap = argparse.ArgumentParser(description="校验 ref.bib 条目是否可被 Crossref 等验证")
    ap.add_argument(
        "--bib",
        default="template/ref.bib",
        help="BibTeX 文件路径（相对仓库根目录）",
    )
    ap.add_argument(
        "--check-url",
        action="store_true",
        help="对含 \\url{...} 的条目尝试 HTTP 检测（较慢）",
    )
    ap.add_argument("--sleep", type=float, default=0.35, help="请求间隔（秒），避免过快")
    args = ap.parse_args()

    try:
        entries = parse_bib(args.bib)
    except OSError as e:
        print(f"无法读取 {args.bib}: {e}", file=sys.stderr)
        return 2

    if not entries:
        print("未解析到任何 @ 条目。")
        return 1

    print(f"共 {len(entries)} 条，数据源: {args.bib}\n")

    ok = weak = manual = 0
    for e in entries:
        time.sleep(args.sleep)
        line_prefix = f"[{e.key}]"

        if e.doi:
            good, detail = verify_doi(e.doi)
            if good:
                print(f"{line_prefix} DOI ✓  {e.doi}")
                print(f"         {detail}")
                ok += 1
            else:
                print(f"{line_prefix} DOI ✗  {e.doi} — {detail}")
                manual += 1
            continue

        if e.title and not re.search(r"[\u4e00-\u9fff]", e.title):
            level, detail = verify_by_title_year(e.title, e.year)
            if level == "ok":
                print(f"{line_prefix} 检索 ✓  {detail}")
                ok += 1
            elif level == "weak":
                print(f"{line_prefix} 检索 ?  {detail}")
                weak += 1
            else:
                print(f"{line_prefix} 检索 —  {detail}")
                manual += 1
        else:
            if e.title and re.search(r"[\u4e00-\u9fff]", e.title):
                note = "（中文题录，Crossref 常不完整）"
            elif not e.title:
                note = "（缺少 title）"
            else:
                note = ""
            print(
                f"{line_prefix} 需人工核对 {note} year={e.year!r} — 建议补 DOI 或在 IEEE/知网/出版社逐条核对"
            )
            manual += 1

        if args.check_url and e.url:
            time.sleep(args.sleep)
            u_ok = head_url_ok(e.url)
            print(f"         URL {'✓ 可访问' if u_ok else '✗ 无法访问'} {e.url[:70]}")

    print()
    print(
        f"汇总: 较可靠自动通过 ≈ {ok}，需留意 ≈ {weak}，需人工或其它来源 ≈ {manual}"
    )
    print(
        "\n提示: 为期刊/会议论文补充 doi = {{...}} 后重跑，可大幅提高自动校验比例。"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
