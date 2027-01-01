#!/usr/bin/env python3
"""Tidy Tabs 出题格式评测（训练计划 T3 欠的尺子；docs/TRAINING-PLAN.md §三.2）。

直接驱动正式包里的 CraInferenceHelper（与生产同款二进制 + 同一个本地模型），
对同一组"已知正确分组"的合成标签集，比较三种出题格式的错配率：

  grouped   现在的本地首选（MaxLocal.swift 单遍 P3-R2）：一次答出组名+成员编号列表
  per-tab   逐个标签页给组名（11-16 实测零错组的格式；Apple/云端档在用的出题法）
  twostage  两段式：先命名主题，再逐个分配主题号（原两段式兜底）

评测集是合成的中文标签页标题，不含任何真实浏览数据。
用法：python3 -I scripts/tidy-eval.py [--repeat N]
"""
import argparse
import json
import os
import re
import struct
import subprocess
import sys
import time

HELPER = "/Applications/司南.app/Contents/MacOS/CraInferenceHelper"
# 司南（fork）：生产 tidy 用的是 2B（MaxLocal.canTidyTabs）——评测基线也应指向它；
# CRA_EVAL_MODEL 可覆盖（0.3.14，12-31 新增 C/D 两组失败案例评测）。
MODEL = os.environ.get("CRA_EVAL_MODEL") or os.path.expanduser(
    "~/Library/Application Support/司南/Models/Qwen3.5-2B-Q4_K_M.gguf")
if not os.path.exists(MODEL):
    MODEL = os.path.expanduser("~/Library/Application Support/司南/Models/Qwen3-1.7B-Q4_K_M.gguf")

# ---- 合成评测集（ground truth = 应该同组的下标集合；-1 = 孤儿，允许自成一组） ----
SETS = [
    {
        "name": "A 跨站同主题",
        "tabs": [
            "阿里云 ECS 实例列表",
            "阿里云 OSS 存储桶管理",
            "腾讯云账单中心",
            "Swift 泛型 where 子句教程",
            "GitHub: Pull request #128",
            "京东订单列表",
            "摇粒绒外套 男 加厚",
        ],
        "truth": [{"云计算", "云", 0, 1, 2}, {3, 4, "编程", "开发"}, {5, 6, "购物"}],
    },
    {
        "name": "B 带站名陷阱",
        "tabs": [
            "React Hooks 教程",
            "Vue3 组合式 API 指南",
            "MDN CSS Grid 参考",
            "季度财报 PDF",
            "飞书文档：评审记录",
            "携程 机票订单",
            "马蜂窝 旅行攻略",
            "微博热搜榜",
        ],
        "truth": [{0, 1, 2, "前端"}, {3, 4, "工作"}, {5, 6, "出行"}, {7, "八卦", "热点"}],
    },
    # 司南（fork，v7，12-31 用户实录的两个失败案例）：①混排（B站视频 + 商城页）被并成
    # 一组"哔哩哔哩小米商城"；②同站同主题的组被以站名命名。
    {
        "name": "C 混排：视频+商城",
        "tabs": [
            "大暴雨里骑单车！泰国的天气是忽云又忽雨——30天骑到新加坡day8_哔哩哔哩",
            "它也跟我们顺道去新加坡吗？——30天骑到新加坡day3_哔哩哔哩",
            "骑行 vlog：曼谷到合艾的公路旅行",
            "小米15 Ultra 首发……",
        ],
        "truth": [{0, 1, 2, "骑行"}, {3, "购物", "数码"}],
    },
    {
        "name": "D 单站同主题（站名不是组名）",
        "tabs": [
            "【4K】北海道冬季自驾 day1_哔哩哔哩",
            "北海道雪地温泉体验分享_哔哩哔哩",
            "函馆朝市的海鲜饭太鲜了！_哔哩哔哩",
        ],
        "truth": [{0, 1, 2, "旅行"}],
    },
]

# ---- 提示词与语法（grouped / topics / assignments 与 CraCore 逐字一致） ----
GROUPED_INSTRUCTIONS = (
    "You sort a person's open browser tabs into topic groups. Assign EVERY tab id to exactly "
    "one group: related tabs share a group, NEVER one group per tab, never leave a tab out, "
    "and every group needs at least two tabs. Reuse the names of groups the person already "
    "has when they fit, exactly as written; name new groups yourself. Write every group name "
    "in Simplified Chinese (for example \"云计算\", \"AI 编程\", \"购物\") — the person browses in "
    "Chinese. Two to four groups, two to four words each, no website names."
)

PERTAB_INSTRUCTIONS = (
    "You sort a person's open browser tabs into topic groups, like tidying loose papers into "
    "labelled folders. Go through the tabs in order and give each one a group name. Tabs about "
    "the same topic, task, trip or project get exactly the same group name, even when they come "
    "from different websites. A tab that shares nothing with the others gets a short name of its "
    "own, like \"日历\". Name groups by topic, not by website. Write every group name in Simplified "
    "Chinese (for example \"云计算\", \"AI 编程\", \"购物\") — the person browses in Chinese. "
    "Two to four words each, no website names."
)

TOPICS_INSTRUCTIONS = (
    "You sort a person's open browser tabs into topic groups, like tidying loose papers into "
    "labelled folders. Propose TWO to FOUR topic names that together cover ALL the tabs below "
    "— related tabs share one topic; NEVER one topic per tab. Write every topic name in "
    "Simplified Chinese (for example \"云计算\", \"AI 编程\", \"购物\") — the person browses in "
    "Chinese. Two to four words each, no website names."
)

STRING_RULE = (r'string ::= "\"" ( [^"\\\x7F\x00-\x1F] | "\\" (["/bfnrt] | "u" '
               r'[0-9a-fA-F] [0-9a-fA-F] [0-9a-fA-F] [0-9a-fA-F]) )* "\""')
WS_RULE = r'ws ::= [ \t\n]*'

GRAMMAR = {
    "grouped": "\n".join([
        r'root ::= "{" ws "\"groups\"" ws ":" ws "[" ws group (ws "," ws group)* ws "]" ws "}"',
        r'group ::= "{" "\"name\"" ":" ws string ws "," "\"ids\"" ":" ws "[" ws integer '
        r'(ws "," ws integer)* ws "]" ws "}"',
        STRING_RULE, r'integer ::= [0-9]+', WS_RULE,
    ]),
    "pertab": "\n".join([
        r'root ::= "{" ws "\"assignments\"" ws ":" ws "[" ws item (ws "," ws item)* ws "]" ws "}"',
        r'item ::= "{" "\"tab\"" ":" ws integer ws "," "\"group\"" ":" ws string ws "}"',
        STRING_RULE, r'integer ::= [0-9]+', WS_RULE,
    ]),
    "topics": "\n".join([
        r'root ::= "{" ws "\"topics\"" ws ":" ws "[" ws string (ws "," ws string)* ws "]" ws "}"',
        STRING_RULE, WS_RULE,
    ]),
    "assign": "\n".join([
        r'root ::= "{" "\"assignments\"" ":" "[" item ("," item)* "]" "}"',
        r'item ::= "{" "\"id\"" ":" integer "," "\"topic\"" ":" integer "}"',
        r'integer ::= [0-9]+',
    ]),
}


def wstr(s):
    b = s.encode("utf-8")
    return struct.pack("<I", len(b)) + b


class Helper:
    def __init__(self):
        self.p = subprocess.Popen([HELPER, MODEL, "240", "4096", "4", "-1"],
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL)

    def _read(self, n):
        d = b""
        while len(d) < n:
            c = self.p.stdout.read(n - len(d))
            if not c:
                raise RuntimeError("helper died")
            d += c
        return d

    def ask(self, system, user, grammar, max_tokens, timeout=180):
        op = 3 if grammar else 0
        frame = b"CRQL" + bytes([op]) + b"\x00\x00\x00" + struct.pack("<I", max_tokens) \
            + wstr(system) + wstr(user)
        if grammar:
            frame += wstr(grammar)
        self.p.stdin.write(frame)
        self.p.stdin.flush()
        t0 = time.time()
        hdr = self._read(12)
        if hdr[:4] != b"RCSL":  # 0x4C534352 的小端线上字节（与 MaxLocal 的 uint32 读法一致）
            raise RuntimeError("bad reply magic: %r" % hdr[:4])
        status, ln = hdr[4], struct.unpack("<I", hdr[8:12])[0]
        body = self._read(ln) if ln else b""
        secs = time.time() - t0
        if status != 0:
            return None, secs
        return body.decode("utf-8", "replace"), secs

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(timeout=10)
        except Exception:
            self.p.kill()


def prompt_for(tabs):
    lines = ["Here are my tabs, in the format 'id: title':"]
    lines += ["%d: %s" % (i, t) for i, t in enumerate(tabs)]
    return "\n".join(lines)


def json_object(answer):
    if not answer:
        return None
    a, b = answer.find("{"), answer.rfind("}")
    if a < 0 or b <= a:
        return None
    try:
        return json.loads(answer[a:b + 1])
    except Exception:
        return None


CJK = re.compile(r'[\u4e00-\u9fff]')


def parse_grouped(ans):
    o = json_object(ans)
    if not isinstance(o, dict):
        return None
    out = []
    for g in o.get("groups", []):
        name = (g.get("name") or "").strip()
        ids = g.get("ids")
        if name and isinstance(ids, list):
            out.append((name, [i for i in ids if isinstance(i, int)]))
    return out or None


def parse_pertab(ans, n):
    o = json_object(ans)
    if not isinstance(o, dict):
        return None
    assign = {}
    for row in o.get("assignments", []):
        if isinstance(row, dict) and isinstance(row.get("tab"), int) and isinstance(row.get("group"), str):
            if 0 <= row["tab"] < n and row["tab"] not in assign:
                assign[row["tab"]] = row["group"].strip()
    return [(g, [i for i in assign if assign[i] == g]) for g in dict.fromkeys(assign.values())] or None


def parse_twostage(topics_ans, assign_ans, n):
    t = json_object(topics_ans)
    if not isinstance(t, dict) or not isinstance(t.get("topics"), list):
        return None, None
    topics = [s.strip() for s in t["topics"] if isinstance(s, str) and s.strip()]
    a = json_object(assign_ans)
    if not topics or not isinstance(a, dict) or not isinstance(a.get("assignments"), list):
        return topics or None, None
    groups = [[] for _ in topics]
    for row in a["assignments"]:
        if isinstance(row, dict) and isinstance(row.get("id"), int) and isinstance(row.get("topic"), int):
            if 0 <= row["id"] < n and 0 <= row["topic"] < len(topics):
                groups[row["topic"]].append(row["id"])
    return topics, [(topics[i], ids) for i, ids in enumerate(groups) if ids]


def truth_pairs(truth, n):
    pairs = set()
    for group in truth:
        ids = sorted(i for i in group if isinstance(i, int) and 0 <= i < n)
        for x in range(len(ids)):
            for y in range(x + 1, len(ids)):
                pairs.add((ids[x], ids[y]))
    return pairs


def pred_pairs(groups, n):
    pairs = set()
    for _, ids in groups:
        ids = sorted(set(i for i in ids if isinstance(i, int) and 0 <= i < n))
        for x in range(len(ids)):
            for y in range(x + 1, len(ids)):
                pairs.add((ids[x], ids[y]))
    return pairs


def score(groups, tabset):
    n = len(tabset["tabs"])
    tp = truth_pairs(tabset["truth"], n)
    pp = pred_pairs(groups, n)
    correct = len(pp & tp)
    wrong = len(pp - tp)
    missed = len(tp - pp)
    singles = sum(1 for _, ids in groups if len([i for i in ids if 0 <= i < n]) < 2)
    bad_names = sum(1 for name, _ in groups if not CJK.search(name))
    return correct, wrong, missed, singles, bad_names


def plan_mirror(groups, n):
    """TidyTabs.plan() 的终局镜像：吞并组过滤 + used-set 顺序处理 + 同名合并（大小写不敏感）。
    与生产语义的一致性由 CraCore 单元测试保证；这里只用于把模型答案换算成侧栏终局。"""
    if not groups:
        return []
    if len(groups) >= 3 and n >= 4:
        kept = [(nm, ids) for nm, ids in groups
                if len({i for i in ids if isinstance(i, int) and 0 <= i < n}) * 5 <= n * 3]
        if len(kept) >= 2:
            groups = kept
    used, out, order = set(), {}, []
    for nm, ids in groups:
        nm = (nm or "").strip()
        if not nm:
            continue
        take = [i for i in ids if isinstance(i, int) and 0 <= i < n and i not in used]
        if not take:
            continue
        for i in take:
            used.add(i)
        k = nm.casefold()
        if k in out:
            out[k] += take
        else:
            out[k] = list(take)
            order.append(k)
    return [(k, out[k]) for k in order]


def run_format(helper, fmt, tabset):
    tabs = tabset["tabs"]
    prompt = prompt_for(tabs)
    if fmt == "grouped+known":
        # 生产里用户已有组名。变体：把组名（真值 + 两个干扰名）作为"优先复用"写进提示词，
        # 验证"沿用已有组名"能否提高命名一致性与召回
        names = sorted({g for group in tabset["truth"] for g in group if isinstance(g, str)})
        names += ["日历", "稍后读"]
        known = "The person already has these groups: " + ", ".join(names) + \
            ". When a tab clearly matches what one of those groups is about, reuse that exact " \
            "name for it and for tabs like it; otherwise name a new group yourself."
        ans, secs = helper.ask(GROUPED_INSTRUCTIONS + "\n\n" + known, prompt, GRAMMAR["grouped"], 768)
        groups = parse_grouped(ans)
        return groups, secs
    if fmt == "grouped":
        ans, secs = helper.ask(GROUPED_INSTRUCTIONS, prompt, GRAMMAR["grouped"], 768)
        groups = parse_grouped(ans)
        return groups, secs
    if fmt == "pertab":
        ans, secs = helper.ask(PERTAB_INSTRUCTIONS, prompt, GRAMMAR["pertab"], 768)
        return parse_pertab(ans, len(tabs)), secs
    if fmt == "twostage":
        tans, s1 = helper.ask(TOPICS_INSTRUCTIONS, prompt, GRAMMAR["topics"], 128)
        topics = json_object(tans)
        listing = "\n".join("%d. %s" % (i, s) for i, s in enumerate(topics["topics"])) if topics else ""
        ains = ("You assign each browser tab to exactly one topic from a fixed list. For every "
                "tab id give the topic number (0 to %d).\n\nTopics:\n%s"
                % (max(len(topics["topics"]) - 1, 0) if topics else 0, listing))
        aans, s2 = helper.ask(ains, prompt, GRAMMAR["assign"], 900)
        _, groups = parse_twostage(tans, aans, len(tabs))
        return groups, s1 + s2
    raise ValueError(fmt)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repeat", type=int, default=1)
    ap.add_argument("--formats", default="grouped,pertab,twostage,grouped+known")
    args = ap.parse_args()
    fmts = args.formats.split(",")

    helper = Helper()
    print("helper pid %d, model %s" % (helper.p.pid, MODEL.rsplit("/", 1)[-1]))
    rows = []
    try:
        for rep in range(args.repeat):
            for tabset in SETS:
                for fmt in fmts:
                    groups, secs = run_format(helper, fmt, tabset)
                    if groups:
                        c, w, mi, sg, bn = score(groups, tabset)
                        pc, pw, pmi = score(plan_mirror(groups, len(tabset["tabs"])), tabset)[:3]
                    else:
                        c = w = mi = sg = bn = pc = pw = pmi = 0
                    rows.append((tabset["name"], fmt, rep + 1,
                                 "ok" if groups else "PARSE FAIL",
                                 c, w, mi, sg, bn, round(secs, 1), pc, pw, pmi))
                    print("  %-14s %-9s run%d  %-10s  原始: 对%d 错%d 漏%d | 终局: 对%d 错%d 漏%d  单例%d 非中文%d  %.1fs"
                          % (tabset["name"], fmt, rep + 1, "ok" if groups else "PARSE FAIL",
                             c, w, mi, pc, pw, pmi, sg, bn, secs))
                    if groups:
                        print("      -> " + " | ".join(
                            "%s:{%s}" % (name, ",".join(str(i) for i in ids)) for name, ids in groups))
    finally:
        helper.close()

    print("\n汇总（同题对比；错 = 被判同组但真值不同组的页对，漏 = 应同组但被拆开的页对；终局 = 吞并过滤+plan 镜像后）")
    agg = {}
    for name, fmt, _, st, c, w, mi, sg, bn, secs, pc, pw, pmi in rows:
        a = agg.setdefault((name, fmt), [0, 0, 0, 0.0, 0, 0, 0, 0])
        a[0] += c; a[1] += w; a[2] += mi; a[3] += secs; a[4] += 1
        a[5] += pc; a[6] += pw; a[7] += pmi
    for (name, fmt), a in sorted(agg.items()):
        n = a[4]
        print("  %-14s %-9s  原始: 对 %d 错 %d 漏 %d | 终局: 对 %d 错 %d 漏 %d  均时 %.1fs"
              % (name, fmt, a[0], a[1], a[2], a[5], a[6], a[7], a[3] / n))


if __name__ == "__main__":
    main()
