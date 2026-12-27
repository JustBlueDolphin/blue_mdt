-- Each publication freezes its text, audience and expiry. A superseded or withdrawn
-- version remains available for the owning department's receipt history.
CREATE TABLE IF NOT EXISTS blue_mdt_bulletins_notices (
    id VARCHAR(64) NOT NULL,
    version INT UNSIGNED NOT NULL,
    department_id INT UNSIGNED NOT NULL,
    role_id INT UNSIGNED NULL,
    role_name VARCHAR(100) NULL,
    title VARCHAR(120) NOT NULL,
    body TEXT NOT NULL,
    blocking TINYINT(1) NOT NULL DEFAULT 0,
    expires_at DATETIME NULL,
    published_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    published_by VARCHAR(50) NOT NULL,
    published_name VARCHAR(100) NOT NULL,
    superseded_at DATETIME NULL,
    withdrawn_at DATETIME NULL,
    withdrawn_by VARCHAR(50) NULL,
    PRIMARY KEY (id, version),
    KEY notice_inbox (department_id, superseded_at, withdrawn_at, blocking, expires_at),
    KEY notice_recent (department_id, superseded_at, published_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS blue_mdt_bulletins_notice_receipts (
    notice_id VARCHAR(64) NOT NULL,
    version INT UNSIGNED NOT NULL,
    citizenid VARCHAR(50) NOT NULL,
    name VARCHAR(100) NOT NULL,
    read_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    acknowledged_at DATETIME NULL,
    PRIMARY KEY (notice_id, version, citizenid),
    KEY notice_reader (citizenid, acknowledged_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
