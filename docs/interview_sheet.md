# Shift and Attendance MIS - interview sheet

## The 60-second version

"I built a shift and attendance MIS for a fictional 60-person operation that runs three shifts. It takes daily punch-in and punch-out data for three months and turns it into the numbers a manager needs: who was absent, who was late, how much overtime was paid, and what each department costs in wages after deductions.

I did it twice with the same data. First in Excel, where every calculated cell is a formula - COUNTIFS and SUMIFS pull present days, absent days and overtime from the attendance sheet into a wage summary, and a dashboard rolls it up. Then in SQLite, where I wrote the schema, loaded the same data from CSV, and wrote eleven queries for the same business questions.

The two give the same totals: 6.86% absenteeism, 1,078 late marks, 2,457.9 overtime hours, and about 38 lakh rupees of net wage across the three months. I built it that way on purpose, because the usual failure in this kind of report is that two numbers on the same page disagree."

## Five questions they may ask

**1. How did you start?**
I wrote down the questions first, not the tables. Then I designed four tables around them: employees, roster, attendance, leave. Attendance is one row per employee per day, with a status of Present, Late, Half Day, Absent, Leave, LOP or Week Off. Once that was fixed, the formulas and queries were straightforward.

**2. How did you calculate absenteeism?**
Absent days divided by scheduled days, where scheduled is Present plus Late plus Half Day plus Absent. I left out leave, loss of pay and week off, because those days were not expected work. If you count them, the percentage drops and hides the real problem. September was 7.16%, October 6.34%, November 7.12%.

**3. Night shift ends at 6 in the morning. How did you handle that?**
In Excel, punch out minus punch in is negative for the C shift, so I used MOD with 1 to wrap it back: `MOD(punch_out - punch_in, 1) * 24`. In SQL the same idea, with an extra 24 hours added when the difference comes out negative. Without that, every night shift would show a negative number of hours and no overtime.

**4. How would you tell a manager which shift is short of people?**
I join the roster to attendance: for each date and shift, how many were rostered against how many actually turned up. Query 7 returns the days with the biggest gap. The worst one in this data is 4 September on shift B, where 13 of 20 turned up.

**5. The manager says the wage total is wrong. What do you do?**
I would not start changing formulas. I would take one employee for one month and trace it by hand: attendance rows, then the COUNTIFS result, then the per day rate, then the deduction and overtime pay. Then I would check the control totals - query 11 returns the same figures as the dashboard, so if they match, the data is consistent and the argument is about a rule, not a bug. That is usually the answer: a different definition of per day rate, or leave that should have been paid.

**6. What would you add if this were live?**
A connection to the biometric export so the attendance sheet refreshes itself, a weekly late-mark report by team, and a leave balance column so approved leave is checked against entitlement. All three are small additions to the same model.

## Two limitations to say out loud

1. **The data is fictional.** I generated 60 employees and three months of punches so I could build and test the logic. The structure is the same as a real export, but none of the people or numbers are real.
2. **There is no payroll integration.** The workbook calculates wage cost from attendance and leave, but it does not connect to a payroll system and does not handle PF, ESI, professional tax or bonus. In a real job those would come from the payroll software, and this report would feed it rather than replace it.
