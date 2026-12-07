# Citizen Complaint System: PostgreSQL Database

Backend database for the Citizen Complaint System, submitted for DCOMP 114 Database Systems at Limkokwing University of Creative Technology, Sierra Leone. It is the joint project with PROG211 OOP 1: the Python/PyQt6 application in the companion repository stores and reads all of its data here.

Application repository (PROG211): [prog211-complaint-system]([link to application repository])
Team: symon james
 collaborator: MR Jelil

![Physical model](docs/physical_model.png)

## What is in this repository

| Brief requirement | Where |
|---|---|
| Physical model | `docs/physical_model.png` |
| Script to create the database and tables | `sql/01_schema.sql` |
| Views, indexes, stored procedures, triggers | `sql/02_advanced.sql` |
| Sample data | `sql/03_sample_data.sql` |
| SQL queries used in the project | `sql/04_queries_and_tests.sql` |
| Database testing results | `sql/04_queries_and_tests.sql` and [`docs/test_results.md`](docs/test_results.md) |
| README | This file |


## Setup

1. Install PostgreSQL 12 or newer.
2. Create the database (once, while connected to `postgres`):

   ```sql
   CREATE DATABASE "complaint_db;";
   ```

3. Connect to `complaint_db;` and run the scripts in `sql/` in this order:
   - pgAdmin: open each file in the Query Tool and press F5: 01, 02, 03, then 04.
   - psql: from the repository root, run `psql -U postgres -d "Complaint system" -f run_all.sql`

> `01_schema.sql` drops and recreates every table, so running it again resets all data.

## Database design

| Table | Holds |
|---|---|
| `departments` | Roads, Water, Electricity, Administration |
| `categories` | Complaint categories and the department that handles each |
| `statuses`, `status_transitions` | The valid statuses and which moves between them are allowed |
| `users` | Citizens, officers and admins (the `role` column tells them apart) |
| `complaints` | Each complaint, with category-specific details (severity, households affected, outage) |
| `complaint_history` | Every status a complaint has had |
| `notifications` | Messages for citizens |
| `complaint_audit` | Record of deleted complaints |

The design is in 3NF: department, category and status facts are stored once in their own tables, so no column depends on another non-key column. The category-specific columns on `complaints` depend directly on the complaint's key, and CHECK constraints make sure the right ones are filled in.

## Main features

- Constraints: phone number format, non-empty names and titles, role-specific fields, category-specific fields.
- Indexes: on status, citizen, officer, category, creation date, history and unread notifications.
- Functions:`fn_get_priority`, `fn_open_complaints`, `fn_submit_complaint`.
- Stored procedures:`sp_assign_complaint`, `sp_change_status`, `sp_delete_complaint`.
- Triggers: valid status moves and department matching, deletion audit, read-only history.
- Views: `vw_complaint_details`, `vw_department_workload`, `vw_officer_caseload`, `vw_unassigned_complaints`.
- Transactions: `BEGIN`, `COMMIT` and `ROLLBACK` examples in `sql/04_queries_and_tests.sql`.

## How it supports the OOP application

| Python (`complaint_core.py`) | Database |
|---|---|
| `Citizen`, `Officer`, `Admin` | `users` (role column) |
| `RoadComplaint`, `WaterComplaint`, `ElectricityComplaint` | `complaints` (category column) |
| `Complaint.history` | `complaint_history` |
| `Notifiable.inbox` | `notifications` |
| `ALLOWED_TRANSITIONS` | `status_transitions` |
| `get_priority()` | `fn_get_priority()` |

`database.py` in the application repository uses psycopg2 to save objects to these tables and rebuild objects when loading. The app writes history and notification rows itself, so the triggers only enforce rules and do not duplicate those rows.

## Testing

Run `sql/04_queries_and_tests.sql`. Tests C1 to C7 print `PASS` in the Messages tab when each rule blocks invalid data. Record your results in [`docs/test_results.md`](docs/test_results.md).

## License

MIT License. See `LICENSE`.
