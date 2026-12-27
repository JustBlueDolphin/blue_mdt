-- 002: one law version per bill. A stale or repeated enactment of the same bill fails its whole transaction
-- (law, version, charges and bill status roll back together). The seeded version has no bill (NULL repeats).
CREATE UNIQUE INDEX `bill_once` ON `blue_mdt_legislation_versions` (`bill_id`);
