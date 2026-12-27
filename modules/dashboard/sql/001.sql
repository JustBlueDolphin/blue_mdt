-- Per-character reading receipts only. A new edition becomes unread automatically.
CREATE TABLE IF NOT EXISTS blue_mdt_dashboard_seen (
    citizenid VARCHAR(50) NOT NULL,
    kind VARCHAR(12) NOT NULL,
    record_id VARCHAR(64) NOT NULL,
    marker INT UNSIGNED NOT NULL,
    PRIMARY KEY (citizenid, kind, record_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
