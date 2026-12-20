-- ============================================================
-- Shift and Attendance MIS - queries
-- All data is fictional.
--
-- Run from the repository root, after 01_schema.sql:
--     sqlite3 -header -column data/mis.db < sql/02_queries.sql
-- Every query below starts with the business question it answers.
-- ============================================================

-- Q1. How many people do we have in each department, split by shift?
SELECT department,
       SUM(CASE WHEN shift = 'A' THEN 1 ELSE 0 END) AS shift_a,
       SUM(CASE WHEN shift = 'B' THEN 1 ELSE 0 END) AS shift_b,
       SUM(CASE WHEN shift = 'C' THEN 1 ELSE 0 END) AS shift_c,
       COUNT(*)                                     AS total
FROM employees
GROUP BY department
ORDER BY total DESC;

-- Q2. What is the absenteeism percentage for each month?
--     Absent days / scheduled days, where scheduled = worked + absent.
--     Leave, LOP and Week Off days are not counted as scheduled.
WITH m AS (
    SELECT substr(date, 1, 7) AS month,
           SUM(CASE WHEN status IN ('Present', 'Late', 'Half Day', 'Absent') THEN 1 ELSE 0 END) AS scheduled,
           SUM(CASE WHEN status = 'Absent' THEN 1 ELSE 0 END)                                   AS absent
    FROM v_attendance
    GROUP BY 1
)
SELECT month, scheduled, absent,
       ROUND(absent * 100.0 / scheduled, 2) AS absenteeism_pct
FROM m
ORDER BY month;

-- Q3. Who has the most late marks, and how late are they on average?
SELECT a.emp_id, e.name, e.department, a.shift,
       COUNT(*)                       AS late_marks,
       ROUND(AVG(a.minutes_late), 1)  AS avg_minutes_late
FROM v_attendance a
JOIN employees e ON e.emp_id = a.emp_id
WHERE a.late_mark = 1
GROUP BY a.emp_id
ORDER BY late_marks DESC, avg_minutes_late DESC
LIMIT 10;

-- Q4. How much overtime is being worked, by department and by employee?
SELECT e.department,
       COUNT(DISTINCT a.emp_id)        AS employees_with_ot,
       ROUND(SUM(a.ot_hours), 2)       AS ot_hours
FROM v_attendance a
JOIN employees e ON e.emp_id = a.emp_id
WHERE a.ot_hours > 0
GROUP BY e.department
ORDER BY ot_hours DESC;

-- Q5. Which employees have taken no approved leave at all?
SELECT e.emp_id, e.name, e.department
FROM employees e
LEFT JOIN leave_requests l
       ON l.emp_id = e.emp_id AND l.approved = 'Yes'
WHERE l.emp_id IS NULL
ORDER BY e.department, e.name;

-- Q6. What does each department cost in wages for a month,
--     after absence deductions and overtime pay?
WITH worked AS (
    SELECT emp_id,
           SUM(CASE WHEN status IN ('Present', 'Late') THEN 1 ELSE 0 END) AS present_days,
           SUM(CASE WHEN status = 'Absent' THEN 1 ELSE 0 END)             AS absent_days,
           SUM(CASE WHEN status = 'Half Day' THEN 1 ELSE 0 END)           AS half_days,
           ROUND(SUM(ot_hours), 2)                                        AS ot_hours
    FROM v_attendance
    WHERE substr(date, 1, 7) = '2026-11'
    GROUP BY emp_id
),
lop AS (
    SELECT emp_id, SUM(days) AS lop_days
    FROM leave_requests
    WHERE approved = 'Yes' AND leave_type = 'Loss of Pay'
      AND substr(start_date, 1, 7) = '2026-11'
    GROUP BY emp_id
),
pay AS (
    SELECT e.department, e.monthly_wage,
           ROUND(e.monthly_wage / 26.0, 2) AS per_day,
           w.absent_days,
           COALESCE(l.lop_days, 0)         AS lop_days,
           w.half_days,
           w.ot_hours
    FROM employees e
    JOIN worked w ON w.emp_id = e.emp_id
    LEFT JOIN lop l ON l.emp_id = e.emp_id
)
SELECT department,
       COUNT(*)                                                       AS employees,
       ROUND(SUM(monthly_wage), 2)                                    AS base_wage,
       ROUND(SUM(ROUND(per_day * (absent_days + lop_days)
                       + per_day * 0.5 * half_days, 2)), 2)           AS deductions,
       ROUND(SUM(ROUND(ot_hours * per_day / 8 * 1.5, 2)), 2)         AS ot_pay,
       ROUND(SUM(monthly_wage)
             - SUM(ROUND(per_day * (absent_days + lop_days)
                         + per_day * 0.5 * half_days, 2))
             + SUM(ROUND(ot_hours * per_day / 8 * 1.5, 2)), 2)        AS net_wage
FROM pay
GROUP BY department
ORDER BY net_wage DESC;

-- Q7. Which days and shifts were short of people?
--     Scheduled comes from the weekly roster, present from attendance.
WITH scheduled AS (
    SELECT date(a.date) AS day,
           r.shift,
           COUNT(*)     AS scheduled_people
    FROM (SELECT DISTINCT date FROM attendance
          WHERE strftime('%w', date) <> '0') a          -- Sundays are week off
    JOIN roster r
      ON r.week_start = date(a.date, 'weekday 0', '-6 days')
    GROUP BY day, r.shift
),
present AS (
    SELECT date AS day, shift, COUNT(*) AS present_people
    FROM v_attendance
    WHERE status IN ('Present', 'Late', 'Half Day')
    GROUP BY date, shift
)
SELECT s.day, s.shift, s.scheduled_people,
       COALESCE(p.present_people, 0) AS present_people,
       s.scheduled_people - COALESCE(p.present_people, 0) AS shortfall
FROM scheduled s
LEFT JOIN present p ON p.day = s.day AND p.shift = s.shift
WHERE s.scheduled_people - COALESCE(p.present_people, 0) > 3
ORDER BY shortfall DESC, s.day
LIMIT 15;

-- Q8. Do approved leave days and absent days ever overlap?
--     They should not: a day on approved leave is recorded as Leave or LOP,
--     not as Absent. Each figure comes from its own subquery so the join
--     cannot multiply rows.
SELECT e.emp_id, e.name,
       COALESCE(lv.approved_leave_days, 0) AS approved_leave_days,
       COALESCE(ab.absent_days, 0)         AS absent_days,
       COALESCE(ab.leave_marked_days, 0)   AS leave_marked_days
FROM employees e
LEFT JOIN (
    SELECT emp_id, SUM(days) AS approved_leave_days
    FROM leave_requests
    WHERE approved = 'Yes'
    GROUP BY emp_id
) lv ON lv.emp_id = e.emp_id
LEFT JOIN (
    SELECT emp_id,
           SUM(CASE WHEN status = 'Absent' THEN 1 ELSE 0 END)          AS absent_days,
           SUM(CASE WHEN status IN ('Leave', 'LOP') THEN 1 ELSE 0 END) AS leave_marked_days
    FROM v_attendance
    GROUP BY emp_id
) ab ON ab.emp_id = e.emp_id
WHERE COALESCE(ab.absent_days, 0) > 0
ORDER BY absent_days DESC
LIMIT 10;

-- Q9. How do late marks and overtime move week by week?
SELECT date(date, 'weekday 0', '-6 days') AS week_start,
       SUM(late_mark)                     AS late_marks,
       ROUND(SUM(ot_hours), 2)            AS ot_hours,
       SUM(CASE WHEN status = 'Half Day' THEN 1 ELSE 0 END) AS half_days
FROM v_attendance
GROUP BY week_start
ORDER BY week_start;

-- Q10. Which employees need a conversation about attendance in November?
SELECT a.emp_id, e.name, e.department,
       SUM(CASE WHEN a.status = 'Absent' THEN 1 ELSE 0 END)   AS absent_days,
       SUM(a.late_mark)                                       AS late_marks,
       SUM(CASE WHEN a.status = 'Half Day' THEN 1 ELSE 0 END) AS half_days
FROM v_attendance a
JOIN employees e ON e.emp_id = a.emp_id
WHERE substr(a.date, 1, 7) = '2026-11'
GROUP BY a.emp_id
HAVING absent_days >= 3 OR late_marks >= 8
ORDER BY absent_days DESC, late_marks DESC;

-- Q11. Control totals. These should match the Excel dashboard:
--      scheduled 4634, absent 318, late marks 1078, OT 2457.90,
--      net wage 3,809,807.90 for Sep-Nov 2026.
SELECT COUNT(*)                                                      AS attendance_rows,
       SUM(CASE WHEN status IN ('Present', 'Late', 'Half Day', 'Absent') THEN 1 ELSE 0 END) AS scheduled_days,
       SUM(CASE WHEN status = 'Absent' THEN 1 ELSE 0 END)            AS absent_days,
       SUM(late_mark)                                                AS late_marks,
       ROUND(SUM(ot_hours), 2)                                       AS ot_hours
FROM v_attendance;
