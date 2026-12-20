-- ============================================================
-- Shift and Attendance MIS - schema and data load (SQLite)
-- All data is fictional.
--
-- Run from the repository root:
--     sqlite3 data/mis.db < sql/01_schema.sql
--     sqlite3 data/mis.db < sql/02_queries.sql
-- The .import paths below are relative to the repository root,
-- so run the sqlite3 command from the folder that holds data/.
-- ============================================================

PRAGMA foreign_keys = ON;

DROP TABLE IF EXISTS attendance;
DROP TABLE IF EXISTS leave_requests;
DROP TABLE IF EXISTS roster;
DROP TABLE IF EXISTS employees;
DROP TABLE IF EXISTS shifts;

-- Shift master: the three shifts and their scheduled start/end.
CREATE TABLE shifts (
    shift      TEXT PRIMARY KEY,          -- A, B, C
    start_time TEXT NOT NULL,             -- 'HH:MM', 24-hour
    end_time   TEXT NOT NULL
);

INSERT INTO shifts VALUES
    ('A', '06:00', '14:00'),
    ('B', '14:00', '22:00'),
    ('C', '22:00', '06:00');             -- C runs overnight

-- One row per employee. shift = the employee's usual shift.
CREATE TABLE employees (
    emp_id        TEXT PRIMARY KEY,
    name          TEXT NOT NULL,
    department    TEXT NOT NULL,
    shift         TEXT NOT NULL REFERENCES shifts(shift),
    date_joined   TEXT NOT NULL,          -- 'YYYY-MM-DD'
    monthly_wage  REAL NOT NULL           -- gross monthly wage in INR
);

-- Weekly roster: which shift each employee works in a given week.
-- week_start is the Monday that begins the week.
CREATE TABLE roster (
    week_start TEXT NOT NULL,
    emp_id     TEXT NOT NULL REFERENCES employees(emp_id),
    shift      TEXT NOT NULL REFERENCES shifts(shift),
    PRIMARY KEY (week_start, emp_id)
);

-- One row per employee per calendar day.
-- status: Present | Late | Half Day | Absent | Leave | LOP | Week Off
-- Leave, LOP and Week Off rows have no punch times.
CREATE TABLE attendance (
    date      TEXT NOT NULL,
    emp_id    TEXT NOT NULL REFERENCES employees(emp_id),
    shift     TEXT NOT NULL REFERENCES shifts(shift),
    punch_in  TEXT,                       -- 'HH:MM' or NULL
    punch_out TEXT,                       -- 'HH:MM' or NULL
    status    TEXT NOT NULL
);

-- Leave requests. All requests start and end inside one month.
-- approved: 'Yes' or 'No'. Days counts calendar days in the request.
CREATE TABLE leave_requests (
    leave_id   TEXT PRIMARY KEY,
    emp_id     TEXT NOT NULL REFERENCES employees(emp_id),
    leave_type TEXT NOT NULL,             -- Sick Leave, Casual Leave, Earned Leave, Loss of Pay
    start_date TEXT NOT NULL,
    end_date   TEXT NOT NULL,
    days       INTEGER NOT NULL,
    approved   TEXT NOT NULL
);

-- ------------------------------------------------------------
-- Load the CSV extracts (paths are relative to the repo root)
-- ------------------------------------------------------------
.mode csv
.import --skip 1 data/csv/employees.csv employees
.import --skip 1 data/csv/roster.csv roster
.import --skip 1 data/csv/attendance.csv attendance
.import --skip 1 data/csv/leave.csv leave_requests

CREATE INDEX idx_att_emp_date ON attendance(emp_id, date);
CREATE INDEX idx_att_date ON attendance(date);
CREATE INDEX idx_leave_emp ON leave_requests(emp_id);

-- ------------------------------------------------------------
-- Derived measures, calculated once so every query uses the
-- same rules as the Excel workbook.
--   minutes_late : minutes after shift start (negative = early)
--   late_mark    : 1 when more than 10 minutes late
--   hours_worked : punch out minus punch in, overnight shifts wrapped
--   ot_hours     : hours above 8 on a worked day, rounded to 2 decimals
-- ------------------------------------------------------------
DROP VIEW IF EXISTS v_attendance;
CREATE VIEW v_attendance AS
SELECT
    date,
    emp_id,
    department,
    shift,
    status,
    punch_in,
    punch_out,
    ROUND(CASE WHEN raw_hours IS NULL THEN 0
               WHEN raw_hours < 0 THEN raw_hours + 24
               ELSE raw_hours END, 2) AS hours_worked,
    CASE WHEN punch_in IS NULL THEN NULL
         ELSE CAST(ROUND((CASE WHEN minutes_after_start >= 720 THEN minutes_after_start - 1440 WHEN minutes_after_start <= -720 THEN minutes_after_start + 1440 ELSE minutes_after_start END)) AS INTEGER)
    END AS minutes_late,
    CASE WHEN punch_in IS NULL THEN 0
         WHEN (CASE WHEN minutes_after_start >= 720 THEN minutes_after_start - 1440 WHEN minutes_after_start <= -720 THEN minutes_after_start + 1440 ELSE minutes_after_start END) > 10 THEN 1
         ELSE 0 END AS late_mark,
    CASE WHEN status IN ('Present', 'Late')
          AND (CASE WHEN raw_hours < 0 THEN raw_hours + 24 ELSE raw_hours END) > 8
         THEN ROUND((CASE WHEN raw_hours < 0 THEN raw_hours + 24 ELSE raw_hours END) - 8, 2)
         ELSE 0 END AS ot_hours
FROM (
    SELECT
        a.date,
        a.emp_id,
        e.department,
        a.shift,
        a.status,
        a.punch_in,
        a.punch_out,
        CASE WHEN a.punch_in IS NULL OR a.punch_out IS NULL THEN NULL
             ELSE (julianday(a.date || ' ' || a.punch_out)
                   - julianday(a.date || ' ' || a.punch_in)) * 24 END AS raw_hours,
        CASE WHEN a.punch_in IS NULL THEN NULL
             ELSE (strftime('%H', a.punch_in) * 60 + strftime('%M', a.punch_in))
                  - (strftime('%H', s.start_time) * 60 + strftime('%M', s.start_time)) END AS minutes_after_start
    FROM attendance a
    JOIN employees e ON e.emp_id = a.emp_id
    JOIN shifts s ON s.shift = a.shift
);
