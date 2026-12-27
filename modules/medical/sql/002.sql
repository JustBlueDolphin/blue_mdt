-- Latest ICU status per patient. Signed transitions live in the protected care history.
CREATE TABLE IF NOT EXISTS blue_mdt_medical_icu (
    file_id VARCHAR(64) NOT NULL,
    version INT UNSIGNED NOT NULL,
    active TINYINT UNSIGNED NOT NULL,
    reason VARCHAR(320) NOT NULL,
    signed_by VARCHAR(100) NOT NULL,
    changed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (file_id),
    KEY current_icu (active, changed_at, file_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
