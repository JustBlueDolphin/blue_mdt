-- 003: provenance of party readers. A row means the record's ACL names this person only because a party role
-- (prosecutor, attorney, judge, officer) added them. Removing the party removes only these entries; a reader
-- granted separately (the Access panel, discovery) has no row and stays.
CREATE TABLE IF NOT EXISTS `blue_mdt_courts_party_acl` (
    `record_type` VARCHAR(16) NOT NULL,
    `record_id` VARCHAR(64) NOT NULL,
    `citizenid` VARCHAR(50) NOT NULL,
    PRIMARY KEY (`record_type`, `record_id`, `citizenid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
