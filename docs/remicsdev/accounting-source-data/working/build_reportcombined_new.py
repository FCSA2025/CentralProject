# -*- coding: utf-8 -*-
"""Build a clean ReportCombinedNew.xls (full rewrite, not xlutils patch).

Copies every sheet from the working reconstructed workbook by VALUE into a
brand-new xlwt workbook so Excel sheet dimensions include all USWR months.
"""
from __future__ import print_function
import os
import xlrd
import xlwt

BASE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(BASE, "ReportCombinedOct2026-reconstructed.xls")
OUT = os.path.join(BASE, "ReportCombinedNew.xls")


def copy_sheet_values(rb, wb_out, sheet_name):
    sh = rb.sheet_by_name(sheet_name)
    ws = wb_out.add_sheet(sheet_name[:31])
    # Only write non-empty trailing trim: find last used row/col
    last_r = -1
    last_c = -1
    for r in range(sh.nrows):
        for c in range(sh.ncols):
            v = sh.cell_value(r, c)
            if v != "" and v is not None:
                last_r = max(last_r, r)
                last_c = max(last_c, c)
    if last_r < 0:
        return 0, 0
    for r in range(last_r + 1):
        for c in range(last_c + 1):
            v = sh.cell_value(r, c)
            ctype = sh.cell_type(r, c)
            if ctype == xlrd.XL_CELL_EMPTY:
                continue
            if ctype == xlrd.XL_CELL_DATE:
                # write as number; Excel date mode from datemode
                ws.write(r, c, v)
            elif ctype == xlrd.XL_CELL_NUMBER:
                ws.write(r, c, v)
            elif ctype == xlrd.XL_CELL_BOOLEAN:
                ws.write(r, c, bool(v))
            else:
                ws.write(r, c, v if v is not None else "")
    return last_r + 1, last_c + 1


def main():
    if not os.path.isfile(SRC):
        raise SystemExit("Missing source: %s" % SRC)
    # Read WITHOUT formatting_info so blank padded rows from prior clear
    # are less likely; still trim by non-empty cells.
    rb = xlrd.open_workbook(SRC)
    print("source sheets:", rb.sheet_names())

    sh = rb.sheet_by_name("t_USWR1MTD_Report")
    months = sorted(
        set(int(sh.cell_value(r, 1)) for r in range(1, sh.nrows) if sh.cell_value(r, 1) != "")
    )
    print("source USWR1MTD months before rewrite:", months, "nrows", sh.nrows)

    wb_out = xlwt.Workbook(encoding="utf-8")
    for name in rb.sheet_names():
        rows, cols = copy_sheet_values(rb, wb_out, name)
        print("wrote %-28s %d x %d" % (name, rows, cols))

    if os.path.isfile(OUT):
        os.remove(OUT)
    wb_out.save(OUT)
    print("saved", OUT, "size", os.path.getsize(OUT))

    # Verify new file
    vb = xlrd.open_workbook(OUT)
    sh = vb.sheet_by_name("t_USWR1MTD_Report")
    months = sorted(
        set(int(sh.cell_value(r, 1)) for r in range(1, sh.nrows) if sh.cell_value(r, 1) != "")
    )
    print("VERIFY ReportCombinedNew t_USWR1MTD_Report:")
    print("  nrows", sh.nrows, "ncols", sh.ncols)
    print("  months", months)
    print("  row1", [sh.cell_value(1, c) for c in range(5)])
    # find first month-9 row
    for r in range(1, sh.nrows):
        if sh.cell_value(r, 1) == 9 and str(sh.cell_value(r, 4)).strip() == "ROGERS COM":
            print("  Rogers Sep mdb", sh.cell_value(r, 6), "web", sh.cell_value(r, 10))
            break
    print("  last row", [sh.cell_value(sh.nrows - 1, c) for c in range(5)])


if __name__ == "__main__":
    main()
