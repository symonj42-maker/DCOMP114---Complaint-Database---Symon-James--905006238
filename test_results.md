# Database testing results

Run `sql/04_queries_and_tests.sql` in pgAdmin on a fresh database (scripts 01 to 03 first). Fill in the result column and add a screenshot of the Messages tab as `docs/screenshots/tests.png`.

Tested by:Symon James  Date: 3/12/26  PostgreSQL 

## Rule tests 

| Test | What it checks | Expected | Result |
|---|---|---|---|
| C1 | Resolved to In Progress is refused | PASS | [ ] |
| C2 | Roads officer cannot take a Water complaint | PASS | [ ] |
| C3 | Unassigned officer cannot change a status | PASS | [ ] |
| C4 | Invalid phone number is rejected | PASS | [ ] |
| C5 | Road complaint without severity is rejected | PASS | [ ] |
| C6 | History rows cannot be edited | PASS | [ ] |
| C7 | A citizen cannot be assigned as an officer | PASS | [ ] |

## Transaction tests 

| Test | Expected | Result |
|---|---|---|
| D1 ROLLBACK removes the temporary complaint | Count after rollback equals count before | [ ] |
| D2 COMMIT keeps the assignment and status change | Complaint 8 is In Progress with an officer | [ ] |
| D3 Admin delete then ROLLBACK | Complaint 3 still exists afterwards | [ ] |


