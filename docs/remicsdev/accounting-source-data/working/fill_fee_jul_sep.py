# -*- coding: utf-8 -*-
"""Fill t_feecalalltot / t_feecalxreplace Jul-Sep from daily micsprod averages.

No extrapolation. Jan-Jun cells stay as in the working workbook.
YTD Average = trunc(mean of Jan-Sep integer months).
Writes a clean ReportCombinedNew.xls (full value rewrite).
"""
from __future__ import print_function
import os
import xlrd
import xlwt

BASE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(BASE, "ReportCombinedNew.xls")
OUT = os.path.join(BASE, "ReportCombinedNew.xls")
TSV = os.path.join(BASE, "fee-daily-monthly.tsv")
NOTES = os.path.join(BASE, "RECONSTRUCTION-NOTES.txt")

# sheet col: 0 ADMIN, 1 Year, 2=Jan ... 13=Dec, 14=YTD
JUL_COL = 8  # Jul Average
SEP_COL = 10


def trunc_int(x):
    if x is None:
        return 0
    if x < 0:
        return -int(-x)
    return int(x)


def parse_tsv(path):
    """src -> admin -> month -> trunc avgfee"""
    out = {"xreplace": {}, "alltot": {}}
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line or line.startswith("-") or line.startswith("src"):
                continue
            parts = [p.strip() for p in line.split("\t")]
            if len(parts) < 4:
                continue
            src = parts[0]
            if src not in out:
                continue
            try:
                month = int(float(parts[1]))
            except ValueError:
                continue
            admin = parts[2].strip()
            if not admin:
                continue
            avg = float(parts[3]) if parts[3] not in ("", "NULL") else 0.0
            out[src].setdefault(admin, {})[month] = trunc_int(avg)
    return out


def write_cell(ws, r, c, sh, sr, sc, override=None):
    if override is not None:
        ws.write(r, c, override)
        return
    v = sh.cell_value(sr, sc)
    ctype = sh.cell_type(sr, sc)
    if ctype == xlrd.XL_CELL_EMPTY:
        return
    if ctype == xlrd.XL_CELL_NUMBER:
        ws.write(r, c, v)
    elif ctype == xlrd.XL_CELL_BOOLEAN:
        ws.write(r, c, bool(v))
    else:
        ws.write(r, c, v if v is not None else "")


def fill_fee_sheet(sh, ws, monthly, label):
    """Copy sheet; fill Jul-Sep from monthly dict; recompute YTD and SUM row."""
    nrows, ncols = sh.nrows, sh.ncols
    month_vals = {}  # r -> list of 12 month ints
    is_sum = []
    admins = []

    for r in range(1, nrows):
        admin = str(sh.cell_value(r, 0)).strip()
        admins.append(admin)
        sum_row = admin.upper().startswith("MONTHLY SUM")
        is_sum.append(sum_row)
        months = []
        for m in range(1, 13):
            months.append(trunc_int(float(sh.cell_value(r, 1 + m) or 0)))
        if not sum_row:
            db = monthly.get(admin, {})
            for m in (7, 8, 9):
                if m in db:
                    months[m - 1] = db[m]
        month_vals[r] = months

    # Recompute MONTHLY SUM from member rows
    for r in range(1, nrows):
        if not is_sum[r - 1]:
            continue
        totals = [0] * 12
        for rr in range(1, nrows):
            if is_sum[rr - 1]:
                continue
            for i in range(12):
                totals[i] += month_vals[rr][i]
        month_vals[r] = totals

    # Write whole sheet once (Jul-Sep + YTD overridden)
    for c in range(ncols):
        write_cell(ws, 0, c, sh, 0, c)
    for r in range(1, nrows):
        months = month_vals[r]
        ytd = trunc_int(sum(months[:9]) / 9.0)
        for c in range(ncols):
            override = None
            if 2 <= c <= 13:
                override = months[c - 2]
            elif c == 14:
                override = ytd
            write_cell(ws, r, c, sh, r, c, override=override)

    # Spot print
    print("====", label, "====")
    for r in range(1, nrows):
        admin = admins[r - 1]
        if admin in ("ROGERS COM", "ABCCOM", "MONTHLY SUM") or admin.upper().startswith("MONTHLY"):
            m = month_vals[r]
            print("  %s Jul=%s Aug=%s Sep=%s YTD=%s" % (
                admin, m[6], m[7], m[8], trunc_int(sum(m[:9]) / 9.0)))
    return month_vals, admins


def copy_other(sh, ws):
    last_r = last_c = -1
    for r in range(sh.nrows):
        for c in range(sh.ncols):
            v = sh.cell_value(r, c)
            if v != "" and v is not None:
                last_r = max(last_r, r)
                last_c = max(last_c, c)
    for r in range(last_r + 1):
        for c in range(last_c + 1):
            write_cell(ws, r, c, sh, r, c)
    return last_r + 1, last_c + 1


def main():
    data = parse_tsv(TSV)
    print("xreplace admins", len(data["xreplace"]), "alltot admins", len(data["alltot"]))
    rb = xlrd.open_workbook(SRC)
    wb = xlwt.Workbook(encoding="utf-8")

    for name in rb.sheet_names():
        sh = rb.sheet_by_name(name)
        ws = wb.add_sheet(name[:31])
        if name == "t_feecalxreplace_report":
            fill_fee_sheet(sh, ws, data["xreplace"], "xreplace")
        elif name == "t_feecalalltot_report":
            fill_fee_sheet(sh, ws, data["alltot"], "alltot")
        else:
            rows, cols = copy_other(sh, ws)
            print("copied", name, rows, "x", cols)

    tmp = OUT + ".tmp"
    wb.save(tmp)
    if os.path.isfile(OUT):
        os.remove(OUT)
    os.rename(tmp, OUT)
    print("saved", OUT, "size", os.path.getsize(OUT))

    # verify
    vb = xlrd.open_workbook(OUT)
    for name in ("t_feecalalltot_report", "t_feecalxreplace_report"):
        sh = vb.sheet_by_name(name)
        print("VERIFY", name)
        # Rogers
        for r in range(1, sh.nrows):
            a = str(sh.cell_value(r, 0)).strip()
            if a in ("ROGERS COM", "MONTHLY SUM"):
                print(" ", a, "Jun", sh.cell_value(r, 7), "Jul", sh.cell_value(r, 8),
                      "Aug", sh.cell_value(r, 9), "Sep", sh.cell_value(r, 10),
                      "YTD", sh.cell_value(r, 14))
        # USWR still month 9
    uswr = vb.sheet_by_name("t_USWR1MTD_Report")
    months = sorted(set(int(uswr.cell_value(r, 1)) for r in range(1, uswr.nrows) if uswr.cell_value(r, 1) != ""))
    print("USWR1MTD months still", months)

    # notes append
    extra = """
Fee Jul-Sep (NOT guessed — from micsprod daily tables):
  t_feecalxreplace_report: AVG(txfee+rxfee) from dbo.t_feecalxreplace, trunc to int.
  t_feecalalltot_report: AVG(tstot+estot) from dbo.t_feecalalltot, trunc to int.
  Months filled: Jul, Aug, Sep 2026. Oct-Dec left 0.
  Jan-Jun cells unchanged. YTD Average = trunc(mean of Jan-Sep).
  MONTHLY SUM (xreplace) = sum of admin month columns.
"""
    if os.path.isfile(NOTES):
        with open(NOTES, "r", encoding="utf-8") as f:
            old = f.read()
        if "Fee Jul-Sep (NOT guessed" in old:
            old = old.split("Fee Jul-Sep (NOT guessed")[0].rstrip() + "\n"
        with open(NOTES, "w", encoding="utf-8") as f:
            f.write(old.rstrip() + "\n" + extra)
    print("notes updated")


if __name__ == "__main__":
    main()
