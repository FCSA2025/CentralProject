# -*- coding: utf-8 -*-
"""Step: private_storage from UseDirsFromProd/Files into working ReportCombined.

USWR formula (acct.USWR1MTD):
  private_storage = (filestorage + operastorage) / (1024.0 * runcount)

Monthly filestorage has been 0 (broken pipeline). Impute from disk scan:
  monthly_filestorage ~= disk_bytes * samplecount
  => private = disk_bytes/1024 + operastorage/(1024*samplecount)

June MTD rows kept as-is (historical extract). Jul-Sep MTD + YTD refreshed.
Originals are never modified.
"""
from __future__ import print_function
import os
from collections import defaultdict

import xlrd
from xlutils.copy import copy as xlscopy

BASE = os.path.dirname(os.path.abspath(__file__))
XLS = os.path.join(BASE, "ReportCombinedOct2026-reconstructed.xls")
DISK_ROOT = os.path.join(
    os.path.dirname(BASE), "UseDirsFromProd", "Files"
)
DISK_TSV = os.path.join(BASE, "disk-by-operator.tsv")
OPERA_TSV = os.path.join(BASE, "opera-extract.tsv")
NOTES = os.path.join(BASE, "RECONSTRUCTION-NOTES.txt")

OPER_TO_MEMBER = {
    "abccom": "ABCCOM",
    "aliant": "BELL ALIANT",
    "bchy": "BC HYDRO",
    "bell": "BELL CAN",
    "bmce": "BELL MOB C-E",
    "bragg": "BRAGG-EASTLK",
    "dnd": "DND",
    "glw": "FREEDOMMOBIL",
    "hyone": "HYDRO ONE",
    "hyqu": "HYDRO QUEBEC",
    "mts": "BELL MTS",
    "nttel": "BELL NT/TELB",
    "nwt": "BELL NWT",
    "ont": "BELL ONTERA",
    "rctl": "ROGERS COM",
    "stel": "SASKTEL",
    "tbay": "TBAY TEL",
    "tels": "TELESAT",
    "terago": "TERAGO",
    "tlusab": "TELUS AB WLN",
    "tlusbc": "TELUS BC WLN",
    "tlusmc": "TELUS WLS",
    "tlusqc": "TELUS QC WLN",
    "vdtr": "VDTR",
    "xci": "XPLORNET COM",
}
MEMBER_TO_OPER = {v: k for k, v in OPER_TO_MEMBER.items()}


def scan_disk(root):
    """Return oper -> total file bytes under Files/{oper}/..."""
    sizes = {}
    if not os.path.isdir(root):
        raise SystemExit("Missing disk root: %s" % root)
    for name in sorted(os.listdir(root)):
        path = os.path.join(root, name)
        if not os.path.isdir(path):
            continue
        total = 0
        nfiles = 0
        for dirpath, _dirnames, filenames in os.walk(path):
            for fn in filenames:
                fp = os.path.join(dirpath, fn)
                try:
                    total += os.path.getsize(fp)
                    nfiles += 1
                except OSError:
                    pass
        sizes[name.lower()] = (total, nfiles)
        print("scanned %-10s files=%6d bytes=%d" % (name, nfiles, total))
    with open(DISK_TSV, "w", encoding="utf-8") as f:
        f.write("oper\tbytes\tfiles\n")
        for oper in sorted(sizes):
            b, n = sizes[oper]
            f.write("%s\t%d\t%d\n" % (oper, b, n))
    return {k: v[0] for k, v in sizes.items()}


def load_disk_tsv(path):
    out = {}
    with open(path, "r", encoding="utf-8") as f:
        next(f)
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 2:
                out[parts[0].strip().lower()] = int(float(parts[1]))
    return out


def parse_opera_extract(path):
    """Parse sqlcmd -s tab export: mthly blocks then runcount then daily opera."""
    mthly = defaultdict(dict)  # (month, oper) -> (fs, op)
    runcount = {}
    daily_op = {}
    section = None
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line or set(line.replace("\t", "")) <= set("-"):
                continue
            parts = [p.strip() for p in line.split("\t")]
            if parts[0] == "billing_month" and len(parts) >= 4 and parts[1] == "oper":
                section = "mthly"
                continue
            if parts[0] == "billing_month" and len(parts) == 2 and parts[1] == "samplecount":
                section = "runcount"
                continue
            if parts[0] == "oper" and len(parts) == 2 and parts[1] == "op":
                section = "daily"
                continue
            if section == "mthly" and parts[0].isdigit():
                month = int(parts[0])
                oper = parts[1].lower()
                fs = float(parts[2])
                op = float(parts[3])
                mthly[(month, oper)] = (fs, op)
            elif section == "runcount" and parts[0].isdigit():
                runcount[int(parts[0])] = int(float(parts[1]))
            elif section == "daily" and parts[0] and not parts[0].isdigit():
                daily_op[parts[0].lower()] = float(parts[1])
    return mthly, runcount, daily_op


def private_mtd(disk_bytes, opera_monthly, samplecount):
    """USWR MTD private_storage with imputed daily disk * samplecount."""
    sc = float(samplecount) if samplecount else 1.0
    # filestorage monthly imputed = disk_bytes * samplecount; stored fs ignored (0)
    return (disk_bytes / 1024.0) + (opera_monthly / (1024.0 * sc))


def private_point(disk_bytes, opera_daily_bytes):
    """Point-in-time KB (disk + one-day opera), matching YTD mdb style."""
    return (disk_bytes + opera_daily_bytes) / 1024.0


def main():
    if os.path.isfile(DISK_TSV):
        print("Using cached disk scan:", DISK_TSV)
        disk = load_disk_tsv(DISK_TSV)
    else:
        print("Scanning", DISK_ROOT)
        disk = scan_disk(DISK_ROOT)

    mthly, runcount, daily_op = parse_opera_extract(OPERA_TSV)
    print("runcounts", runcount)
    print("mthly rows", len(mthly), "daily opera ops", len(daily_op))

    rb = xlrd.open_workbook(XLS, formatting_info=True)
    sh_mtd = rb.sheet_by_name("t_USWR1MTD_Report")
    sh_ytd = rb.sheet_by_name("t_USWR2YTD_Report")
    wb = xlscopy(rb)
    names = rb.sheet_names()
    ws_mtd = wb.get_sheet(names.index("t_USWR1MTD_Report"))
    ws_ytd = wb.get_sheet(names.index("t_USWR2YTD_Report"))

    # Collect MTD private updates and SUM per month
    month_priv = defaultdict(dict)  # month -> member -> priv
    updated = 0
    for r in range(1, sh_mtd.nrows):
        month = sh_mtd.cell_value(r, 1)
        if month == "" or month is None:
            continue
        month = int(month)
        member = str(sh_mtd.cell_value(r, 4)).strip()
        if not member:
            continue
        if month == 6:
            # keep June
            month_priv[6][member] = float(sh_mtd.cell_value(r, 12) or 0)
            continue
        if month not in (7, 8, 9):
            continue
        if member.upper() == "SUM":
            continue
        oper = MEMBER_TO_OPER.get(member)
        disk_b = disk.get(oper, 0) if oper else 0
        fs, op = (0.0, 0.0)
        if oper and (month, oper) in mthly:
            fs, op = mthly[(month, oper)]
        # Prefer imputed disk over stored fs (always 0); if somehow fs>0 use max
        sc = runcount.get(month, 30)
        if fs and fs > 0:
            priv = (fs + op) / (1024.0 * sc)
        else:
            priv = private_mtd(disk_b, op, sc)
        month_priv[month][member] = priv
        ws_mtd.write(r, 12, priv)
        updated += 1

    # Rewrite SUM private for Jul-Sep
    for r in range(1, sh_mtd.nrows):
        month = sh_mtd.cell_value(r, 1)
        if month == "" or month is None:
            continue
        month = int(month)
        member = str(sh_mtd.cell_value(r, 4)).strip()
        if member.upper() != "SUM" or month not in (7, 8, 9):
            continue
        total = sum(v for k, v in month_priv[month].items() if k.upper() != "SUM")
        month_priv[month]["SUM"] = total
        ws_mtd.write(r, 12, total)
        updated += 1

    # YTD: point-in-time disk + opera as of 2026-10-01
    ytd_priv = {}
    for r in range(1, sh_ytd.nrows):
        member = str(sh_ytd.cell_value(r, 2)).strip()
        if not member or member.upper() == "SUM":
            continue
        oper = MEMBER_TO_OPER.get(member)
        disk_b = disk.get(oper, 0) if oper else 0
        op_d = daily_op.get(oper, 0.0) if oper else 0.0
        priv = private_point(disk_b, op_d)
        ytd_priv[member] = priv
        ws_ytd.write(r, 10, priv)
        updated += 1
    for r in range(1, sh_ytd.nrows):
        member = str(sh_ytd.cell_value(r, 2)).strip()
        if member.upper() == "SUM":
            total = sum(ytd_priv.values())
            ws_ytd.write(r, 10, total)
            ytd_priv["SUM"] = total
            updated += 1

    wb.save(XLS)
    print("saved", XLS, "cells_touched", updated)

    # Spot checks
    def show(label, d):
        print(label)
        for m in ("ROGERS COM", "BELL CAN", "ABCCOM", "XPLORNET COM", "SUM"):
            if m in d:
                print("  %-14s %.4f" % (m, d[m]))

    show("Sep MTD private_storage:", month_priv[9])
    show("YTD private_storage:", ytd_priv)

    # Append notes
    sep_sum = month_priv[9].get("SUM", 0)
    ytd_sum = ytd_priv.get("SUM", 0)
    rctl_disk = disk.get("rctl", 0)
    lines = []
    if os.path.isfile(NOTES):
        with open(NOTES, "r", encoding="utf-8") as f:
            old = f.read().rstrip("\n")
        # strip prior disk step section if re-run
        marker = "\nStep disk private_storage:"
        if marker in old:
            old = old.split(marker)[0].rstrip("\n")
        # also update the deferred line in step 5
        old = old.replace(
            "  private_storage left as June values (disk step deferred — userdirs still copying).",
            "  private_storage: June kept; Jul-Sep/YTD updated in disk step below.",
        )
        lines.append(old)
    lines.append("")
    lines.append("Step disk private_storage:")
    lines.append("  Source disk: UseDirsFromProd/Files/{oper}/ (bytes sum of all files).")
    lines.append("  Cache: disk-by-operator.tsv")
    lines.append("  Formula MTD Jul-Sep: disk_bytes/1024 + mthly.operastorage/(1024*samplecount)")
    lines.append("    (imputes filestorage = disk_bytes * samplecount; DB filestorage was 0).")
    lines.append("  samplecount from acct.mthly_runcount: %s" % runcount)
    lines.append("  YTD: (disk_bytes + daily_storage.operastorage on 2026-10-01) / 1024")
    lines.append("  June MTD private_storage unchanged (original extract).")
    lines.append("  Rogers disk bytes: %d (%.2f MB)" % (rctl_disk, rctl_disk / (1024.0 * 1024)))
    lines.append("  Sep MTD SUM private_storage: %.6f" % sep_sum)
    lines.append("  YTD SUM private_storage: %.6f" % ytd_sum)
    with open(NOTES, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print("updated", NOTES)


if __name__ == "__main__":
    main()
