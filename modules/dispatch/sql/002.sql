CREATE TABLE IF NOT EXISTS blue_mdt_dispatch_settings (
 department INT PRIMARY KEY, payload LONGTEXT NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
CREATE TABLE IF NOT EXISTS blue_mdt_dispatch_alerts (
 id VARCHAR(64) PRIMARY KEY, department INT NOT NULL, title VARCHAR(120) NOT NULL,
 code VARCHAR(24) NOT NULL, priority INT NOT NULL, x DOUBLE NOT NULL, y DOUBLE NOT NULL, z DOUBLE NOT NULL,
 origin VARCHAR(80) NOT NULL, created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 INDEX (department,created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
CREATE INDEX dispatch_active_priority ON blue_mdt_dispatch_calls (status,priority,created_at);
ALTER TABLE blue_mdt_dispatch_calls MODIFY origin VARCHAR(80) NOT NULL;
