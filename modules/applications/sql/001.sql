-- Made with AI. Plain-text form definitions and private, immutable submission snapshots.
CREATE TABLE IF NOT EXISTS blue_mdt_application_forms (
    id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    department_id INT UNSIGNED NOT NULL,
    department_type VARCHAR(24) NOT NULL,
    title VARCHAR(100) NOT NULL,
    description VARCHAR(1000) NOT NULL,
    questions MEDIUMTEXT NOT NULL,
    audience TEXT NOT NULL,
    editors TEXT NOT NULL,
    viewers TEXT NOT NULL,
    state VARCHAR(12) NOT NULL DEFAULT 'draft',
    version INT UNSIGNED NOT NULL DEFAULT 1,
    created_by VARCHAR(50) NOT NULL,
    created_at BIGINT UNSIGNED NOT NULL,
    updated_by VARCHAR(50) NOT NULL,
    updated_at BIGINT UNSIGNED NOT NULL,
    KEY application_department (department_id, department_type, state, id),
    KEY application_open (state, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS blue_mdt_application_responses (
    id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    form_id INT UNSIGNED NOT NULL,
    form_version INT UNSIGNED NOT NULL,
    citizenid VARCHAR(50) NOT NULL,
    applicant_name VARCHAR(150) NOT NULL,
    title VARCHAR(100) NOT NULL,
    snapshot MEDIUMTEXT NOT NULL,
    status VARCHAR(16) NOT NULL DEFAULT 'submitted',
    version INT UNSIGNED NOT NULL DEFAULT 1,
    submitted_at BIGINT UNSIGNED NOT NULL,
    updated_at BIGINT UNSIGNED NOT NULL,
    reviewer VARCHAR(50) DEFAULT NULL,
    message TEXT NOT NULL,
    staff_note TEXT NOT NULL,
    UNIQUE KEY application_person (form_id, citizenid),
    KEY application_history (citizenid, submitted_at, id),
    KEY application_queue (form_id, status, submitted_at, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
