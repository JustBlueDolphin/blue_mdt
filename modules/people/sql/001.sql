CREATE TABLE IF NOT EXISTS blue_mdt_people_profiles (
 citizenid VARCHAR(64) PRIMARY KEY, photo VARCHAR(512) NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
CREATE TABLE IF NOT EXISTS blue_mdt_people_warrants (
 id VARCHAR(64) PRIMARY KEY, citizenid VARCHAR(64) NOT NULL, title VARCHAR(160) NOT NULL,
 charges LONGTEXT NOT NULL, status VARCHAR(16) NOT NULL DEFAULT 'open',
 expires_at DATETIME NOT NULL, created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 resolved_at DATETIME NULL, INDEX (citizenid), INDEX (status, expires_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
CREATE TABLE IF NOT EXISTS blue_mdt_people_sentences (
 id VARCHAR(64) PRIMARY KEY, citizenid VARCHAR(64) NOT NULL, title VARCHAR(160) NOT NULL,
 charges LONGTEXT NOT NULL, fine INT NOT NULL, jail_months INT NOT NULL, points INT NOT NULL,
 reduction INT NOT NULL DEFAULT 0, fine_status VARCHAR(24) NOT NULL,
 jail_status VARCHAR(24) NOT NULL, created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
 INDEX (citizenid)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
