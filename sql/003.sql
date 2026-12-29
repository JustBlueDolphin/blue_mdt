-- Preserve all role IDs, record ACLs and explicit memberships during the role upgrade.
-- Version zero is the former job grade policy. Only an atomic conversion may advance it.
ALTER TABLE blue_mdt_departments ADD COLUMN access_version TINYINT UNSIGNED NOT NULL DEFAULT 0;
-- Only pre-existing rank ACLs use the immutable legacy priority.
ALTER TABLE blue_mdt_roles ADD COLUMN is_default TINYINT(1) NOT NULL DEFAULT 0, ADD COLUMN legacy_rank INT NULL;
-- SQL NULL denotes a pre-existing unrestricted assignment. Scoped grants store exact job names.
ALTER TABLE blue_mdt_role_members ADD COLUMN job_scope TEXT NULL;
