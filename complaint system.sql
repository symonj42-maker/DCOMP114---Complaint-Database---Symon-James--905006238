-- student name:Symon james
-- student ID:905006238
-- module title: database systems 

-- Citizen Complaint System - PostgreSQL backend (DCOMP 114 + PROG211)
--Normalisation (up to 3NF)
--   1NF  every column is atomic; no repeating groups.
--   2NF  every table has a single-column key, so no partial dependency.
--   3NF  department, category and status facts live in their own tables
--        (departments, categories, statuses). Non-key columns depend
--        only on their own table's key, with no transitive dependency
--        such as complaint -> category -> department.
-- 1.Schema
DROP VIEW  IF EXISTS vw_unassigned_complaints;
DROP VIEW  IF EXISTS vw_officer_caseload;
DROP VIEW  IF EXISTS vw_department_workload;
DROP VIEW  IF EXISTS vw_complaint_details;

DROP TABLE IF EXISTS complaint_audit       CASCADE;
DROP TABLE IF EXISTS notifications         CASCADE;
DROP TABLE IF EXISTS complaint_history     CASCADE;
DROP TABLE IF EXISTS complaints            CASCADE;
DROP TABLE IF EXISTS users                 CASCADE;
DROP TABLE IF EXISTS status_transitions    CASCADE;
DROP TABLE IF EXISTS statuses              CASCADE;
DROP TABLE IF EXISTS categories            CASCADE;
DROP TABLE IF EXISTS departments           CASCADE;

-- departments
CREATE TABLE departments (
    department_id SERIAL      PRIMARY KEY,
    name          VARCHAR(50) NOT NULL UNIQUE
);

-- categories
CREATE TABLE categories (
    name          VARCHAR(12) PRIMARY KEY,
    department_id INTEGER     NOT NULL REFERENCES departments(department_id)
);

-- statuses
CREATE TABLE statuses (
    name       VARCHAR(12) PRIMARY KEY,
    sort_order SMALLINT    NOT NULL UNIQUE
);

-- status_transitions
CREATE TABLE status_transitions (
    from_status VARCHAR(12) NOT NULL REFERENCES statuses(name),
    to_status   VARCHAR(12) NOT NULL REFERENCES statuses(name),
    PRIMARY KEY (from_status, to_status),
    CHECK (from_status <> to_status)
);

-- users
CREATE TABLE users (
    user_id       SERIAL       PRIMARY KEY,
    name          VARCHAR(100) NOT NULL CHECK (length(trim(name)) > 0),
    phone         VARCHAR(20)  NOT NULL UNIQUE
                  CHECK (phone ~ '^\+?[0-9 -]{8,19}$'),
    role          VARCHAR(10)  NOT NULL
                  CHECK (role IN ('Citizen', 'Officer', 'Admin')),
    address       VARCHAR(200),                                   -- Citizens only
    department_id INTEGER REFERENCES departments(department_id), -- Officers/Admins
    created_at    TIMESTAMP    NOT NULL DEFAULT NOW(),

    CONSTRAINT role_fields_check CHECK (
        (role = 'Citizen' AND address IS NOT NULL AND department_id IS NULL)
        OR (role IN ('Officer', 'Admin') AND department_id IS NOT NULL)
    )
);

-- complaints
CREATE TABLE complaints (
    complaint_id        SERIAL       PRIMARY KEY,
    category            VARCHAR(12)  NOT NULL REFERENCES categories(name),
    title               VARCHAR(150) NOT NULL CHECK (length(trim(title)) >= 3),
    description         TEXT         NOT NULL CHECK (length(trim(description)) > 0),
    location            VARCHAR(200) NOT NULL,
    status              VARCHAR(12)  NOT NULL DEFAULT 'Submitted'
                        REFERENCES statuses(name),
    citizen_id          INTEGER      NOT NULL REFERENCES users(user_id) ON DELETE CASCADE,
    officer_id          INTEGER      REFERENCES users(user_id) ON DELETE SET NULL,
    created_at          TIMESTAMP    NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMP    NOT NULL DEFAULT NOW(),


    severity            SMALLINT CHECK (severity BETWEEN 1 AND 5),  -- Road
    households_affected INTEGER  CHECK (households_affected >= 0),  -- Water
    is_outage           BOOLEAN,                                    -- Electricity

    CONSTRAINT category_fields_check CHECK (
        (category = 'Road'           AND severity IS NOT NULL)
        OR (category = 'Water'       AND households_affected IS NOT NULL)
        OR (category = 'Electricity' AND is_outage IS NOT NULL)
    )
);

-- complaint_history
CREATE TABLE complaint_history (
    history_id   SERIAL      PRIMARY KEY,
    complaint_id INTEGER     NOT NULL REFERENCES complaints(complaint_id) ON DELETE CASCADE,
    status       VARCHAR(12) NOT NULL REFERENCES statuses(name),
    changed_by   INTEGER     REFERENCES users(user_id) ON DELETE SET NULL,
    changed_at   TIMESTAMP   NOT NULL DEFAULT NOW()
);

-- notifications
CREATE TABLE notifications (
    notification_id SERIAL    PRIMARY KEY,
    user_id         INTEGER   NOT NULL REFERENCES users(user_id) ON DELETE CASCADE,
    complaint_id    INTEGER   REFERENCES complaints(complaint_id) ON DELETE CASCADE,
    message         TEXT      NOT NULL,
    is_read         BOOLEAN   NOT NULL DEFAULT FALSE,
    created_at      TIMESTAMP NOT NULL DEFAULT NOW()
);

-- complaint_audit
CREATE TABLE complaint_audit (
    audit_id     SERIAL       PRIMARY KEY,
    complaint_id INTEGER      NOT NULL,
    category     VARCHAR(12)  NOT NULL,
    title        VARCHAR(150) NOT NULL,
    final_status VARCHAR(12)  NOT NULL,
    citizen_id   INTEGER      NOT NULL,
    deleted_at   TIMESTAMP    NOT NULL DEFAULT NOW()
);

-- data
INSERT INTO departments (name) VALUES
    ('Roads'), ('Water'), ('Electricity'), ('Administration');

INSERT INTO categories (name, department_id) VALUES
    ('Road',        (SELECT department_id FROM departments WHERE name = 'Roads')),
    ('Water',       (SELECT department_id FROM departments WHERE name = 'Water')),
    ('Electricity', (SELECT department_id FROM departments WHERE name = 'Electricity'));

INSERT INTO statuses (name, sort_order) VALUES
    ('Submitted', 1), ('In Progress', 2), ('Resolved', 3), ('Rejected', 4);

INSERT INTO status_transitions (from_status, to_status) VALUES
    ('Submitted',   'In Progress'),
    ('Submitted',   'Rejected'),
    ('In Progress', 'Resolved'),
    ('In Progress', 'Rejected');


-- 2 indexes, functions, stored procedures, triggers, views

-- INDEXES
CREATE INDEX idx_users_role            ON users (role);
CREATE INDEX idx_complaints_status     ON complaints (status);
CREATE INDEX idx_complaints_citizen    ON complaints (citizen_id);
CREATE INDEX idx_complaints_officer    ON complaints (officer_id) WHERE officer_id IS NOT NULL;
CREATE INDEX idx_complaints_category   ON complaints (category);
CREATE INDEX idx_complaints_created    ON complaints (created_at DESC);
CREATE INDEX idx_history_complaint     ON complaint_history (complaint_id, changed_at);
CREATE INDEX idx_notifications_unread  ON notifications (user_id) WHERE NOT is_read;

-- FUNCTIONS
CREATE OR REPLACE FUNCTION fn_get_priority(
    p_category   VARCHAR,
    p_severity   INTEGER,
    p_households INTEGER,
    p_is_outage  BOOLEAN
) RETURNS VARCHAR
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE p_category
        WHEN 'Road' THEN
            CASE WHEN p_severity >= 4 THEN 'High'
                 WHEN p_severity >= 2 THEN 'Medium'
                 ELSE 'Low' END
        WHEN 'Water' THEN
            CASE WHEN p_households >= 50 THEN 'High'
                 WHEN p_households >= 10 THEN 'Medium'
                 ELSE 'Low' END
        ELSE
            CASE WHEN p_is_outage THEN 'High' ELSE 'Low' END
    END
$$;


CREATE OR REPLACE FUNCTION fn_open_complaints(p_user_id INTEGER)
RETURNS INTEGER
LANGUAGE sql STABLE AS $$
    SELECT COUNT(*)::INTEGER
    FROM complaints
    WHERE citizen_id = p_user_id
      AND status IN ('Submitted', 'In Progress')
$$;


CREATE OR REPLACE FUNCTION fn_submit_complaint(
    p_citizen_id  INTEGER,
    p_category    VARCHAR,
    p_title       VARCHAR,
    p_description TEXT,
    p_location    VARCHAR,
    p_severity    INTEGER DEFAULT NULL,
    p_households  INTEGER DEFAULT NULL,
    p_is_outage   BOOLEAN DEFAULT NULL
) RETURNS INTEGER
LANGUAGE plpgsql AS $$
DECLARE
    v_id INTEGER;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users
                   WHERE user_id = p_citizen_id AND role = 'Citizen') THEN
        RAISE EXCEPTION 'User % is not a citizen.', p_citizen_id;
    END IF;

    INSERT INTO complaints (category, title, description, location,
                            citizen_id, severity, households_affected, is_outage)
    VALUES (p_category, p_title, p_description, p_location,
            p_citizen_id, p_severity, p_households, p_is_outage)
    RETURNING complaint_id INTO v_id;

    INSERT INTO complaint_history (complaint_id, status, changed_by)
    VALUES (v_id, 'Submitted', p_citizen_id);

    RETURN v_id;
END;
$$;

-- STORED PROCEDURES
CREATE OR REPLACE PROCEDURE sp_assign_complaint(
    p_complaint_id INTEGER,
    p_officer_id   INTEGER
)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE complaints SET officer_id = p_officer_id
    WHERE complaint_id = p_complaint_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Complaint % not found.', p_complaint_id;
    END IF;
END;
$$;


CREATE OR REPLACE PROCEDURE sp_change_status(
    p_complaint_id INTEGER,
    p_new_status   VARCHAR,
    p_officer_id   INTEGER
)
LANGUAGE plpgsql AS $$
DECLARE
    v_assigned INTEGER;
    v_citizen  INTEGER;
    v_role     VARCHAR;
BEGIN
    SELECT officer_id, citizen_id INTO v_assigned, v_citizen
    FROM complaints
    WHERE complaint_id = p_complaint_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Complaint % not found.', p_complaint_id;
    END IF;

    SELECT role INTO v_role FROM users WHERE user_id = p_officer_id;
    IF v_role IS NULL OR v_role = 'Citizen' THEN
        RAISE EXCEPTION 'User % is not an officer or admin.', p_officer_id;
    END IF;

    IF v_role <> 'Admin' AND v_assigned IS DISTINCT FROM p_officer_id THEN
        RAISE EXCEPTION 'Only the assigned officer or an Admin can change this status.';
    END IF;

    UPDATE complaints SET status = p_new_status
    WHERE complaint_id = p_complaint_id;          

    INSERT INTO complaint_history (complaint_id, status, changed_by)
    VALUES (p_complaint_id, p_new_status, p_officer_id);

    INSERT INTO notifications (user_id, complaint_id, message)
    VALUES (v_citizen, p_complaint_id,
            'Complaint #' || p_complaint_id || ' is now ' || p_new_status || '.');
END;
$$;


CREATE OR REPLACE PROCEDURE sp_delete_complaint(
    p_complaint_id INTEGER,
    p_admin_id     INTEGER
)
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM users
                   WHERE user_id = p_admin_id AND role = 'Admin') THEN
        RAISE EXCEPTION 'Only an Admin can delete complaints.';
    END IF;

    DELETE FROM complaints WHERE complaint_id = p_complaint_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Complaint % not found.', p_complaint_id;
    END IF;
END;
$$;

-- TRIGGERS
CREATE OR REPLACE FUNCTION fn_trg_validate_complaint()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_check        BOOLEAN;
    v_role         VARCHAR;
    v_officer_dept INTEGER;
    v_cat_dept     INTEGER;
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status <> 'Submitted' THEN
            RAISE EXCEPTION 'A new complaint must start as Submitted.';
        END IF;
        v_check := NEW.officer_id IS NOT NULL;
    ELSE
        IF NEW.status <> OLD.status AND NOT EXISTS (
            SELECT 1 FROM status_transitions
            WHERE from_status = OLD.status AND to_status = NEW.status) THEN
            RAISE EXCEPTION 'Cannot move a complaint from % to %.',
                OLD.status, NEW.status;
        END IF;
        v_check := NEW.officer_id IS NOT NULL
                   AND NEW.officer_id IS DISTINCT FROM OLD.officer_id;
        NEW.updated_at := NOW();
    END IF;

    IF v_check THEN
        SELECT role, department_id INTO v_role, v_officer_dept
        FROM users WHERE user_id = NEW.officer_id;

        IF v_role IS NULL OR v_role = 'Citizen' THEN
            RAISE EXCEPTION 'User % cannot be assigned to a complaint.', NEW.officer_id;
        END IF;

        SELECT department_id INTO v_cat_dept
        FROM categories WHERE name = NEW.category;

        IF v_role = 'Officer' AND v_officer_dept <> v_cat_dept THEN
            RAISE EXCEPTION 'This officer works in a different department than the % category.',
                NEW.category;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_complaint
BEFORE INSERT OR UPDATE ON complaints
FOR EACH ROW EXECUTE FUNCTION fn_trg_validate_complaint();


CREATE OR REPLACE FUNCTION fn_trg_audit_delete()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO complaint_audit (complaint_id, category, title, final_status, citizen_id)
    VALUES (OLD.complaint_id, OLD.category, OLD.title, OLD.status, OLD.citizen_id);
    RETURN OLD;
END;
$$;

CREATE TRIGGER trg_audit_delete
AFTER DELETE ON complaints
FOR EACH ROW EXECUTE FUNCTION fn_trg_audit_delete();


CREATE OR REPLACE FUNCTION fn_trg_history_readonly()
RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'complaint_history rows cannot be edited.';
END;
$$;

CREATE TRIGGER trg_history_readonly
BEFORE UPDATE ON complaint_history
FOR EACH ROW EXECUTE FUNCTION fn_trg_history_readonly();

-- VIEWS
CREATE OR REPLACE VIEW vw_complaint_details AS
SELECT c.complaint_id,
       c.category,
       c.title,
       c.location,
       c.status,
       fn_get_priority(c.category, c.severity,
                       c.households_affected, c.is_outage) AS priority,
       cit.name                        AS citizen_name,
       d.name                          AS department,
       COALESCE(off.name, 'Unassigned') AS officer_name,
       c.created_at,
       c.updated_at
FROM complaints c
JOIN users cit        ON cit.user_id = c.citizen_id
JOIN categories cat   ON cat.name = c.category
JOIN departments d    ON d.department_id = cat.department_id
LEFT JOIN users off   ON off.user_id = c.officer_id;

CREATE OR REPLACE VIEW vw_department_workload AS
SELECT d.name AS department,
       COUNT(c.complaint_id)                              AS total,
       COUNT(*) FILTER (WHERE c.status = 'Submitted')     AS submitted,
       COUNT(*) FILTER (WHERE c.status = 'In Progress')   AS in_progress,
       COUNT(*) FILTER (WHERE c.status = 'Resolved')      AS resolved,
       COUNT(*) FILTER (WHERE c.status = 'Rejected')      AS rejected
FROM departments d
LEFT JOIN categories cat ON cat.department_id = d.department_id
LEFT JOIN complaints c   ON c.category = cat.name
GROUP BY d.department_id, d.name;

CREATE OR REPLACE VIEW vw_officer_caseload AS
SELECT u.user_id AS officer_id,
       u.name    AS officer_name,
       u.role,
       d.name    AS department,
       COUNT(c.complaint_id) FILTER (WHERE c.status IN ('Submitted', 'In Progress')) AS active_cases,
       COUNT(c.complaint_id) FILTER (WHERE c.status = 'Resolved')                    AS resolved_cases,
       COUNT(c.complaint_id)                                                         AS total_cases
FROM users u
JOIN departments d    ON d.department_id = u.department_id
LEFT JOIN complaints c ON c.officer_id = u.user_id
WHERE u.role IN ('Officer', 'Admin')
GROUP BY u.user_id, u.name, u.role, d.name;

CREATE OR REPLACE VIEW vw_unassigned_complaints AS
SELECT complaint_id, category, title, location, priority, citizen_name, created_at
FROM vw_complaint_details
WHERE officer_name = 'Unassigned'
  AND status = 'Submitted';


-- 3. sample data

INSERT INTO users (name, phone, role, address, department_id) VALUES
    ('Aminata Kamara', '+232 76 123456', 'Citizen',  '12 Wilkinson Rd, Freetown', NULL),
    ('Ibrahim Conteh', '+232 77 234567', 'Citizen',  '5 Kissy Rd, Freetown',      NULL),
    ('Mariama Jalloh', '+232 78 345678', 'Citizen',  '23 Goderich St, Freetown',  NULL),
    ('Abu Turay',      '+232 79 456789', 'Citizen',  '8 Aberdeen Rd, Freetown',   NULL),
    ('Hawa Koroma',    '+232 30 567890', 'Citizen',  '17 Murray Town Rd, Freetown', NULL);

INSERT INTO users (name, phone, role, address, department_id) VALUES
    ('Musa Bangura',   '+232 77 654321', 'Officer', NULL,
        (SELECT department_id FROM departments WHERE name = 'Roads')),
    ('Sorie Mansaray', '+232 76 765432', 'Officer', NULL,
        (SELECT department_id FROM departments WHERE name = 'Water')),
    ('Isatu Barrie',   '+232 78 876543', 'Officer', NULL,
        (SELECT department_id FROM departments WHERE name = 'Electricity')),
    ('Fatmata Sesay',  '+232 78 111222', 'Admin',   NULL,
        (SELECT department_id FROM departments WHERE name = 'Administration'));

-- complaints
SELECT fn_submit_complaint(1, 'Road', 'Large pothole',
       'Deep hole near the junction', 'Wilkinson Road', p_severity => 5);          
SELECT fn_submit_complaint(1, 'Water', 'No water supply',
       'Dry taps for three days', 'Congo Cross', p_households => 80);             
SELECT fn_submit_complaint(1, 'Electricity', 'Street light out',
       'Dark street at night', 'Lumley', p_is_outage => FALSE);                    
SELECT fn_submit_complaint(2, 'Road', 'Broken drainage cover',
       'Open drain cover beside the road', 'Kissy Road', p_severity => 3);         
SELECT fn_submit_complaint(3, 'Electricity', 'Power outage',
       'No electricity since Monday', 'Goderich', p_is_outage => TRUE);            
SELECT fn_submit_complaint(4, 'Water', 'Leaking water pipe',
       'Pipe leaking onto the road', 'Aberdeen', p_households => 12);              
SELECT fn_submit_complaint(5, 'Road', 'Damaged footbridge railing',
       'Railing broken on the footbridge', 'Murray Town', p_severity => 2);        
SELECT fn_submit_complaint(2, 'Water', 'Brown tap water',
       'Water turns brown after rain', 'Kissy', p_households => 30);               

-- workflow
CALL sp_assign_complaint(1, 6);
CALL sp_change_status(1, 'In Progress', 6);
CALL sp_change_status(1, 'Resolved', 6);


CALL sp_assign_complaint(2, 7);
CALL sp_change_status(2, 'In Progress', 7);


CALL sp_assign_complaint(3, 8);


CALL sp_assign_complaint(4, 6);
CALL sp_change_status(4, 'In Progress', 6);


CALL sp_assign_complaint(5, 8);
CALL sp_change_status(5, 'In Progress', 8);


CALL sp_assign_complaint(6, 7);
CALL sp_change_status(6, 'In Progress', 7);
CALL sp_change_status(6, 'Resolved', 7);


CALL sp_assign_complaint(7, 6);
CALL sp_change_status(7, 'Rejected', 6);


-- 4. CRUD and transaction demos

-- CRUD
SELECT fn_submit_complaint(3, 'Road', 'Faded road markings',
       'Zebra crossing paint has worn off', 'Lumley Roundabout', p_severity => 2) AS new_id;

SELECT * FROM vw_complaint_details ORDER BY complaint_id DESC LIMIT 1;

UPDATE complaints SET title = 'Faded zebra crossing'
WHERE title = 'Faded road markings';

CALL sp_delete_complaint(9, 9);
SELECT * FROM complaint_audit;

-- TRANSACTIONS
SELECT COUNT(*) AS complaints_before FROM complaints;

BEGIN;
    SELECT fn_submit_complaint(2, 'Water', 'Temporary test',
           'Will be rolled back', 'Test Street', p_households => 5);
    SELECT COUNT(*) AS complaints_inside_transaction FROM complaints;
ROLLBACK;

SELECT COUNT(*) AS complaints_after_rollback FROM complaints;


BEGIN;
    CALL sp_assign_complaint(8, 7);
    CALL sp_change_status(8, 'In Progress', 7);
COMMIT;

SELECT complaint_id, status, officer_name
FROM vw_complaint_details WHERE complaint_id = 8;


BEGIN;
    CALL sp_delete_complaint(3, 9);
    SELECT complaint_id, title, final_status FROM complaint_audit
    WHERE complaint_id = 3;
ROLLBACK;

SELECT complaint_id, title FROM complaints WHERE complaint_id = 3;

