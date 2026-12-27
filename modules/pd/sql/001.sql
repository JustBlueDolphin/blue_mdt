-- The catalogue holds current rules. Each award snapshots its title and expiry when written.
CREATE TABLE IF NOT EXISTS blue_mdt_pd_catalog (
    id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    department_id INT UNSIGNED NOT NULL,
    name VARCHAR(96) NOT NULL,
    description VARCHAR(500) NOT NULL,
    days SMALLINT UNSIGNED NOT NULL,
    archived TINYINT UNSIGNED NOT NULL DEFAULT 0,
    version INT UNSIGNED NOT NULL DEFAULT 1,
    created_by VARCHAR(50) NOT NULL,
    created_at BIGINT UNSIGNED NOT NULL,
    updated_by VARCHAR(50) NOT NULL,
    updated_at BIGINT UNSIGNED NOT NULL,
    UNIQUE KEY department_name (department_id, name)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Append only. Nullable unique keys guard independent workflows without overwriting history.
CREATE TABLE IF NOT EXISTS blue_mdt_pd_events (
    id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    department_id INT UNSIGNED NOT NULL,
    citizenid VARCHAR(50) NOT NULL,
    kind VARCHAR(12) NOT NULL,
    title VARCHAR(120) NOT NULL,
    result VARCHAR(12),
    note VARCHAR(1000) NOT NULL,
    author VARCHAR(50) NOT NULL,
    author_name VARCHAR(160) NOT NULL,
    occurred_at BIGINT UNSIGNED NOT NULL,
    certificate_id INT UNSIGNED,
    version INT UNSIGNED,
    expires_at BIGINT UNSIGNED,
    request_id VARCHAR(64),
    followup_id INT UNSIGNED,
    UNIQUE KEY award_version (department_id, citizenid, certificate_id, version),
    UNIQUE KEY training_request (department_id, author, request_id),
    UNIQUE KEY completion (department_id, followup_id),
    KEY officer_history (department_id, citizenid, id),
    KEY open_training (department_id, result, citizenid)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;
