#!/usr/bin/env python3
"""Validates the bundled language content packs.

Checks structural integrity (not linguistic correctness, which needs native review):
- 13 core languages declared in languages.json, each with vocab/sentences/grammar
- every language covers all 300 concepts with a non-empty term
- every language translates every master sentence
- every language has a grammar note for each of the 20 units
- 21 heritage regions, 18 regional varieties, 20 immersion scenarios
- region/variety/scenario cross-references resolve
- no percentages or personal data in bundled heritage content
"""
import argparse, json, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Content")
errors, report = [], []

def tsv(path):
    with open(path, encoding="utf-8") as f:
        lines = [l.rstrip("\n") for l in f if l.strip()]
    header = lines[0].split("\t")
    rows = []
    for i, l in enumerate(lines[1:], start=2):
        parts = l.split("\t")
        if len(parts) < len(header):
            parts += [""] * (len(header) - len(parts))
        if len(parts) > len(header):
            errors.append(f"{path}:{i}: too many columns ({len(parts)} > {len(header)})")
        rows.append(dict(zip(header, parts)))
    return rows

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--report", default=None)
    args = ap.parse_args()
    core = os.path.join(ROOT, "core")
    units = tsv(os.path.join(core, "units.tsv"))
    concepts = tsv(os.path.join(core, "concepts.tsv"))
    sentences = tsv(os.path.join(core, "sentences.tsv"))
    unit_ids = {u["id"] for u in units}
    concept_ids = [c["id"] for c in concepts]
    if len(units) != 20: errors.append(f"expected 20 units, found {len(units)}")
    if len(concept_ids) != 300: errors.append(f"expected 300 concepts, found {len(concept_ids)}")
    if len(set(concept_ids)) != len(concept_ids): errors.append("duplicate concept ids")
    for c in concepts:
        if c["unit"] not in unit_ids: errors.append(f"concept {c['id']} references unknown unit {c['unit']}")
    per_unit = {}
    for c in concepts: per_unit[c["unit"]] = per_unit.get(c["unit"], 0) + 1
    for u in unit_ids:
        if per_unit.get(u, 0) < 10: errors.append(f"unit {u} has only {per_unit.get(u,0)} concepts")
    sentence_ids = [s["id"] for s in sentences]

    langs = json.load(open(os.path.join(core, "languages.json"), encoding="utf-8"))["languages"]
    if len(langs) != 13: errors.append(f"expected 13 core languages, found {len(langs)}")
    report.append("| Language | Vocabulary | Sentences | Grammar notes | Review status |")
    report.append("|---|---|---|---|---|")
    for lang in langs:
        lid = lang["id"]
        d = os.path.join(ROOT, "languages", lid)
        for f in ("vocab.tsv", "sentences.tsv", "grammar.tsv"):
            if not os.path.exists(os.path.join(d, f)):
                errors.append(f"{lid}: missing {f}")
        if errors and not os.path.exists(os.path.join(d, "vocab.tsv")):
            continue
        vocab = tsv(os.path.join(d, "vocab.tsv"))
        vids = [v["id"] for v in vocab]
        missing = set(concept_ids) - set(vids)
        extra = set(vids) - set(concept_ids)
        if missing: errors.append(f"{lid}: missing concepts {sorted(missing)[:10]}")
        if extra: errors.append(f"{lid}: unknown concepts {sorted(extra)[:10]}")
        if len(set(vids)) != len(vids): errors.append(f"{lid}: duplicate vocab ids")
        for v in vocab:
            if not v["term"].strip(): errors.append(f"{lid}: empty term for {v['id']}")
        sents = tsv(os.path.join(d, "sentences.tsv"))
        sids = {s["id"] for s in sents}
        miss_s = set(sentence_ids) - sids
        if miss_s: errors.append(f"{lid}: missing sentences {sorted(miss_s)[:10]}")
        for s in sents:
            if not s["text"].strip(): errors.append(f"{lid}: empty sentence {s['id']}")
        gram = tsv(os.path.join(d, "grammar.tsv"))
        gunits = {g["unit"] for g in gram}
        if gunits != unit_ids: errors.append(f"{lid}: grammar notes missing for {sorted(unit_ids - gunits)}")
        report.append(f"| {lang['name']} ({lid}) | {len(vocab)} | {len(sents)} | {len(gram)} | {lang['reviewStatus']} |")

    lang_ids = {l["id"] for l in langs}
    varieties = json.load(open(os.path.join(core, "varieties.json"), encoding="utf-8"))["varieties"]
    var_ids = {v["id"] for v in varieties}
    if len(varieties) != 18: errors.append(f"expected 18 regional modules, found {len(varieties)}")
    for v in varieties:
        if v["parent"] not in lang_ids: errors.append(f"variety {v['id']} has unknown parent {v['parent']}")
        if not v.get("samples"): errors.append(f"variety {v['id']} has no samples")
    regions = json.load(open(os.path.join(core, "regions.json"), encoding="utf-8"))["regions"]
    if len(regions) != 21: errors.append(f"expected 21 heritage regions, found {len(regions)}")
    for r in regions:
        for l in r["languages"]:
            if l not in lang_ids: errors.append(f"region {r['id']} references unknown language {l}")
        for v in r["varieties"]:
            if v not in var_ids: errors.append(f"region {r['id']} references unknown variety {v}")
        blob = json.dumps(r)
        if re.search(r"\d+\s*%", blob) or "percent" in blob.lower():
            errors.append(f"region {r['id']} contains a percentage: personal heritage data must not be bundled")
    scenarios = json.load(open(os.path.join(core, "scenarios.json"), encoding="utf-8"))["scenarios"]
    if len(scenarios) != 20: errors.append(f"expected 20 immersion scenarios, found {len(scenarios)}")
    for s in scenarios:
        for u in s["units"]:
            if u not in unit_ids: errors.append(f"scenario {s['id']} references unknown unit {u}")
        if s["defaultLanguage"] and s["defaultLanguage"] not in lang_ids:
            errors.append(f"scenario {s['id']} unknown language")
    models = json.load(open(os.path.join(core, "models.json"), encoding="utf-8"))["models"]
    for m in models:
        if m.get("url") and not re.fullmatch(r"[0-9a-f]{64}", m.get("sha256") or ""):
            errors.append(f"model {m['id']} has a URL but no valid SHA-256")
    ff = tsv(os.path.join(core, "false_friends.tsv"))
    for row in ff:
        if row["langA"] not in lang_ids or row["langB"] not in lang_ids:
            errors.append(f"false friend row with unknown language: {row}")
    mp = tsv(os.path.join(core, "minimal_pairs.tsv"))
    for row in mp:
        if row["lang"] not in lang_ids:
            errors.append(f"minimal pair with unknown language: {row}")
        if not row["a"] or not row["b"] or row["a"] == row["b"]:
            errors.append(f"invalid minimal pair: {row}")

    total_vocab = 13 * 300
    summary = [
        "## Content validation",
        "",
        f"- Core languages: {len(langs)}",
        f"- Foundational units per language: {len(units)} (CEFR A0–A1)",
        f"- Vocabulary entries: {total_vocab} ({len(concept_ids)} per language)",
        f"- Regional modules: {len(varieties)}",
        f"- Heritage regions: {len(regions)}",
        f"- Immersion scenarios: {len(scenarios)}",
        f"- Curated false-friend pairs: {len(ff)}",
        f"- Curated minimal pairs: {len(mp)}",
        f"- Result: {'PASS' if not errors else 'FAIL (' + str(len(errors)) + ' errors)'}",
        "",
        "Structural validation only. Linguistic accuracy requires native-speaker review (see docs/FEATURE_MATRIX.md).",
        "",
    ] + report
    text = "\n".join(summary) + "\n"
    if errors:
        text += "\n### Errors\n" + "\n".join(f"- {e}" for e in errors) + "\n"
    if args.report:
        os.makedirs(os.path.dirname(args.report), exist_ok=True)
        open(args.report, "w", encoding="utf-8").write(text)
    print(text)
    sys.exit(1 if errors else 0)

if __name__ == "__main__":
    main()
