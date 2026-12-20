# Shift and Attendance MIS

A small MIS toolkit for a 60-person operation that runs three shifts (A 06:00-14:00, B 14:00-22:00, C 22:00-06:00) across four departments. It turns raw punch-in and punch-out data into the numbers a manager asks for: who is absent, who is late, how much overtime is being paid, and what the wage bill is after deductions.

The same data is used twice: once in an Excel workbook with live formulas, and once in SQLite. Both give the same totals, so the dashboard, the wage summary and the SQL queries can be checked against each other.

**All data in this project is fictional.** The 60 employees, their punches, leave and wages were generated for demonstration. No real person or company data is used.

## Business questions it answers

1. How many people work in each department, split by shift?
2. What is the absenteeism percentage for each month?
3. Which employees have the most late marks, and how late are they on average?
4. How much overtime is being worked, by department?
5. Which employees have taken no leave at all?
6. What does each department cost in wages, after absence deductions and overtime pay?
7. Which days and shifts were short of people?
8. Do approved leave days and absent days ever overlap? (They should not.)
9. How do late marks and overtime move week by week?
10. Which employees need a conversation about attendance this month?

## Data model

```
employees (60 rows)          one row per employee
  emp_id, name, department, shift, date_joined, monthly_wage

shifts (3 rows)              shift master: start and end time
  shift, start_time, end_time

roster (840 rows)            which shift each employee works in a given week
  week_start (Monday), emp_id, shift

attendance (5,460 rows)      one row per employee per calendar day, 1 Sep to 30 Nov 2026
  date, emp_id, shift, punch_in, punch_out, status
  status: Present | Late | Half Day | Absent | Leave | LOP | Week Off

leave_requests (48 rows)     one row per leave request
  leave_id, emp_id, leave_type, start_date, end_date, days, approved
  leave_type: Sick Leave | Casual Leave | Earned Leave | Loss of Pay
```

Relationships: every `attendance`, `roster` and `leave_requests` row belongs to one employee. Attendance also points to `shifts` for the start time used in the late-mark rule.

Rules used everywhere, in both the workbook and the SQL:

| Measure | Rule |
|---|---|
| Hours worked | punch out minus punch in; night shift C is wrapped past midnight |
| Late mark | punch in more than 10 minutes after the shift start |
| Overtime | hours above 8 on a day marked Present or Late |
| Scheduled days | Present + Late + Half Day + Absent. Leave, LOP and Week Off are not counted |
| Absenteeism % | Absent days / scheduled days |
| Per day rate | monthly wage / 26 |
| Absence deduction | per day rate x (absent days + LOP days) + half of per day rate x half days |
| Overtime pay | overtime hours x (per day rate / 8) x 1.5 |

## Files

```
.
├── data/
│   ├── Shift_Attendance_MIS.xlsx    Excel workbook with live formulas
│   └── csv/                         the same data as CSV, used to load SQLite
│       ├── employees.csv
│       ├── roster.csv
│       ├── attendance.csv
│       └── leave.csv
├── sql/
│   ├── 01_schema.sql                tables, data load, and the v_attendance view
│   └── 02_queries.sql               11 queries, each with the question it answers
├── docs/
│   └── interview_sheet.md           one-page explanation for an interview
└── README.md
```

## The Excel workbook

Six sheets, and every calculated cell is a formula, not a typed number:

- **Employees** - the 60 staff, their department, shift, joining date and monthly wage.
- **Roster** - week by week, which shift each employee is on.
- **Attendance** - the daily punches. Hours worked, late mark and overtime are calculated per row with `MOD`, `ROUND` and `IF`.
- **Leave** - leave requests, with approved or not.
- **WageSummary** - 60 employees x 3 months. Present days, absent days, half days, late marks and overtime come from `COUNTIFS` and `SUMIFS` against Attendance; leave days come from `SUMIFS` against Leave. Net wage is gross wage minus absence deduction plus overtime pay.
- **Dashboard** - headcount by department and shift, absenteeism percentage, late marks, overtime hours, total wage cost, month-wise figures and a column chart.

Change a punch time in Attendance and the wage summary and dashboard move with it. That is the point of the workbook: it shows the logic, not just the answer.

## How to run the SQL

You need the `sqlite3` command line tool. From the folder that contains `data/`:

```bash
sqlite3 data/mis.db < sql/01_schema.sql
sqlite3 -header -column data/mis.db < sql/02_queries.sql
```

`01_schema.sql` creates the tables, loads the CSVs from `data/csv/`, and builds a view called `v_attendance` that adds hours worked, minutes late, late mark and overtime to every attendance row. `02_queries.sql` runs the 11 queries, one after another.

To run a single query:

```bash
sqlite3 -header -column data/mis.db "SELECT * FROM v_attendance LIMIT 5;"
```

## Headline numbers (1 Sep to 30 Nov 2026)

| Measure | Value |
|---|---|
| Employees | 60 (Operations 22, Warehouse 18, Customer Support 12, Admin 8) |
| Shift split | A 20, B 20, C 20 |
| Scheduled days | 4,634 |
| Absent days | 318 |
| Absenteeism | 6.86% (Sep 7.16%, Oct 6.34%, Nov 7.12%) |
| Late marks | 1,078 |
| Overtime hours | 2,457.90 |
| Base monthly wage bill | Rs 12,64,000 |
| Net wage cost, three months | Rs 38,09,807.90 |
| Average net wage per employee-month | Rs 21,166 |

Query 11 in `02_queries.sql` returns the control totals. They match the Excel dashboard exactly.

## Assumptions

- Sunday is a week off for everyone. Public holidays are not modelled.
- The month has 26 working days for wage calculation, which is common in shops and establishments in Kerala.
- Overtime is paid at 1.5 times the normal hourly rate.
- Sick, casual and earned leave are paid; loss of pay is not.
- Late arrival does not cut pay in this model. It is tracked and reported separately, which is how most operations teams use it.

## What this project does not do

- It does not connect to a payroll system or a biometric device. The punches are a CSV.
- It does not handle payroll rules such as PF, ESI, professional tax or statutory bonus.
- It is not a Power BI model. The dashboard is plain Excel formulas and one chart, which is what the workbook is meant to show.
