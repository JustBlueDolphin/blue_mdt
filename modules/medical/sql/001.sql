-- The file is the access boundary. Visits and papers are entries in that file.
CREATE TABLE IF NOT EXISTS blue_mdt_medical_files (
    id VARCHAR(64) NOT NULL,
    citizenid VARCHAR(50) NOT NULL,
    profile TEXT NOT NULL,
    warning VARCHAR(180) NOT NULL DEFAULT '',
    released TINYINT UNSIGNED NOT NULL DEFAULT 0,
    version INT UNSIGNED NOT NULL DEFAULT 1,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY patient (citizenid)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS blue_mdt_medical_entries (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    file_id VARCHAR(64) NOT NULL,
    kind VARCHAR(16) NOT NULL,
    clinician VARCHAR(50) NOT NULL,
    signed_by VARCHAR(100) NOT NULL,
    service VARCHAR(50) NOT NULL,
    details TEXT NOT NULL,
    minutes SMALLINT UNSIGNED NOT NULL DEFAULT 0,
    bill INT UNSIGNED NOT NULL DEFAULT 0,
    settled TINYINT UNSIGNED NOT NULL DEFAULT 0,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY timeline (file_id, id),
    KEY daily (kind, created_at),
    KEY bills (settled, bill)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- A signed order is an MDT record. Current case access and file policy still apply on every read.
CREATE TABLE IF NOT EXISTS blue_mdt_medical_orders (
    id VARCHAR(64) NOT NULL,
    file_id VARCHAR(64) NOT NULL,
    case_id VARCHAR(64) NOT NULL,
    judge VARCHAR(50) NOT NULL,
    withdrawn TINYINT UNSIGNED NOT NULL DEFAULT 0,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY docket (case_id, file_id, withdrawn)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
