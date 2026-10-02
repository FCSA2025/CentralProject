# -*- coding: utf-8 -*-
"""Rebuild USWR mdbstorage (step 5) and webconnect/process_time (step 6)
into ReportCombinedOct2026-reconstructed.xls. Originals are never modified.
"""
from __future__ import print_function
import calendar
import os
from collections import defaultdict
from copy import copy

import xlrd
from xlutils.copy import copy as xlscopy
from xlwt import easyxf

BASE = os.path.dirname(os.path.abspath(__file__))
SRC_XLS = os.path.join(BASE, "ReportCombinedOct2026-reconstructed.xls")
EXTRACT = os.path.join(BASE, "micsprod-extract.tsv")
METHOD = os.path.join(BASE, "RECONSTRUCTION-NOTES.txt")

# operator (micsprod / Members Usage) -> USWR member display name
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

# EOM date used for each billing month MTD snapshot
MONTH_EOM = {
    7: "2026-07-31",
    8: "2026-08-31",
    9: "2026-09-30",
}
# As-of Oct 1 for YTD mdb point-in-time (plan cutoff)
YTD_MDB_DATE = "2026-10-01"


def parse_extract(path):
    storage = defaultdict(dict)  # date -> oper -> (mdb_bytes, opera_bytes)
    mthly = defaultdict(dict)  # (year, month) -> oper -> dict
    section = None
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line or line.startswith("-") or set(line) <= set("-\t "):
                continue
            parts = line.split("\t")
            if parts[0] == "d" and "oper" in parts[1]:
                section = "storage"
                continue
            if parts[0] == "billing_year":
                section = "mthly"
                continue
            if section == "storage" and parts[0].startswith("2026-"):
                d, oper = parts[0], parts[1].strip()
                mdb = float(parts[2]) if parts[2] not in ("", "NULL") else 0.0
                opera = float(parts[3]) if parts[3] not in ("", "NULL") else 0.0
                storage[d][oper] = (mdb, opera)
            elif section == "mthly" and parts[0] == "2026":
                year = int(float(parts[0]))
                month = int(float(parts[1]))
                oper = parts[2].strip()
                def num(i):
                    v = parts[i].strip() if i < len(parts) else ""
                    if v in ("", "NULL"):
                        return None
                    return float(v)
                mthly[(year, month)][oper] = {
                    "webconnect": num(3),
                    "weblogins": num(4),
                    "processtime": num(5),
                    "mdbstorage": num(6),
                    "operastorage": num(7),
                    "filestorage": num(8),
                }
    return storage, mthly


def pad_member(name):
    # Match classic USWR char padding (~40)
    return (name + " " * 40)[:40]


def month_bounds(year, month):
    last = calendar.monthrange(year, month)[1]
    return "%04d-%02d-01" % (year, month), "%04d-%02d-%02d" % (year, month, last)


def days_in_month(year, month):
    return calendar.monthrange(year, month)[1]


def day_of_year_eom(year, month):
    return sum(calendar.monthrange(year, m)[1] for m in range(1, month + 1))


def read_june_template(xls_path):
    wb = xlrd.open_workbook(xls_path, formatting_info=True)
    sh = wb.sheet_by_name("t_USWR1MTD_Report")
    rows = []
    for r in range(1, sh.nrows):
        member = sh.cell_value(r, 4)
        if isinstance(member, str):
            member_key = member.strip()
        else:
            member_key = str(member).strip()
        if not member_key or member_key.upper() == "SUM":
            continue
        rows.append({
            "member": member_key,
            "member_cell": member if isinstance(member, str) else pad_member(member_key),
            "rel_spec_worth": float(sh.cell_value(r, 7) or 0),
            "private_storage": float(sh.cell_value(r, 12) or 0),
            "webconnect_jun": float(sh.cell_value(r, 10) or 0),
            "process_time_jun": float(sh.cell_value(r, 11) or 0),
            "mdb_jun": float(sh.cell_value(r, 6) or 0),
        })
    return wb, rows


def mdb_kb(storage, date, oper):
    if date not in storage or oper not in storage[date]:
        return None
    return storage[date][oper][0] / 1024.0


def build_mtd_rows(template_rows, storage, mthly, year, month, eom_date):
    strt, end = month_bounds(year, month)
    runcount = days_in_month(year, month)
    built = []
    for t in template_rows:
        member = t["member"]
        oper = MEMBER_TO_OPER.get(member)
        mdb = None
        if oper:
            mdb = mdb_kb(storage, eom_date, oper)
        if mdb is None:
            mdb = t["mdb_jun"]  # fallback

        web_h = 0.0
        proc_m = 0.0
        if oper and (year, month) in mthly and oper in mthly[(year, month)]:
            rec = mthly[(year, month)][oper]
            if rec["webconnect"] is not None:
                web_h = rec["webconnect"] / 3600.0
            if rec["processtime"] is not None:
                proc_m = rec["processtime"] / 60000.0

        built.append({
            "billing_year": year,
            "billing_month": month,
            "strt_date": strt,
            "end_date": end,
            "member": member,
            "member_cell": t["member_cell"],
            "runcount": runcount,
            "mdbstorage": mdb,
            "rel_spec_worth": t["rel_spec_worth"],
            "private_storage": t["private_storage"],  # unchanged until disk step
            "webconnect": web_h,
            "process_time": proc_m,
        })

    total_mdb = sum(x["mdbstorage"] for x in built) or 1.0
    for x in built:
        x["rel_mdb_storage"] = 100.0 * x["mdbstorage"] / total_mdb
        if x["rel_mdb_storage"]:
            x["mdbstorage_factor"] = x["rel_spec_worth"] / x["rel_mdb_storage"]
        else:
            x["mdbstorage_factor"] = 0.0

    # SUM row
    built.append({
        "billing_year": year,
        "billing_month": month,
        "strt_date": "",
        "end_date": "",
        "member": "SUM",
        "member_cell": pad_member("SUM"),
        "runcount": runcount,
        "mdbstorage": sum(x["mdbstorage"] for x in built if x["member"] != "SUM"),
        "rel_spec_worth": 100.0,
        "rel_mdb_storage": 100.0,
        "mdbstorage_factor": sum(x["mdbstorage_factor"] for x in built if x["member"] != "SUM"),
        "webconnect": sum(x["webconnect"] for x in built if x["member"] != "SUM"),
        "process_time": sum(x["process_time"] for x in built if x["member"] != "SUM"),
        "private_storage": sum(x["private_storage"] for x in built if x["member"] != "SUM"),
    })
    return built


def build_ytd_rows(template_rows, storage, mthly, year, through_month, mdb_date, monthly_usage):
    """YTD through through_month.
    web/process: months with mthly_usage_summary use DB; earlier months allocate
    Members Usage monthly totals by June USWR member shares.
    """
    runcount = day_of_year_eom(year, through_month)

    # June share weights from template (USWR units already hours/minutes)
    web_w = {t["member"]: t["webconnect_jun"] for t in template_rows}
    proc_w = {t["member"]: t["process_time_jun"] for t in template_rows}
    web_w_sum = sum(web_w.values()) or 1.0
    proc_w_sum = sum(proc_w.values()) or 1.0

    built = []
    for t in template_rows:
        member = t["member"]
        oper = MEMBER_TO_OPER.get(member)
        mdb = t["mdb_jun"]
        if oper:
            kb = mdb_kb(storage, mdb_date, oper)
            if kb is not None:
                mdb = kb

        web_h = 0.0
        proc_m = 0.0
        for m in range(1, through_month + 1):
            used_mthly = False
            if oper and (year, m) in mthly and oper in mthly[(year, m)]:
                rec = mthly[(year, m)][oper]
                # Only trust mthly when at least one metric present for this oper
                if rec["webconnect"] is not None or rec["processtime"] is not None:
                    if rec["webconnect"] is not None:
                        web_h += rec["webconnect"] / 3600.0
                    if rec["processtime"] is not None:
                        proc_m += rec["processtime"] / 60000.0
                    used_mthly = True
            if not used_mthly and m in monthly_usage:
                # allocate system monthly totals by June USWR shares
                connect_hrs, cpu_min = monthly_usage[m]
                web_h += connect_hrs * (web_w[member] / web_w_sum)
                proc_m += cpu_min * (proc_w[member] / proc_w_sum)

        built.append({
            "billing_year": year,
            "billing_month": through_month,
            "member": member,
            "member_cell": t["member_cell"],
            "runcount": runcount,
            "mdbstorage": mdb,
            "rel_spec_worth": t["rel_spec_worth"],
            "private_storage": t["private_storage"],
            "webconnect": web_h,
            "process_time": proc_m,
        })

    total_mdb = sum(x["mdbstorage"] for x in built) or 1.0
    for x in built:
        x["rel_mdb_storage"] = 100.0 * x["mdbstorage"] / total_mdb
        if x["rel_mdb_storage"]:
            x["mdbstorage_factor"] = x["rel_spec_worth"] / x["rel_mdb_storage"]
        else:
            x["mdbstorage_factor"] = 0.0

    built.append({
        "billing_year": year,
        "billing_month": through_month,
        "member": "SUM",
        "member_cell": pad_member("SUM"),
        "runcount": runcount,
        "mdbstorage": sum(x["mdbstorage"] for x in built if x["member"] != "SUM"),
        "rel_spec_worth": 100.0,
        "rel_mdb_storage": 100.0,
        "mdbstorage_factor": sum(x["mdbstorage_factor"] for x in built if x["member"] != "SUM"),
        "webconnect": sum(x["webconnect"] for x in built if x["member"] != "SUM"),
        "process_time": sum(x["process_time"] for x in built if x["member"] != "SUM"),
        "private_storage": sum(x["private_storage"] for x in built if x["member"] != "SUM"),
    })
    return built


def load_usage2026_monthly():
    """Return {month: (connect_hrs, cpu_min)} for Jan-Sep from Members Usage original."""
    usage_path = os.path.join(
        os.path.dirname(BASE),
        "Members Usage FinalOct2026.xls",
    )
    wb = xlrd.open_workbook(usage_path)
    sh = wb.sheet_by_name("Usage2026")
    out = {}
    # xlrd rows: 7=Jan ... 15=Sep
    for m in range(1, 10):
        r = 6 + m  # m=1 -> row 7
        out[m] = (float(sh.cell_value(r, 1) or 0), float(sh.cell_value(r, 3) or 0))
    return out


def clear_sheet_data(ws, start_row, nrows, ncols):
    blank = easyxf()
    for r in range(start_row, start_row + nrows):
        for c in range(ncols):
            ws.write(r, c, "", blank)


def write_mtd_sheet(ws, header_row, all_month_rows):
    """Write header + concatenated month blocks."""
    # keep header from existing row 0; rewrite from row 1
    # xlwt sheet: write values
    row_i = 1
    for block in all_month_rows:
        for x in block:
            ws.write(row_i, 0, x["billing_year"])
            ws.write(row_i, 1, x["billing_month"])
            ws.write(row_i, 2, x["strt_date"])
            ws.write(row_i, 3, x["end_date"])
            ws.write(row_i, 4, x["member_cell"])
            ws.write(row_i, 5, x["runcount"])
            ws.write(row_i, 6, x["mdbstorage"])
            ws.write(row_i, 7, x["rel_spec_worth"])
            ws.write(row_i, 8, x["rel_mdb_storage"])
            ws.write(row_i, 9, x["mdbstorage_factor"])
            ws.write(row_i, 10, x["webconnect"])
            ws.write(row_i, 11, x["process_time"])
            ws.write(row_i, 12, x["private_storage"])
            row_i += 1
    return row_i


def write_ytd_sheet(ws, block):
    row_i = 1
    for x in block:
        ws.write(row_i, 0, x["billing_year"])
        ws.write(row_i, 1, x["billing_month"])
        ws.write(row_i, 2, x["member_cell"])
        ws.write(row_i, 3, x["runcount"])
        ws.write(row_i, 4, x["mdbstorage"])
        ws.write(row_i, 5, x["rel_spec_worth"])
        ws.write(row_i, 6, x["rel_mdb_storage"])
        ws.write(row_i, 7, x["mdbstorage_factor"])
        ws.write(row_i, 8, x["webconnect"])
        ws.write(row_i, 9, x["process_time"])
        ws.write(row_i, 10, x["private_storage"])
        row_i += 1
    return row_i


def main():
    storage, mthly = parse_extract(EXTRACT)
    print("storage dates:", sorted(storage.keys()))
    print("mthly months:", sorted(mthly.keys()))

    rb, template_rows = read_june_template(SRC_XLS)
    print("template members:", len(template_rows))

    # Keep June MTD from file but refresh mdb/web/process from extract where possible
    june_block = []
    for t in template_rows:
        oper = MEMBER_TO_OPER.get(t["member"])
        mdb = t["mdb_jun"]
        # no June 30 in extract; keep spreadsheet June mdb
        web_h = t["webconnect_jun"]
        proc_m = t["process_time_jun"]
        if oper and (2026, 6) in mthly and oper in mthly[(2026, 6)]:
            rec = mthly[(2026, 6)][oper]
            if rec["webconnect"] is not None:
                web_h = rec["webconnect"] / 3600.0
            if rec["processtime"] is not None:
                proc_m = rec["processtime"] / 60000.0
        june_block.append({
            "billing_year": 2026,
            "billing_month": 6,
            "strt_date": "2026-06-01",
            "end_date": "2026-06-30",
            "member": t["member"],
            "member_cell": t["member_cell"],
            "runcount": 30,
            "mdbstorage": mdb,
            "rel_spec_worth": t["rel_spec_worth"],
            "private_storage": t["private_storage"],
            "webconnect": web_h,
            "process_time": proc_m,
        })
    total_mdb = sum(x["mdbstorage"] for x in june_block) or 1.0
    for x in june_block:
        x["rel_mdb_storage"] = 100.0 * x["mdbstorage"] / total_mdb
        x["mdbstorage_factor"] = (x["rel_spec_worth"] / x["rel_mdb_storage"]) if x["rel_mdb_storage"] else 0.0
    june_block.append({
        "billing_year": 2026, "billing_month": 6,
        "strt_date": "", "end_date": "",
        "member": "SUM", "member_cell": pad_member("SUM"), "runcount": 30,
        "mdbstorage": sum(x["mdbstorage"] for x in june_block),
        "rel_spec_worth": 100.0, "rel_mdb_storage": 100.0,
        "mdbstorage_factor": sum(x["mdbstorage_factor"] for x in june_block),
        "webconnect": sum(x["webconnect"] for x in june_block),
        "process_time": sum(x["process_time"] for x in june_block),
        "private_storage": sum(x["private_storage"] for x in june_block),
    })

    blocks = [june_block]
    for month, eom in MONTH_EOM.items():
        blocks.append(build_mtd_rows(template_rows, storage, mthly, 2026, month, eom))

    ytd = build_ytd_rows(
        template_rows, storage, mthly, 2026, 9, YTD_MDB_DATE, load_usage2026_monthly()
    )

    wb = xlscopy(rb)
    # sheet indices
    names = rb.sheet_names()
    mtd_idx = names.index("t_USWR1MTD_Report")
    ytd_idx = names.index("t_USWR2YTD_Report")
    ws_mtd = wb.get_sheet(mtd_idx)
    ws_ytd = wb.get_sheet(ytd_idx)

    # Clear old data rows (keep generous range)
    clear_sheet_data(ws_mtd, 1, 200, 13)
    clear_sheet_data(ws_ytd, 1, 200, 12)

    n_mtd = write_mtd_sheet(ws_mtd, 0, blocks)
    n_ytd = write_ytd_sheet(ws_ytd, ytd)
    print("wrote MTD data rows through", n_mtd - 1)
    print("wrote YTD data rows through", n_ytd - 1)

    out_path = SRC_XLS
    wb.save(out_path)
    print("saved", out_path)

    # Spot checks
    sep = blocks[-1]
    sep_sum = [x for x in sep if x["member"] == "SUM"][0]
    ytd_sum = [x for x in ytd if x["member"] == "SUM"][0]
    notes = []
    notes.append("ReportCombinedOct2026-reconstructed.xls — Steps 5 & 6")
    notes.append("Originals in parent folder were NOT modified.")
    notes.append("")
    notes.append("Step 5 mdbstorage:")
    notes.append("  Source: micsprod.acct.daily_storage EOM bytes / 1024 (KB), matching June USWR units.")
    notes.append("  MTD months: Jun (kept from source sheet), Jul 2026-07-31, Aug 2026-08-31, Sep 2026-09-30.")
    notes.append("  YTD mdb as-of: 2026-10-01 (plan cutoff).")
    notes.append("  rel_mdb_storage recomputed as %% of member mdb total; rel_spec_worth carried from June.")
    notes.append("  private_storage left as June values (disk step deferred — userdirs still copying).")
    notes.append("")
    notes.append("Step 6 webconnect / process_time:")
    notes.append("  Source: micsprod.acct.mthly_usage_summary")
    notes.append("  webconnect hours = webconnect seconds / 3600")
    notes.append("  process_time minutes = processtime ms / 60000")
    notes.append("  YTD web/process: months with mthly_usage_summary use DB; other months allocate")
    notes.append("  Members Usage2026 monthly connect/CPU by June USWR member shares.")
    notes.append("  YTD = months 1..9 combined as above.")
    notes.append("")
    notes.append("Sep MTD SUM webconnect hours: %.6f" % sep_sum["webconnect"])
    notes.append("Sep MTD SUM process_time minutes: %.6f" % sep_sum["process_time"])
    notes.append("Sep MTD SUM mdbstorage KB: %.6f" % sep_sum["mdbstorage"])
    notes.append("YTD Sep SUM webconnect hours: %.6f" % ytd_sum["webconnect"])
    notes.append("YTD Sep SUM process_time minutes: %.6f" % ytd_sum["process_time"])
    notes.append("YTD Sep SUM mdbstorage KB: %.6f" % ytd_sum["mdbstorage"])
    notes.append("")
    notes.append("Members Usage 2026 Sep monthly totals (for cross-check):")
    notes.append("  connect_hrs 152.339  cpu_min 52.3115  (Sep MTD SUM webconnect should be in same ballpark as member subset)")
    with open(METHOD, "w", encoding="utf-8") as f:
        f.write("\n".join(notes) + "\n")
    print("\n".join(notes))


if __name__ == "__main__":
    main()
