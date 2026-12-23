#!/usr/bin/env python3
"""Statistical analysis for Mac Explorer performance & ablation experiments."""
import json
import math
import pathlib
import random
import statistics
import sys


def percentile(vals, p):
    s = sorted(vals)
    if not s:
        return 0.0
    k = (len(s) - 1) * p
    f = math.floor(k)
    c = math.ceil(k)
    if f == c:
        return s[int(k)]
    return s[f] * (c - k) + s[c] * (k - f)


def mann_whitney_u_pvalue(x, y):
    """Normal-approximation two-sided Mann-Whitney U test (tie-corrected)."""
    n1, n2 = len(x), len(y)
    combined = [(v, 0) for v in x] + [(v, 1) for v in y]
    combined.sort(key=lambda t: t[0])
    ranks = [0.0] * len(combined)
    i = 0
    tie_corr = 0.0
    while i < len(combined):
        j = i
        while j + 1 < len(combined) and combined[j + 1][0] == combined[i][0]:
            j += 1
        avg_rank = 0.5 * (i + j) + 1.0
        for k in range(i, j + 1):
            ranks[k] = avg_rank
        t = j - i + 1
        if t > 1:
            tie_corr += t * (t * t - 1)
        i = j + 1
    r1 = sum(ranks[k] for k in range(len(combined)) if combined[k][1] == 0)
    u1 = r1 - n1 * (n1 + 1) / 2.0
    u = min(u1, n1 * n2 - u1)
    mu = n1 * n2 / 2.0
    n = n1 + n2
    var = (n1 * n2 / 12.0) * ((n + 1) - tie_corr / (n * (n - 1)))
    if var <= 0:
        return 1.0
    z = (abs(u - mu) - 0.5) / math.sqrt(var)
    p = math.erfc(max(0.0, z) / math.sqrt(2.0))
    return min(1.0, max(0.0, p))


def bootstrap_speedup_ci(base_samples, opt_samples, n_boot=5000, seed=42):
    rng = random.Random(seed)
    nb, no = len(base_samples), len(opt_samples)
    ratios = []
    for _ in range(n_boot):
        mb = statistics.median(rng.choice(base_samples) for _ in range(nb))
        mo = statistics.median(rng.choice(opt_samples) for _ in range(no))
        if mo > 0:
            ratios.append(mb / mo)
    ratios.sort()
    lo = ratios[int(0.025 * len(ratios))]
    hi = ratios[int(0.975 * len(ratios))]
    return lo, hi


def stats(samples):
    med = statistics.median(samples)
    mean = statistics.mean(samples)
    sd = statistics.stdev(samples) if len(samples) > 1 else 0.0
    p25 = percentile(samples, 0.25)
    p75 = percentile(samples, 0.75)
    p95 = percentile(samples, 0.95)
    return {"median": med, "mean": mean, "sd": sd, "iqr": p75 - p25, "p25": p25, "p75": p75, "p95": p95, "n": len(samples)}


def main():
    res_dir = pathlib.Path(sys.argv[1])
    unmod = json.loads((res_dir / "Unmodified_HEAD.json").read_text())
    ablation = json.loads((res_dir / "ablation_all.json").read_text())
    by_name = {"Unmodified_HEAD": unmod}
    if len(ablation) != 13 or len({row["config"] for row in ablation}) != 13:
        raise SystemExit("Expected 13 distinct O1–O6 configurations.")
    for row in ablation:
        if row.get("baseline_commit") != unmod.get("baseline_commit"):
            raise SystemExit("Mismatched baselines. Rerun both modes in a fresh results directory.")
        if unmod.get("baseline_commit") and row["env"].get("PERF_O7") != "0":
            raise SystemExit(f"Expected PERF_O7=0 for {row['config']}.")
        by_name[row["config"]] = row

    workloads = sorted(unmod["results"].keys())

    # 1. Equivalence audit
    print("=== 1. OUTPUT EQUIVALENCE AUDIT (vs Unmodified_HEAD) ===")
    mismatches = []
    for cfg_name, data in by_name.items():
        if cfg_name == "Unmodified_HEAD":
            continue
        if data["results"].keys() != unmod["results"].keys() or data["checks"].keys() != unmod["results"].keys():
            raise SystemExit(f"Inconsistent workloads or checks in {cfg_name}.")
        for w in workloads:
            ref = unmod["checks"][w]
            got = data["checks"][w]
            if ref != got:
                mismatches.append((cfg_name, w, ref, got))
    if not mismatches:
        print("ALL 13 CONFIGS MATCH Unmodified_HEAD ON ALL CHECKS!")
    else:
        for m in mismatches:
            print("DIFF:", m)
        raise SystemExit("Output checks differ. Skipping performance comparison.")

    # 2. Unmodified_HEAD vs B0_AllOff (toggle overhead check)
    print("\n=== 2. INSTRUMENTATION / TOGGLE OVERHEAD (Unmodified_HEAD vs B0_AllOff) ===")
    b0 = by_name["B0_AllOff"]
    for w in workloads:
        su = stats(unmod["results"][w])
        sb = stats(b0["results"][w])
        delta_pct = (sb["median"] - su["median"]) / su["median"] * 100.0
        p = mann_whitney_u_pvalue(unmod["results"][w], b0["results"][w])
        print(f"  {w:30s}: Unmod={su['median']:8.2f} ms | B0={sb['median']:8.2f} ms | delta={delta_pct:+6.2f}% | p={p:.4f}")

    # 3. Main Comparison: B0_AllOff vs C6_Full
    print("\n=== 3. OVERALL PERFORMANCE: B0_AllOff vs C6_Full (and Unmodified_HEAD) ===")
    full = by_name["C6_Full"]
    summary_json = {}
    for w in workloads:
        sb = stats(b0["results"][w])
        su = stats(unmod["results"][w])
        sf = stats(full["results"][w])
        spd = sb["median"] / sf["median"]
        spd_unmod = su["median"] / sf["median"]
        red = (1.0 - sf["median"] / sb["median"]) * 100.0
        ci_lo, ci_hi = bootstrap_speedup_ci(b0["results"][w], full["results"][w])
        p = mann_whitney_u_pvalue(b0["results"][w], full["results"][w])
        summary_json[w] = {
            "unmod": su, "b0": sb, "full": sf,
            "speedup_vs_b0": spd, "speedup_vs_unmod": spd_unmod,
            "reduction_pct": red, "ci95": [ci_lo, ci_hi], "p_value": p,
        }
        print(f"  {w:30s}: B0={sb['median']:7.2f}±{sb['sd']:5.2f} | Full={sf['median']:7.2f}±{sf['sd']:5.2f} | "
              f"Speedup={spd:6.2f}x [{ci_lo:5.2f}x, {ci_hi:5.2f}x] | Red={red:+6.1f}% | p={p:.4g}")

    # 4. Cumulative Ablation (B0 -> C1 -> C2 -> C3 -> C4 -> C5 -> C6)
    cum_names = ["B0_AllOff", "C1_O1", "C2_O12", "C3_O123", "C4_O1234", "C5_O12345", "C6_Full"]
    print("\n=== 4. CUMULATIVE ABLATION (Median ms) ===")
    header = f"  {'Workload':30s} " + " ".join(f"{c:>10s}" for c in cum_names)
    print(header)
    for w in workloads:
        vals = [stats(by_name[c]["results"][w])["median"] for c in cum_names]
        print(f"  {w:30s} " + " ".join(f"{v:10.2f}" for v in vals))

    # 5. Leave-One-Out (LOO) Ablation
    loo_names = ["C6_Full", "LOO_noO1", "LOO_noO2", "LOO_noO3", "LOO_noO4", "LOO_noO5", "LOO_noO6"]
    print("\n=== 5. LEAVE-ONE-OUT ABLATION (Median ms; ratio vs C6_Full) ===")
    header = f"  {'Workload':30s} " + " ".join(f"{c:>11s}" for c in loo_names)
    print(header)
    for w in workloads:
        base_f = stats(by_name["C6_Full"]["results"][w])["median"]
        cells = [f"{base_f:11.2f}"]
        for c in loo_names[1:]:
            v = stats(by_name[c]["results"][w])["median"]
            ratio = v / base_f
            cells.append(f"{v:6.1f}({ratio:4.1f}x)" if ratio >= 1.15 else f"{v:11.2f}")
        print(f"  {w:30s} " + " ".join(cells))

    # 6. Memory Footprint
    print("\n=== 6. MEMORY FOOTPRINT (MiB) ===")
    for c in ["Unmodified_HEAD", "B0_AllOff", "C1_O1", "C2_O12", "C3_O123", "C4_O1234", "C5_O12345", "C6_Full"]:
        mc = by_name[c]["memory"]["core"]
        mu = by_name[c]["memory"]["ui"]
        print(f"  {c:16s} | Core phys_end={mc['end_phys_bytes']/1048576:6.1f} peakRSS={mc['peak_rss_bytes']/1048576:6.1f} "
              f"| UI afterIcons={mu['after_icons_phys_bytes']/1048576:5.1f} phys_end={mu['end_phys_bytes']/1048576:6.1f} peakRSS={mu['peak_rss_bytes']/1048576:6.1f}")

    (res_dir / "analysis_summary.json").write_text(json.dumps(summary_json, indent=2))


if __name__ == "__main__":
    main()
