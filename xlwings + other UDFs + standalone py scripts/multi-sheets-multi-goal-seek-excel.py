import xlwings as xw

# === CONFIG ===
FILE_PATH = r"D:\DGB Personal Data\personal\DGB investments New.xlsm"
SHEET_NAME = "Shares"

# (Set Cell, Target Value Cell, By Changing Cell)
# NOTE: Excel file must be OPEN before running this script
GOAL_SEEK_MAP = [
    ("Shares", "U113", "S113", "U109"),
    ("Shares", "U120", "S120", "U115"),
    ("Shares", "U125", "S125", "U122"),
    ("Shares", "U134", "S134", "U127"),
    ("Shares", "U139", "S139", "U136"),
    ("Shares", "U146", "S146", "U141"),
    ("Shares", "U151", "S151", "U148"),
    ("Shares", "U156", "S156", "U153"),
    ("Shares", "U161", "S161", "U158"),
    ("Shares", "U166", "S166", "U163"),
    ("Shares", "U172", "S172", "U168"),
    ("Shares", "U177", "S177", "U174"),
    ("Juhi_Mutual_Funds", "R44", "P44", "P2"),
    ("Dhawal_Mutual_Funds", "R70", "Q70", "P1"),
    ("Bina_Mutual_Funds", "T123", "R123", "S1"),
    ("Shares", "Q40", "S28", "S33"),
    ("Shares", "Q102", "L102", "Q54"),
    ("Shares", "R102", "R103", "Q53"),

]

def run_goal_seek():
    wb = xw.Book(FILE_PATH)
    # Validate all sheet names upfront
    actual_sheets = [s.name for s in wb.sheets]
    map_sheets = set(sheet_name for sheet_name, *_ in GOAL_SEEK_MAP)
    invalid = map_sheets - set(actual_sheets)
    if invalid:
        print(f"ERROR: These sheet names don't exist in the workbook: {invalid}")
        print(f"Available sheets: {actual_sheets}")
        return  # stop before doing anything
    for sheet_name, set_cell, target_cell, change_cell in GOAL_SEEK_MAP:  # unpack 4 values now
        ws = wb.sheets[sheet_name]                                          # get sheet per row
        wb.app.calculate()
        target_value = ws.range(target_cell).value
        print(f"[{sheet_name}] Goal Seek: {set_cell} → {target_value} by changing {change_cell}")
        ws.range(set_cell).api.GoalSeek(
            Goal=target_value,
            ChangingCell=ws.range(change_cell).api
        )
        wb.app.calculate()
        result = ws.range(set_cell).value
        print(f"  Result: {set_cell} = {result} (target was {target_value})")

    wb.save()
    print("Done!")
if __name__ == "__main__":
    run_goal_seek()
